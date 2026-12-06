extends SceneTree
## 协作看板（总控维护，只读）。
##
## 运行：godot --headless --path . --script res://tools/board.gd -- [1]
##   参数 1 表示输出 Markdown；不传则输出对齐的纯文本。
##
## 汇总：契约版本、模块清单与兼容性、节点与分支、任务单、提案。
## 由 `tools/board.sh` 调用。

var md := false
var lines: Array[String] = []


func _initialize() -> void:
	var user_args := OS.get_cmdline_user_args()
	md = user_args.size() > 0 and str(user_args[0]) == "1"

	_head("永夜庇护所 · 协作看板")
	_section_overview()
	_section_modules()
	_section_compat()
	_section_nodes()
	_section_tasks()
	_section_proposals()

	for line: String in lines:
		print(line)
	quit(0)


# ---------- 各段 ----------

func _section_overview() -> void:
	_head("总览")
	var manifests := ModuleLoader.manifests()
	var own := _load_json("res://ownership.json")
	var owners: Dictionary = own.get("owners", {})
	_kv("契约版本", Contract.VERSION)
	_kv("模块数", str(manifests.size()))
	_kv("已登记事件", str(Events.DEFS.size()))
	_kv("已登记服务", str(Services.ALL.size()))
	_kv("登记负责人", str(owners.size()))
	var branch := _git(["rev-parse", "--abbrev-ref", "HEAD"]).strip_edges()
	var sha := _git(["rev-parse", "--short", "HEAD"]).strip_edges()
	_kv("当前分支", "%s @ %s" % [branch, sha])
	_kv("工作区", "干净" if _git(["status", "--porcelain"]).strip_edges().is_empty() else "有未提交改动")
	_blank()


func _section_modules() -> void:
	_head("模块")
	var manifests := ModuleLoader.manifests()
	if md:
		lines.append("| 模块 | 中文名 | 顺序 | 提供服务 | 依赖服务 | 发事件 | 订事件 |")
		lines.append("|---|---|---|---|---|---|---|")
	else:
		lines.append("  %-12s %-14s %-5s %-22s %-18s" % ["模块", "名称", "顺序", "提供", "依赖"])
	for m: Dictionary in manifests:
		var id := str(m.get("id", ""))
		var name := str(m.get("name", ""))
		var order := str(int(m.get("order", 100)))
		var provides := _join(m.get("provides", []))
		var requires := _join(m.get("requires", []))
		var emits := str((m.get("emits", []) as Array).size())
		var subs := str((m.get("subscribes", []) as Array).size())
		# 注意：GDScript 的 `or` 对非布尔值返回 bool，不是"空则取默认"。
		# 想要"空串则显示占位符"必须显式判断。
		var provides_label := provides if not provides.is_empty() else "-"
		var requires_label := requires if not requires.is_empty() else "-"
		if md:
			var provides_md := provides if not provides.is_empty() else "—"
			var requires_md := requires if not requires.is_empty() else "—"
			lines.append("| %s | %s | %s | %s | %s | %s | %s |" % [
				id, name, order, provides_md, requires_md, emits, subs,
			])
		else:
			lines.append("  %-12s %-14s %-5s %-22s %-18s" % [id, name, order, provides_label, requires_label])
	if not md:
		lines.append("")
		lines.append("  （发事件/订事件数量见 --md 输出）")
	_blank()


func _section_compat() -> void:
	_head("兼容性")
	var manifests := ModuleLoader.manifests()
	var provided: Dictionary = {}
	for m: Dictionary in manifests:
		for svc: Variant in m.get("provides", []):
			provided[str(svc)] = str(m.get("id", ""))

	# 契约层登记了但没模块提供的服务
	var orphan: Array[String] = []
	for svc: String in Services.ALL:
		if not provided.has(svc):
			orphan.append(svc)
	if orphan.is_empty():
		_ok("契约层登记的服务都有模块提供")
	else:
		_warn("以下服务已登记但还没有模块提供：%s（等对应模块实现）" % ", ".join(orphan))

	# 模块依赖是否被满足
	var unsatisfied: Array[String] = []
	for m: Dictionary in manifests:
		for svc: Variant in m.get("requires", []):
			if not provided.has(str(svc)):
				unsatisfied.append("%s→%s" % [str(m.get("id", "")), str(svc)])
	if unsatisfied.is_empty():
		_ok("所有模块的依赖服务都被满足")
	else:
		_bad("以下依赖没有模块提供：%s" % ", ".join(unsatisfied))

	# 契约版本
	var bad_contract: Array[String] = []
	for m: Dictionary in manifests:
		var required := str(m.get("contract", ""))
		if not Contract.is_compatible(required):
			bad_contract.append("%s 需要 %s" % [str(m.get("id", "")), required])
	if bad_contract.is_empty():
		_ok("所有模块的契约版本要求都被满足（当前 %s）" % Contract.VERSION)
	else:
		_bad("契约版本不兼容：%s" % ", ".join(bad_contract))

	# 缺测试或说明
	var no_test: Array[String] = []
	var no_doc: Array[String] = []
	for m: Dictionary in manifests:
		var dir_name := str(m.get("_dir", ""))
		if not FileAccess.file_exists("res://modules/%s/test.gd" % dir_name):
			no_test.append(dir_name)
		if not FileAccess.file_exists("res://modules/%s/MODULE.md" % dir_name):
			no_doc.append(dir_name)
	if no_test.is_empty():
		_ok("每个模块都有自测")
	else:
		_warn("以下模块没有 test.gd：%s" % ", ".join(no_test))
	if no_doc.is_empty():
		_ok("每个模块都有 MODULE.md")
	else:
		_warn("以下模块没有 MODULE.md：%s" % ", ".join(no_doc))
	_blank()


func _section_nodes() -> void:
	_head("节点与分支")
	var own := _load_json("res://ownership.json")
	var owners: Dictionary = own.get("owners", {})
	var branch := _git(["rev-parse", "--abbrev-ref", "HEAD"]).strip_edges()

	if md:
		lines.append("| 节点 | 可改路径 | 远程分支 | 最新提交 |")
		lines.append("|---|---|---|---|")
	else:
		lines.append("  %-14s %-34s %-18s" % ["节点", "可改路径", "远程分支"])

	for name: String in owners.keys():
		if name == "integration":
			continue
		var paths := _join(owners[name])
		var remote := "agent/%s" % name
		var exists := _git(["rev-parse", "--verify", "origin/%s" % remote]).strip_edges()
		var latest := "—"
		if not exists.is_empty():
			latest = _git(["log", "-1", "--format=%h %s", "origin/%s" % remote]).strip_edges()
		if latest.length() > 40:
			latest = latest.substr(0, 38) + "…"
		var remote_label := remote if not exists.is_empty() else "（未推送）"
		if md:
			lines.append("| %s | %s | %s | %s |" % [name, paths, remote_label, latest])
		else:
			lines.append("  %-14s %-34s %-18s" % [name, paths, remote_label])

	_blank()
	_kv("当前分支", branch)
	var agent := OS.get_environment("AGENT").strip_edges()
	if not agent.is_empty():
		_kv("AGENT 环境变量", agent)
	_blank()


func _section_tasks() -> void:
	_head("任务单")
	var files := _list_dir("res://tasks", ".md")
	if files.is_empty():
		lines.append("  （没有任务单）")
	else:
		for f: String in files:
			if f == "TEMPLATE.md":
				continue
			var title := _first_heading("res://tasks/" + f)
			if md:
				lines.append("- `%s` — %s" % [f, title])
			else:
				lines.append("  %-28s %s" % [f, title])
	_blank()


func _section_proposals() -> void:
	_head("提案")
	var files := _list_dir("res://proposals", ".md")
	var found := false
	for f: String in files:
		if f == "README.md":
			continue
		found = true
		var title := _first_heading("res://proposals/" + f)
		if md:
			lines.append("- `%s` — %s" % [f, title])
		else:
			lines.append("  %-28s %s" % [f, title])
	if not found:
		lines.append("  （没有待处理提案）")
	_blank()


# ---------- 输出工具 ----------

func _head(title: String) -> void:
	if md:
		lines.append("## %s" % title)
		lines.append("")
	else:
		lines.append("=== %s ===" % title)


func _kv(key: String, value: String) -> void:
	if md:
		lines.append("- **%s**：%s" % [key, value])
	else:
		lines.append("  %-14s %s" % [key, value])


func _ok(text: String) -> void:
	lines.append(("  ✓ " if not md else "- ✓ ") + text)


func _warn(text: String) -> void:
	lines.append(("  ! " if not md else "- ! ") + text)


func _bad(text: String) -> void:
	lines.append(("  x " if not md else "- x ") + text)


func _blank() -> void:
	lines.append("")


func _join(items: Variant) -> String:
	if typeof(items) != TYPE_ARRAY:
		return ""
	var names: Array[String] = []
	for v: Variant in items:
		names.append(str(v))
	if names.is_empty():
		return ""
	# 注意：String.join() 要的是 PackedStringArray，
	# 传 Array[String] 会被当成"是否为空"的判断，返回 bool。
	var packed := PackedStringArray()
	for n: String in names:
		packed.append(n)
	return ", ".join(packed)


# ---------- 读文件 ----------

func _list_dir(dir_path: String, ext: String) -> Array[String]:
	var result: Array[String] = []
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return result
	for f: String in dir.get_files():
		if f.ends_with(ext):
			result.append(f)
	result.sort()
	return result


func _first_heading(path: String) -> String:
	var raw := FileAccess.get_file_as_string(path)
	if raw.is_empty():
		return "（读不到内容）"
	for line: String in raw.split("\n"):
		var s := line.strip_edges()
		if s.begins_with("#"):
			return s.trim_prefix("#").strip_edges()
		if not s.is_empty():
			return s
	return "（无标题）"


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


func _git(args: Array) -> String:
	var out: Array = []
	var code := OS.execute("git", args, out, true)
	if code != 0 or out.is_empty():
		return ""
	return str(out[0])
