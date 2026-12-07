extends SceneTree
## 所有权与提交规范校验（总控维护）。
##
## 运行：godot --headless --path . --script res://tools/guard.gd
## 由 `tools/check.sh` 自动调用。
##
## 节点身份按下面的顺序识别，第一个能认出来的算：
##   1. 环境变量 `AGENT`（最明确，推荐在脚本里用）
##   2. 当前分支名 `agent/<名字>`
##   3. 仓库根目录的 `.agent.json` 里的 `{"agent": "<名字>"}`
##   4. 认不出来 → 只警告不拦截（本地随手改不该被卡死）
##
## 校验两件事：
##   1. **路径越界**：相对 main 的改动（已提交 + 未提交）是否都在
##      `ownership.json` 允许该节点改的范围内。
##   2. **提交规范**：本分支新增提交的 type/scope 是否符合 `ownership.json`。
##
## 身份是 `integration`（总控）时路径全放行，但仍校验提交规范。

var problems: Array[String] = []
var warnings: Array[String] = []

## 本节点的名字
var agent: String = ""
## 对比基线（main 的提交号）
var base: String = ""
## 相对基线改动的文件
var changed: Array[String] = []
## 本分支新增的提交标题
var commits: Array[String] = []


func _initialize() -> void:
	var own := _load_json("res://ownership.json")
	if own.is_empty():
		print("ownership.json 读取失败，跳过守卫")
		quit(0)
		return

	agent = _resolve_agent()
	print("=== 守卫：节点身份 ===")
	if agent.is_empty():
		print("  ! 认不出节点身份（分支不是 agent/<名字>，也没有 AGENT 环境变量或 .agent.json）")
		print("  ! 只做提交规范检查，路径不拦")
	else:
		print("  节点：%s" % agent)

	base = _merge_base()
	if base.is_empty():
		print("  ! 找不到与 main 的共同祖先，路径检查跳过")
	else:
		print("  基线：%s" % base.substr(0, 8))
		changed = _changed_files(base)
		print("  改动文件：%d 个" % changed.size())

	commits = _new_commits(base)
	print("  新增提交：%d 个" % commits.size())

	_check_paths(own)
	_check_commits(own)

	print("")
	if warnings.size() > 0:
		print("警告 %d 条：" % warnings.size())
		for w: String in warnings:
			print("  ! " + w)
		print("")

	if problems.is_empty():
		print("守卫通过")
		quit(0)
	else:
		print("守卫拦截，%d 个问题：" % problems.size())
		for p: String in problems:
			print("  x " + p)
		quit(1)


# ---------- 身份 ----------

func _resolve_agent() -> String:
	var from_env := OS.get_environment("AGENT").strip_edges()
	if not from_env.is_empty():
		return from_env
	var branch := _git(["rev-parse", "--abbrev-ref", "HEAD"]).strip_edges()
	if branch.begins_with("agent/"):
		return branch.substr(6)
	var local := _load_json("res://.agent.json")
	if not local.is_empty():
		return str(local.get("agent", "")).strip_edges()
	return ""


func _merge_base() -> String:
	for ref: String in ["origin/main", "main", "origin/master", "master"]:
		var out := _git(["merge-base", "HEAD", ref]).strip_edges()
		if not out.is_empty():
			return out
	return ""


# ---------- 路径 ----------

## 相对基线的改动：已提交的 + 工作区未提交的 + 未跟踪的。
func _changed_files(base_commit: String) -> Array[String]:
	var result: Array[String] = []
	if base_commit.is_empty():
		return result
	_add_lines(result, _git(["diff", "--name-only", base_commit, "HEAD"]))
	_add_lines(result, _git(["diff", "--name-only"]))
	_add_lines(result, _git(["diff", "--name-only", "--cached"]))
	_add_lines(result, _git(["ls-files", "--others", "--exclude-standard"]))
	return result


func _add_lines(target: Array[String], text: String) -> void:
	for line: String in text.split("\n"):
		var p := line.strip_edges()
		if p.is_empty():
			continue
		# git 的换行符警告会混进输出（"warning: in the working copy of ..."），不是路径
		if p.begins_with("warning:") or p.contains("will be replaced by"):
			continue
		# git 的路径用正斜杠；Windows 上偶尔会出现反斜杠
		p = p.replace("\\", "/")
		if not target.has(p):
			target.append(p)


func _check_paths(own: Dictionary) -> void:
	if agent.is_empty() or base.is_empty():
		return
	print("=== 守卫：路径越界 ===")
	var owners: Dictionary = own.get("owners", {})
	var anyone: Array = own.get("anyone", [])
	var generated: Array = own.get("generated", [])
	var mine: Array = owners.get(agent, [])

	if mine.is_empty() and agent != "integration":
		problems.append("ownership.json 的 owners 里没有 \"%s\"——先让总控登记你的节点名" % agent)
		return

	var violations := 0
	for path: String in changed:
		if _matches_any(path, generated):
			continue
		if _matches_any(path, anyone):
			continue
		if _matches_any(path, mine):
			continue
		problems.append("越界：%s 不在 %s 的可改范围内" % [path, agent])
		violations += 1

	if violations == 0:
		print("  OK %d 个改动文件都在允许范围内" % changed.size())


## 路径是否匹配任一 glob。支持 `**`（任意层级）、`*`（单层内任意字符）。
func _matches_any(path: String, patterns: Array) -> bool:
	for pattern: Variant in patterns:
		if _glob_match(path, str(pattern)):
			return true
	return false


func _glob_match(path: String, pattern: String) -> bool:
	if pattern == "**":
		return true
	var regex := "^"
	var i := 0
	while i < pattern.length():
		var ch := pattern[i]
		if ch == "*":
			if i + 1 < pattern.length() and pattern[i + 1] == "*":
				# `**/` 匹配零或多层目录
				if i + 2 < pattern.length() and pattern[i + 2] == "/":
					regex += "(?:.*/)?"
					i += 3
					continue
				regex += ".*"
				i += 2
				continue
			regex += "[^/]*"
			i += 1
			continue
		if ch == "?":
			regex += "[^/]"
			i += 1
			continue
		if ch == "." or ch == "+" or ch == "(" or ch == ")" or ch == "[" or ch == "]" \
				or ch == "{" or ch == "}" or ch == "^" or ch == "$" or ch == "|" or ch == "\\":
			regex += "\\" + ch
			i += 1
			continue
		regex += ch
		i += 1
	regex += "$"
	var re := RegEx.new()
	if re.compile(regex) != OK:
		return false
	return re.search(path) != null


# ---------- 提交规范 ----------

func _new_commits(base_commit: String) -> Array[String]:
	var result: Array[String] = []
	if base_commit.is_empty():
		return result
	var out := _git(["log", "--format=%s", "%s..HEAD" % base_commit])
	for line: String in out.split("\n"):
		var s := line.strip_edges()
		if not s.is_empty():
			result.append(s)
	return result


func _check_commits(own: Dictionary) -> void:
	print("=== 守卫：提交规范 ===")
	if commits.is_empty():
		print("  OK 没有新增提交")
		return
	var rules: Dictionary = own.get("commits", {})
	var pattern := str(rules.get("pattern", ""))
	var types: Dictionary = rules.get("types", {})
	if pattern.is_empty() or types.is_empty():
		warnings.append("ownership.json 缺少 commits 规则，提交规范未校验")
		return

	var re := RegEx.new()
	if re.compile(pattern) != OK:
		problems.append("ownership.json 的 commits.pattern 不是合法正则：%s" % pattern)
		return

	var bad := 0
	for subject: String in commits:
		var m := re.search(subject)
		if m == null:
			problems.append("提交信息不合规范：\"%s\"（应为 <type>(<scope>): <描述>）" % subject)
			bad += 1
			continue
		var type_name := m.get_string(1)
		var scope := m.get_string(2)
		var rule: Dictionary = types.get(type_name, {})
		if rule.is_empty():
			problems.append("提交 \"%s\" 用了未定义的类型 %s" % [subject, type_name])
			bad += 1
			continue

		# 只有总控身份能用 global；onlyOwners 允许登记多个总控分支别名。
		var only_owners: Array = []
		var declared: Variant = rule.get("onlyOwners", rule.get("onlyOwner", null))
		if declared is String:
			only_owners.append(str(declared))
		elif declared is Array:
			for value: Variant in declared:
				only_owners.append(str(value))
		if not only_owners.is_empty() and not only_owners.has(agent):
			problems.append("提交 \"%s\"：类型 %s 只有 %s 能用（当前身份 %s）" % [
				subject, type_name, str(only_owners), agent if not agent.is_empty() else "未知",
			])
			bad += 1

		# global 的 scope 必须在允许列表里
		var scopes: Array = rule.get("scopes", [])
		if not scopes.is_empty() and not scopes.has(scope):
			problems.append("提交 \"%s\"：scope %s 不在允许列表 %s 里" % [subject, scope, str(scopes)])
			bad += 1

		# module/fix/data/asset 的 scope 必须是自己
		if bool(rule.get("scopeMustBeOwner", false)) and not agent.is_empty() and agent != "integration":
			if scope != agent:
				problems.append("提交 \"%s\"：scope %s 必须是你自己的节点名 %s" % [subject, scope, agent])
				bad += 1

	if bad == 0:
		print("  OK %d 个提交都符合规范" % commits.size())


# ---------- 工具 ----------

func _git(args: Array) -> String:
	var out: Array = []
	var code := OS.execute("git", args, out, true)
	if code != 0 or out.is_empty():
		return ""
	return str(out[0])


func _load_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var raw := FileAccess.get_file_as_string(path)
	if raw.is_empty():
		return {}
	var parsed: Variant = JSON.parse_string(raw)
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	var d: Dictionary = parsed
	return d
