extends SceneTree
## X-10 回归快照：关键数值基线，防数值漂移。
##
## 运行：
##   godot --headless --path . --script res://tools/baseline.gd           校验
##   godot --headless --path . --script res://tools/baseline.gd -- --save  更新基线
##
## 基线文件：tools/baseline.json。每次改数值若确属有意调整，显式 --save 更新，
## 避免"顺手改了没发现"。校验失败会打印每一项期望/实际。

const BASELINE := "res://tools/baseline.json"

## 要核对的值：[标签, JSON 路径, 取值点(斜杠分隔)]
const WATCH: Array = [
	["诡火初始 HP", "res://data/buildings/fire.json", "levels/0/stats/capacity"],
	["诡火初始半径", "res://data/buildings/fire.json", "levels/0/stats/radius"],
	["箭塔 1 级伤害", "res://data/buildings/arrow_tower.json", "levels/0/stats/damage"],
	["箭塔 1 级射程", "res://data/buildings/arrow_tower.json", "levels/0/stats/range"],
	["猴头鬼 HP", "res://data/monsters/monkey_ghost.json", "hp"],
	["猴头鬼速度", "res://data/monsters/monkey_ghost.json", "speed"],
	["诡王 HP", "res://data/monsters/ghost_king.json", "hp"],
	["独眼诡王 HP", "res://data/monsters/one_eye_king.json", "hp"],
	["诡石初始", "res://data/config/economy.json", "startGuishi"],
	["捕兽夹初始耐久", "res://data/config/economy.json", "trap/durability"],
	["光灼烧每秒", "res://data/config/combat.json", "lightBurnPerSec"],
	["诡火抽燃料每秒", "res://data/config/combat.json", "fireDrainPerSec"],
]


func _initialize() -> void:
	var current := _collect()
	var save_mode := OS.get_environment("BASELINE_SAVE") == "1"
	if save_mode:
		var f := FileAccess.open(BASELINE, FileAccess.WRITE)
		f.store_string(JSON.stringify(current, "\n", false))
		f.close()
		print("已更新基线：%s（%d 项）" % [BASELINE, current.size()])
		quit(0)
		return

	var raw := FileAccess.get_file_as_string(BASELINE)
	if raw.is_empty():
		print("基线不存在，先运行：--script res://tools/baseline.gd -- --save")
		quit(1)
		return
	var parsed: Variant = JSON.parse_string(raw)
	if typeof(parsed) != TYPE_DICTIONARY:
		print("基线文件不是 JSON 对象")
		quit(1)
		return
	var base: Dictionary = parsed
	var bad := 0
	for key: String in current.keys():
		if not base.has(key):
			print("  + 新增：%s = %s" % [key, str(current[key])])
			bad += 1
			continue
		if not is_equal_approx(float(base[key]), float(current[key])):
			print("  x 漂移：%s 基线 %s → 现在 %s" % [key, str(base[key]), str(current[key])])
			bad += 1
	for key: String in base.keys():
		if not current.has(key):
			print("  x 缺失：%s（基线 %s）" % [key, str(base[key])])
			bad += 1
	if bad == 0:
		print("  OK %d 项关键数值与基线一致" % current.size())
		quit(0)
	else:
		print("数值漂移 %d 项；确认有意修改后运行 --save 更新基线" % bad)
		quit(1)


func _collect() -> Dictionary:
	var out: Dictionary = {}
	for entry: Array in WATCH:
		var label := str(entry[0])
		var path := str(entry[1])
		var key_path := str(entry[2])
		var raw := FileAccess.get_file_as_string(path)
		if raw.is_empty():
			out[label] = -999999.0
			continue
		var parsed: Variant = JSON.parse_string(raw)
		if typeof(parsed) != TYPE_DICTIONARY:
			out[label] = -999999.0
			continue
		var value: Variant = _dig(parsed as Dictionary, key_path)
		if value == null:
			out[label] = -999999.0
		else:
			out[label] = float(value)
	return out


func _dig(root: Dictionary, key_path: String) -> Variant:
	var cur: Variant = root
	for part: String in key_path.split("/"):
		if part.is_valid_int():
			var idx := int(part)
			if not cur is Array or idx >= (cur as Array).size():
				return null
			cur = (cur as Array)[idx]
		else:
			if not cur is Dictionary or not (cur as Dictionary).has(part):
				return null
			cur = (cur as Dictionary)[part]
	return cur
