extends SceneTree
## X-07 文档一致性检查：抓"文档写了旧数值、JSON 已是新值"的漂移。
##
## 运行：godot --headless --path . --script res://tools/check_docs.gd
##
## 做法：每条规则声明一个 JSON 路径 + 一个正则，正则捕获组是要核对的数值。
## 文档里命中正则时，若捕获值与 JSON 现值不符就报错。缺字段/缺文件也报错。
## 只查"能稳定解析"的数值，不试图理解自然语言。

var problems: Array[String] = []
var checked := 0

## 规则：[文档路径, JSON 路径, JSON 取值点, 正则(捕获组是数值), 说明]
## JSON 取值点用 "a/b" 表示嵌套键。
const RULES: Array = [
	[
		"res://docs/MONSTER_DESIGN.md", "res://data/monsters/one_eye_king.json", "hp",
		"独眼诡王[^\\n]*?HP\\s*(\\d+)", "独眼诡王 HP",
	],
	[
		"res://docs/MONSTER_DESIGN.md", "res://data/monsters/wall_charger.json", "hp",
		"冲墙诡[^\\n]*?T3\\s*\\|\\s*(\\d+)", "冲墙诡 HP",
	],
	[
		"res://docs/MONSTER_DESIGN.md", "res://data/monsters/giant_turtle.json", "hp",
		"巨鳖[^\\n]*?T4\\s*\\|\\s*(\\d+)", "巨鳖 HP",
	],
	[
		"res://docs/MONSTER_DESIGN.md", "res://data/monsters/one_eye_king.json", "boss/splitAt",
		"HP 低于\\s*(\\d+)%\\s*时分裂", "独眼诡王分裂阈值(百分比)", 100.0,
	],
]


func _initialize() -> void:
	print("=== X-07 文档一致性 ===")
	for rule: Array in RULES:
		if rule.size() < 5:
			continue
		var scale := 1.0
		if rule.size() >= 6:
			scale = float(rule[5])
		_check(str(rule[0]), str(rule[1]), str(rule[2]), str(rule[3]), str(rule[4]), scale)
	print("检查 %d 条规则" % checked)
	if problems.is_empty():
		print("  OK 文档数值与 JSON 一致")
		quit(0)
	else:
		print("校验失败，%d 个问题：" % problems.size())
		for p: String in problems:
			print("  x " + p)
		quit(1)


func _check(doc_path: String, json_path: String, key_path: String, pattern: String, label: String, scale: float = 1.0) -> void:
	checked += 1
	var doc := FileAccess.get_file_as_string(doc_path)
	if doc.is_empty():
		problems.append("文档不存在或为空：%s" % doc_path)
		return
	var raw := FileAccess.get_file_as_string(json_path)
	if raw.is_empty():
		problems.append("JSON 不存在或为空：%s" % json_path)
		return
	var parsed: Variant = JSON.parse_string(raw)
	if typeof(parsed) != TYPE_DICTIONARY:
		problems.append("JSON 不是对象：%s" % json_path)
		return
	var actual: Variant = _dig(parsed as Dictionary, key_path)
	if actual == null:
		problems.append("JSON 缺字段 %s：%s" % [key_path, json_path])
		return

	var regex := RegEx.new()
	var err := regex.compile(pattern)
	if err != OK:
		problems.append("正则写错（%s）：%s" % [pattern, label])
		return
	var m: RegExMatch = regex.search(doc)
	if m == null:
		# 文档没写这个数值，不算漂移（可能已经改成文字描述）
		return
	var captured := m.get_string(1)
	if not captured.is_valid_float():
		problems.append("%s：文档捕获到非数值 \"%s\"" % [label, captured])
		return
	if not is_equal_approx(float(captured), float(actual) * scale):
		problems.append("%s：文档写 %s，JSON 是 %s" % [label, captured, str(actual)])


func _dig(root: Dictionary, key_path: String) -> Variant:
	var cur: Variant = root
	for part: String in key_path.split("/"):
		if not cur is Dictionary:
			return null
		if not (cur as Dictionary).has(part):
			return null
		cur = (cur as Dictionary)[part]
	return cur
