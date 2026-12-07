extends Node
## 数据加载器（autoload 名：Data）
##
## 读 `data/` 下的 JSON，做**严格校验**，通过后供所有模块读取。
##
## 核心设计：**JSON 是唯一数据源**，不转成 Godot Resource（.tres）。
## 理由：
##   1. 数值与内容是纯数据，JSON 改一行就是改一个数值，AI 填表成本最低
##   2. .tres 是引擎序列化格式，手写易错、diff 难读、多 AI 并行时冲突难解
##   3. 校验在加载时做一次，之后运行时直接取已校验的数据
##
## 校验失败会 push_error 并把错误收集到 `errors`，`tools/check.gd` 据此报错。
##
## 注意：JSON 里所有数字解析后都是 float（`1` 会变成 `1.0`），
## 所以校验按"是不是数值"判断，不要断言 int。

## 建筑定义：id -> Dictionary
var buildings: Dictionary = {}
## 诡物定义：id -> Dictionary
var monsters: Dictionary = {}
## 物品定义：id -> Dictionary
var items: Dictionary = {}
## 地图定义：id -> Dictionary
var maps: Dictionary = {}
## 全局配置：文件名（不含扩展名）-> Dictionary
var config: Dictionary = {}

## 校验错误列表（空表示全部通过）
var errors: Array[String] = []
## 是否已加载
var loaded := false


func _ready() -> void:
	load_all()


## 重新加载全部数据（测试用）。
func load_all() -> void:
	errors.clear()
	buildings = _load_dir("res://data/buildings", "buildings")
	monsters = _load_dir("res://data/monsters", "monsters")
	items = _load_dir("res://data/items", "items")
	maps = _load_dir("res://data/maps", "maps")
	config = _load_dir("res://data/config", "config")
	_validate_cross_refs()
	loaded = true
	if not errors.is_empty():
		for e: String in errors:
			push_error("数据校验失败：" + e)


## 某类数据的 id 列表。
func ids_of(kind: String) -> Array[String]:
	var result: Array[String] = []
	var table := _table_of(kind)
	for key: String in table.keys():
		result.append(key)
	return result


## 取建筑定义，不存在返回空字典。
func building(id: String) -> Dictionary:
	return buildings.get(id, {})


## 取诡物定义。
func monster(id: String) -> Dictionary:
	return monsters.get(id, {})


## 取物品定义。
func item(id: String) -> Dictionary:
	return items.get(id, {})


## 取地图定义。
func map(id: String) -> Dictionary:
	return maps.get(id, {})


## 取全局配置。
func cfg(name: String) -> Dictionary:
	return config.get(name, {})


## 某建筑某等级的属性（level 从 1 开始）。找不到返回空字典。
func building_stats(id: String, level: int) -> Dictionary:
	var def := building(id)
	if def.is_empty():
		return {}
	var levels: Array = def.get("levels", [])
	for entry: Dictionary in levels:
		if int(entry.get("level", 0)) == level:
			var stats: Dictionary = entry.get("stats", {})
			return stats
	return {}


func _table_of(kind: String) -> Dictionary:
	match kind:
		"buildings":
			return buildings
		"monsters":
			return monsters
		"items":
			return items
		"maps":
			return maps
		"config":
			return config
	return {}


# ---------- 加载 ----------

func _load_dir(dir_path: String, kind: String) -> Dictionary:
	var result: Dictionary = {}
	var dir := DirAccess.open(dir_path)
	if dir == null:
		# items 目录可能还不存在，不算错误
		if kind != "items":
			errors.append("目录不存在：" + dir_path)
		return result

	for file_name: String in dir.get_files():
		# 导出后文件会带 .import / .remap 后缀，跳过
		if not file_name.ends_with(".json"):
			continue
		var full := dir_path + "/" + file_name
		var raw := FileAccess.get_file_as_string(full)
		if raw.is_empty():
			errors.append("%s 读取失败或为空" % full)
			continue
		var parsed: Variant = JSON.parse_string(raw)
		if typeof(parsed) != TYPE_DICTIONARY:
			errors.append("%s 不是 JSON 对象" % full)
			continue
		var data: Dictionary = parsed
		var id: String = str(data.get("id", ""))
		if kind != "config" and id.is_empty():
			errors.append("%s 缺少 id 字段" % full)
			continue
		if kind == "config":
			# 配置文件用文件名当 key
			id = file_name.trim_suffix(".json")
		if result.has(id):
			errors.append("%s 的 id \"%s\" 与其他文件重复" % [full, id])
			continue
		result[id] = data
	return result


# ---------- 校验 ----------

func _validate_cross_refs() -> void:
	# 建筑：levels 必须递增，stats 必须是数值
	for id: String in buildings.keys():
		var def: Dictionary = buildings[id]
		_require_fields(def, ["id", "name", "levels"], "buildings/" + id)
		var levels: Array = def.get("levels", [])
		if levels.is_empty():
			errors.append("buildings/%s 的 levels 不能为空" % id)
			continue
		var prev_level := 0
		for entry: Variant in levels:
			if typeof(entry) != TYPE_DICTIONARY:
				errors.append("buildings/%s 的 levels 元素必须是对象" % id)
				continue
			var lv: Dictionary = entry
			var n := int(lv.get("level", 0))
			if n <= prev_level:
				errors.append("buildings/%s 的 levels 必须递增（%d 出现在 %d 之后）" % [id, n, prev_level])
			prev_level = n
			if not lv.has("stats"):
				errors.append("buildings/%s 等级 %d 缺少 stats" % [id, n])
			elif (lv["stats"] as Dictionary).has("brightness"):
				var b: Variant = (lv["stats"] as Dictionary)["brightness"]
				if not _is_number(b) or float(b) <= 0.0:
					errors.append("buildings/%s 等级 %d 的 brightness 必须是正数" % [id, n])

	# 诡物：guishi 必须是数值；tier 决定能不能闯进光圈，必须是正数
	for id: String in monsters.keys():
		var def: Dictionary = monsters[id]
		_require_fields(def, ["id", "name"], "monsters/" + id)
		if def.has("guishi") and not _is_number(def["guishi"]):
			errors.append("monsters/%s 的 guishi 必须是数值" % id)
		if def.has("tier") and (not _is_number(def["tier"]) or float(def["tier"]) <= 0.0):
			errors.append("monsters/%s 的 tier 必须是正数" % id)
		if def.has("unlockDay") and (not _is_number(def["unlockDay"]) or float(def["unlockDay"]) < 1.0):
			errors.append("monsters/%s 的 unlockDay 必须 >= 1" % id)

	# 地图：每行等长，字符都在 legend 里登记
	for id: String in maps.keys():
		var def: Dictionary = maps[id]
		_require_fields(def, ["id", "name", "rows", "legend"], "maps/" + id)
		var rows: Array = def.get("rows", [])
		var legend: Dictionary = def.get("legend", {})
		if rows.is_empty():
			errors.append("maps/%s 的 rows 不能为空" % id)
			continue
		var expect_len := -1
		for i: int in rows.size():
			var row: String = str(rows[i])
			if expect_len < 0:
				expect_len = row.length()
			elif row.length() != expect_len:
				errors.append("maps/%s 第 %d 行长度 %d 与首行 %d 不一致" % [id, i + 1, row.length(), expect_len])
			for ch: String in row:
				if not legend.has(ch):
					errors.append("maps/%s 出现未登记的字符 \"%s\"" % [id, ch])

	# 经济配置：trappable 里的诡物必须存在
	var eco := cfg("economy")
	if not eco.is_empty():
		var trappable: Array = eco.get("trappable", [])
		for kind: Variant in trappable:
			var name := str(kind)
			if not monsters.has(name):
				errors.append("config/economy 的 trappable 引用了不存在的诡物 \"%s\"" % name)

	# 昼夜配置：三个分界点必须递增
	var dn := cfg("daynight")
	if not dn.is_empty():
		var dusk := float(dn.get("duskStart", 0.0))
		var night := float(dn.get("nightStart", 0.0))
		var dawn := float(dn.get("dawnStart", 0.0))
		if not (dusk < night and night < dawn):
			errors.append("config/daynight 必须满足 duskStart < nightStart < dawnStart")

	# 波次配置：kinds 里的诡物必须存在，mapId 必须是已登记的地图
	var waves := cfg("waves")
	if not waves.is_empty():
		var kinds: Array = waves.get("kinds", [])
		if kinds.is_empty():
			errors.append("config/waves 的 kinds 不能为空")
		for kind: Variant in kinds:
			var kind_name := str(kind)
			if not monsters.has(kind_name):
				errors.append("config/waves 的 kinds 引用了不存在的诡物 \"%s\"" % kind_name)
		var map_id := str(waves.get("mapId", ""))
		if map_id.is_empty():
			errors.append("config/waves 缺少 mapId")
		elif not maps.has(map_id):
			errors.append("config/waves 的 mapId 引用了不存在的地图 \"%s\"" % map_id)

	# 战斗配置：灼烧、攻击距离、抽燃料速度必须是正数
	var combat := cfg("combat")
	if not combat.is_empty():
		for field: String in ["lightBurnPerSec", "attackRange", "fireDrainPerSec"]:
			if not combat.has(field):
				errors.append("config/combat 缺少字段 %s" % field)
			elif not _is_number(combat[field]) or float(combat[field]) <= 0.0:
				errors.append("config/combat 的 %s 必须是正数" % field)

	# 玩家配置：速度必须是正数
	var player_cfg := cfg("player")
	if not player_cfg.is_empty():
		if not player_cfg.has("speed") or not _is_number(player_cfg["speed"]) or float(player_cfg["speed"]) <= 0.0:
			errors.append("config/player 的 speed 必须是正数")


func _require_fields(data: Dictionary, fields: Array, label: String) -> void:
	for f: String in fields:
		if not data.has(f):
			errors.append("%s 缺少字段 %s" % [label, f])


## 是否为数值（JSON 解析后整数也是 float）。
func _is_number(v: Variant) -> bool:
	var t := typeof(v)
	return t == TYPE_FLOAT or t == TYPE_INT
