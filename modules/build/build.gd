class_name BuildModule
extends Module
## 建造与升级树 + 箭塔射击 + 升级三选一词条。
##
## 对外能力（服务名见 core/services.gd）：
##   place / place_with_id / can_place / upgrade / upgrade_cost / remove
##   ids / def_of / pos_of / level_of
##   roll_perks / pending_perks / choose_perk / active_perks / stat_modifiers
##   ammo_of / refuel / durability_of / damage_building
##
## 规则：
##   - 放置要校验地图边界、格子可通行、不与已有建筑重叠；失败不扣钱不发事件。
##   - 放置与升级都按 data/buildings/<def>.json 的 cost 扣诡石，走 economy.spend。
##   - 升级先扣钱，再抽三个词条；玩家选完才真正升级并发出 building.upgraded。
##   - 箭塔自带供能池（弹药），每次开火消耗 1；打空后停火，可花诡石补充。
##     这样开局把 10 诡石全用来建塔也不会"建完就哑火"。地刺免费、可反复触发。
##   - 击杀只由 monsters.damage() 发 monster.killed，本模块不碰经济入账。
##
## 数值来自 data/config/build.json、perks.json 与 data/buildings/*.json。

var buildings: Dictionary = {}
var _next_id: int = 1
var _cfg: Dictionary = {}
var _map: Dictionary = {}
var _perk_cfg: Dictionary = {}
var _perks_by_id: Dictionary = {}
var _active_perk_ids: Array[String] = []
var _pending: Dictionary = {}
var _cooldowns: Dictionary = {}


func _init() -> void:
	module_name = Services.BUILD


func setup(game: Object) -> void:
	super.setup(game)
	game.register_service(Services.BUILD, self)
	game.bus().call("on", Events.BUILDING_DAMAGED, _on_building_damaged)
	_cfg = game.data().call("cfg", "build")
	_perk_cfg = game.data().call("cfg", "perks")
	var map_id := str(_cfg.get("mapId", ""))
	_map = game.data().call("map", map_id) if not map_id.is_empty() else {}
	for perk: Variant in _perk_cfg.get("perks", []):
		var entry: Dictionary = perk
		var id := str(entry.get("id", ""))
		if not id.is_empty():
			_perks_by_id[id] = entry


func tick(dt: float) -> void:
	if buildings.is_empty():
		return
	var monsters_obj: Object = game.call("service", Services.MONSTERS)
	if monsters_obj == null:
		return
	for id: String in buildings.keys():
		var b: Dictionary = buildings[id]
		var def_id := str(b["defId"])
		var def: Dictionary = game.data().call("building", def_id)
		var tags: Array = def.get("tags", [])
		# B-01~B-05/B-15：带 defense+ranged 的新建筑复用箭塔开火逻辑
		if def_id == "arrow_tower" or (tags.has("defense") and tags.has("ranged")):
			_tick_tower(id, b, dt, monsters_obj)
		elif def_id == "spike":
			_tick_spike(id, b, dt, monsters_obj)


# ---------- 放置与查询 ----------

## 放置建筑，返回建筑 id；失败返回空字符串。默认按等级 cost 扣诡石。
func place(def_id: String, pos: Vector3, level: int = 1, charge: bool = true) -> String:
	var prefix := str(_cfg.get("idPrefix", "b"))
	var id := ""
	# 找一个没用过的 id（避免 remove 后复用导致表现层残留）
	while true:
		id = "%s%d" % [prefix, _next_id]
		_next_id += 1
		if not buildings.has(id):
			break
	if not _place_as(id, def_id, pos, level, charge):
		return ""
	return id


## 用指定 id 放置（主场景的初始诡火用），返回是否成功。
func place_with_id(id: String, def_id: String, pos: Vector3, level: int = 1, charge: bool = true) -> bool:
	return _place_as(id, def_id, pos, level, charge)


## 能否在该位置放置（也检查余额）。
func can_place(def_id: String, pos: Vector3, level: int = 1) -> bool:
	if buildings.size() >= int(_cfg.get("maxBuildings", 64)):
		return false
	var def: Dictionary = game.data().call("building", def_id)
	if def.is_empty():
		return false
	var base: Dictionary = game.data().call("building_stats", def_id, level)
	if base.is_empty():
		return false
	var cells := _cells_for(pos, def)
	if cells.is_empty():
		return false
	for cell: Vector2i in cells:
		if not _walkable(cell):
			return false
	for other: Dictionary in buildings.values():
		var other_def: Dictionary = game.data().call("building", str(other["defId"]))
		for cell: Vector2i in _cells_for(other["pos"], other_def):
			if cells.has(cell):
				return false
	var cost_mul: float = float(_stat_modifiers(def_id).get("buildCostMul", 1.0))
	var cost: float = _base_cost(def_id, level) * cost_mul
	var eco: Object = game.call("service", Services.ECONOMY)
	if eco != null and not bool(eco.call("can_afford", cost)):
		return false
	return true


func ids() -> Array[String]:
	var result: Array[String] = []
	for id: String in buildings.keys():
		result.append(id)
	return result


func def_of(building_id: String) -> String:
	if not buildings.has(building_id):
		return ""
	return str((buildings[building_id] as Dictionary)["defId"])


func pos_of(building_id: String) -> Vector3:
	if not buildings.has(building_id):
		return Vector3.ZERO
	var p: Vector3 = (buildings[building_id] as Dictionary)["pos"]
	return p


func level_of(building_id: String) -> int:
	if not buildings.has(building_id):
		return 0
	return int((buildings[building_id] as Dictionary)["level"])


# ---------- 升级与拆除 ----------

## 某建筑升到 level 要多少钱（含词条倍率）。
func upgrade_cost(building_id: String, level: int) -> float:
	if not buildings.has(building_id):
		return 0.0
	var def_id := def_of(building_id)
	return _base_cost(def_id, level) * float(_stat_modifiers(def_id).get("buildCostMul", 1.0))


## 发起升级：扣钱 → 发词条选项 → 玩家选完才真正升级。
func upgrade(building_id: String, new_level: int) -> bool:
	if not buildings.has(building_id):
		return false
	if _pending.has(building_id):
		return false
	var b: Dictionary = buildings[building_id]
	var cur := int(b["level"])
	if new_level <= cur:
		return false
	var def_id := str(b["defId"])
	var base: Dictionary = game.data().call("building_stats", def_id, new_level)
	if base.is_empty():
		return false
	var cost := upgrade_cost(building_id, new_level)
	var eco: Object = game.call("service", Services.ECONOMY)
	if eco == null or not bool(eco.call("spend", cost)):
		return false

	var options := roll_perks(def_id, int(_perk_cfg.get("offerCount", 3)))
	if options.is_empty():
		_apply_upgrade(building_id, new_level)
		return true
	_pending[building_id] = {"newLevel": new_level, "options": options, "cost": cost}
	game.bus().call("emit", Events.PERK_OFFERED, {
		"buildingId": building_id, "options": options,
	})
	return true


## 当前等待玩家选择的词条：{ buildingId, newLevel, options }，没有则空字典。
func pending_perks() -> Dictionary:
	return _pending


## 玩家选词条。选完才应用等级与词条效果。
func choose_perk(perk_id: String) -> bool:
	if _pending.is_empty():
		return false
	var building_id := ""
	for key: String in _pending.keys():
		building_id = key
		break
	if building_id.is_empty():
		return false
	var pending: Dictionary = _pending[building_id]
	var options: Array = pending["options"]
	var found: Dictionary = {}
	for option: Variant in options:
		var entry: Dictionary = option
		if str(entry.get("id", "")) == perk_id:
			found = entry
			break
	if found.is_empty():
		return false
	_active_perk_ids.append(perk_id)
	_pending.erase(building_id)
	_apply_upgrade(building_id, int(pending["newLevel"]))
	game.bus().call("emit", Events.PERK_CHOSEN, {
		"buildingId": building_id,
		"perkId": perk_id,
		"effects": found.get("effects", {}),
	})
	return true


## 已选词条（含 name / rarity / effects），表现层可直接读。
func active_perks() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for id: String in _active_perk_ids:
		if _perks_by_id.has(id):
			result.append(_perks_by_id[id])
	return result


## 某建筑类型的词条倍率汇总（fire 模块也用它应用半径/容量词条）。
func stat_modifiers(def_id: String) -> Dictionary:
	return _stat_modifiers(def_id)


## 按权重抽 count 个不重复、且未选过的词条。只用 game.rng，同种子可复现。
func roll_perks(def_id: String, count: int) -> Array[Dictionary]:
	var pool: Array[Dictionary] = []
	for perk: Variant in _perk_cfg.get("perks", []):
		var entry: Dictionary = perk
		var target := str(entry.get("target", ""))
		if target != "all" and target != def_id:
			continue
		if _active_perk_ids.has(str(entry.get("id", ""))):
			continue
		pool.append(entry)
	var result: Array[Dictionary] = []
	while result.size() < count and not pool.is_empty():
		var total := 0.0
		for p: Dictionary in pool:
			total += maxf(0.0001, float(p.get("weight", 1.0)))
		var roll: float = game.rng.next() * total
		var picked := 0
		var acc := 0.0
		for i: int in range(pool.size()):
			acc += maxf(0.0001, float(pool[i].get("weight", 1.0)))
			if roll <= acc:
				picked = i
				break
		result.append(pool[picked])
		pool.remove_at(picked)
	return result


## 拆除建筑。不退款；fire 模块订阅 building.removed 后清掉对应诡火。
## 建筑当前耐久（不存在返回 0）。
func durability_of(building_id: String) -> float:
	if not buildings.has(building_id):
		return 0.0
	return float((buildings[building_id] as Dictionary).get("durability", 0.0))


## 建筑受击：扣耐久，归零则拆除。返回是否真的扣到血。
func damage_building(building_id: String, amount: float, _source: String = "") -> bool:
	if not buildings.has(building_id) or amount <= 0.0:
		return false
	var b: Dictionary = buildings[building_id]
	var left := float(b.get("durability", 0.0)) - amount
	if left <= 0.0:
		remove(building_id)
	else:
		b["durability"] = left
	return true


func _on_building_damaged(payload: Dictionary) -> void:
	damage_building(
		str(payload.get("id", "")),
		float(payload.get("amount", 0.0)),
		str(payload.get("source", ""))
	)


func remove(building_id: String) -> bool:
	if not buildings.has(building_id):
		return false
	buildings.erase(building_id)
	_cooldowns.erase(building_id)
	_pending.erase(building_id)
	game.bus().call("emit", Events.BUILDING_REMOVED, {"id": building_id})
	return true


# ---------- 箭塔供能 ----------

## 箭塔剩余供能（可发射次数）。非箭塔返回 0。
func ammo_of(building_id: String) -> float:
	if not buildings.has(building_id):
		return 0.0
	return float((buildings[building_id] as Dictionary).get("ammo", 0.0))


## 花诡石把箭塔供能补满。打空也能补，只要余额够。
func refuel(building_id: String) -> bool:
	if not buildings.has(building_id) or def_of(building_id) != "arrow_tower":
		return false
	var cost := float(_cfg.get("towerRefuelCost", 5.0))
	var eco: Object = game.call("service", Services.ECONOMY)
	if eco == null or not bool(eco.call("spend", cost)):
		return false
	buildings[building_id]["ammo"] = _full_ammo()
	return true


func _full_ammo() -> float:
	return float(_cfg.get("towerAmmo", 24.0))


# ---------- 内部 ----------

func tags_of_def(def_id: String) -> Array:
	var def: Dictionary = game.data().call("building", def_id)
	var tags: Variant = def.get("tags", [])
	return tags if tags is Array else []


func _place_as(id: String, def_id: String, pos: Vector3, level: int, charge: bool) -> bool:
	if id.is_empty() or buildings.has(id):
		return false
	if not can_place(def_id, pos, level):
		return false
	var eco: Object = game.call("service", Services.ECONOMY)
	if charge:
		var cost_mul: float = float(_stat_modifiers(def_id).get("buildCostMul", 1.0))
		var cost: float = _base_cost(def_id, level) * cost_mul
		if eco == null or not bool(eco.call("spend", cost)):
			return false
	buildings[id] = {"defId": def_id, "pos": pos, "level": level}
	# B-17 建筑耐久：从建筑定义读 durability，缺省按配置默认。旧建筑定义不变也能跑。
	var def: Dictionary = game.data().call("building", def_id)
	var durability := float(def.get("durability", _cfg.get("defaultDurability", 100.0)))
	buildings[id]["durability"] = durability
	buildings[id]["maxDurability"] = durability
	if def_id == "arrow_tower" or (tags_of_def(def_id).has("defense") and tags_of_def(def_id).has("ranged")):
		buildings[id]["ammo"] = _full_ammo()
	game.bus().call("emit", Events.BUILDING_PLACED, {
		"id": id, "defId": def_id, "pos": pos, "level": level,
	})
	return true


func _apply_upgrade(building_id: String, level: int) -> void:
	if not buildings.has(building_id):
		return
	var b: Dictionary = buildings[building_id]
	b["level"] = level
	if str(b["defId"]) == "arrow_tower":
		b["ammo"] = _full_ammo()
	game.bus().call("emit", Events.BUILDING_UPGRADED, {
		"id": building_id, "defId": str(b["defId"]), "level": level,
	})


func _base_cost(def_id: String, level: int) -> float:
	# cost 在 level 条目上，不在 stats 里（Data.building_stats 只返回 stats）
	var def: Dictionary = game.data().call("building", def_id)
	var levels: Array = def.get("levels", [])
	for entry: Variant in levels:
		var row: Dictionary = entry
		if int(row.get("level", 0)) == level:
			return float(row.get("cost", 0.0))
	return 0.0


func _stat_modifiers(def_id: String) -> Dictionary:
	var result: Dictionary = {}
	for perk_id: String in _active_perk_ids:
		if not _perks_by_id.has(perk_id):
			continue
		var perk: Dictionary = _perks_by_id[perk_id]
		var target := str(perk.get("target", ""))
		if target != "all" and target != def_id:
			continue
		var effects: Dictionary = perk.get("effects", {})
		for key: String in effects.keys():
			var value := float(effects[key])
			if key.ends_with("Mul"):
				result[key] = float(result.get(key, 1.0)) * value
			elif key.ends_with("Add"):
				result[key] = float(result.get(key, 0.0)) + value
			else:
				result[key] = value
	return result


func _stats_for(def_id: String, level: int) -> Dictionary:
	var base: Dictionary = game.data().call("building_stats", def_id, level)
	if base.is_empty():
		return base
	var mods := _stat_modifiers(def_id)
	var pairs := {
		"rangeMul": "range",
		"damageMul": "damage",
		"cooldownMul": "cooldown",
		"triggerRadiusMul": "triggerRadius",
	}
	for mod_key: String in pairs.keys():
		if mods.has(mod_key):
			var field := str(pairs[mod_key])
			if base.has(field):
				base[field] = float(base[field]) * float(mods[mod_key])
	return base


# ---------- 地图格子 ----------

func _cell_of(pos: Vector3) -> Vector2i:
	var rows: Array = _map.get("rows", [])
	if rows.is_empty():
		return Vector2i(-1, -1)
	var cell := float(_map.get("cellSize", 2.0))
	var cols := str(rows[0]).length()
	return Vector2i(
		int(round(pos.x / cell + float(cols - 1) * 0.5)),
		int(round(pos.z / cell + float(rows.size() - 1) * 0.5))
	)


func _walkable(cell: Vector2i) -> bool:
	var rows: Array = _map.get("rows", [])
	var legend: Dictionary = _map.get("legend", {})
	if cell.x < 0 or cell.y < 0 or cell.y >= rows.size():
		return false
	var row := str(rows[cell.y])
	if cell.x >= row.length():
		return false
	var ch := row[cell.x]
	if not legend.has(ch):
		return false
	return bool((legend[ch] as Dictionary).get("walkable", true))


func _cells_for(pos: Vector3, def: Dictionary) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	var footprint: Dictionary = def.get("footprint", {})
	var w := maxi(1, int(footprint.get("w", 1)))
	var d := maxi(1, int(footprint.get("d", 1)))
	var center := _cell_of(pos)
	var start_c := center.x - int(floor(float(w - 1) * 0.5))
	var start_r := center.y - int(floor(float(d - 1) * 0.5))
	for dr: int in range(d):
		for dc: int in range(w):
			result.append(Vector2i(start_c + dc, start_r + dr))
	return result


# ---------- 防御塔 tick ----------

func _tick_tower(id: String, b: Dictionary, dt: float, monsters_obj: Object) -> void:
	var cd := float(_cooldowns.get(id, 0.0)) - dt
	if cd > 0.0:
		_cooldowns[id] = cd
		return
	var ammo := float(b.get("ammo", 0.0))
	if ammo <= 0.0:
		_cooldowns[id] = 0.0
		return
	var stats := _stats_for(str(b["defId"]), int(b["level"]))
	var target := _nearest_monster(monsters_obj, b["pos"], float(stats.get("range", 0.0)))
	if target.is_empty():
		_cooldowns[id] = 0.0
		return
	# 每发消耗 1 点内置供能；打空就停火，与钱包余额无关。
	b["ammo"] = ammo - 1.0
	var damage := float(stats.get("damage", 0.0))
	# 立体防线：贴着城墙的箭塔拿到高度加成
	var defense: Object = game.call("service", Services.DEFENSE)
	if defense != null:
		damage *= maxf(float(defense.call("tower_bonus_at", b["pos"])), 0.1)
	# B-04 炮塔：溅射 + 元素伤害；noCorpse 时走不留尸体的击杀路径
	var splash := float(stats.get("splash", 0.0))
	if splash > 0.0:
		for mid: String in monsters_obj.call("ids"):
			if mid == target:
				continue
			var mp: Vector3 = monsters_obj.call("pos_of", mid)
			if Vector2(mp.x - b["pos"].x, mp.z - b["pos"].z).length() <= splash:
				monsters_obj.call("damage", mid, damage * 0.5)
	if bool(stats.get("noCorpse", false)):
		monsters_obj.call("damage_with", target, damage, "blast")
	else:
		monsters_obj.call("damage", target, damage)
	game.bus().call("emit", Events.TOWER_FIRED, {
		"id": id, "defId": str(b["defId"]), "pos": b["pos"], "targetId": target,
	})
	_cooldowns[id] = maxf(0.1, float(stats.get("cooldown", 1.0)))


func _tick_spike(id: String, b: Dictionary, dt: float, monsters_obj: Object) -> void:
	var cd := float(_cooldowns.get(id, 0.0)) - dt
	if cd > 0.0:
		_cooldowns[id] = cd
		return
	var stats := _stats_for("spike", int(b["level"]))
	var radius := float(stats.get("triggerRadius", 0.0))
	var targets: Array[String] = []
	for mid: String in monsters_obj.call("ids"):
		var p: Vector3 = monsters_obj.call("pos_of", mid)
		if Vector2(p.x - b["pos"].x, p.z - b["pos"].z).length() <= radius:
			targets.append(mid)
	if targets.is_empty():
		_cooldowns[id] = 0.0
		return
	for mid: String in targets:
		monsters_obj.call("damage", mid, float(stats.get("damage", 0.0)))
	game.bus().call("emit", Events.TOWER_FIRED, {
		"id": id, "defId": "spike", "pos": b["pos"], "targetId": targets[0],
	})
	_cooldowns[id] = maxf(0.1, float(stats.get("cooldown", 1.0)))


func _nearest_monster(monsters_obj: Object, pos: Vector3, radius: float) -> String:
	var best := ""
	var best_dist := INF
	for id: String in monsters_obj.call("ids"):
		var p: Vector3 = monsters_obj.call("pos_of", id)
		var d := Vector2(p.x - pos.x, p.z - pos.z).length()
		if d <= radius and d < best_dist:
			best_dist = d
			best = id
	return best
