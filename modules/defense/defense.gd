class_name DefenseModule
extends Module
## 立体防线：城墙阻挡寻路、绞肉机范围杀伤、贴墙箭塔伤害加成。
##
## 对外服务（Services.DEFENSE）：
##   tower_bonus_at(pos) / wall_count / grinder_count / walls / grinders / tick
## 订阅事件：building.placed / building.removed
## 发出事件：defense.grinder
##
## 城墙与绞肉机的记录由建筑事件维护；模块装配时也会从 build 服务补齐已有建筑。
## 绞肉机冷却按建筑 id 独立计时，属于内部状态，不对外暴露。

const FALLBACK_RADIUS := 2.0
const FALLBACK_DAMAGE := 10.0
const FALLBACK_COOLDOWN := 0.8

var _cfg: Dictionary = {}
## id -> { "id", "defId", "pos", "level" }
var _walls: Dictionary = {}
var _grinders: Dictionary = {}
## 绞肉机剩余冷却秒数，key 为建筑 id（内部字段，不与公共 API 冲突）。
var _grinder_cd: Dictionary = {}


func _init() -> void:
	module_name = Services.DEFENSE


func setup(game: Object) -> void:
	super.setup(game)
	game.register_service(Services.DEFENSE, self)
	_cfg = game.data().call("cfg", "defense")
	_walls.clear()
	_grinders.clear()
	_grinder_cd.clear()
	game.bus().call("on", Events.BUILDING_PLACED, _on_building_placed)
	game.bus().call("on", Events.BUILDING_REMOVED, _on_building_removed)
	_sync_from_build()


# ---------- 对外服务 ----------

## 箭塔贴墙伤害倍率：半径内每面墙 +towerBonusPerWall，无墙为 1.0，封顶 towerBonusCap。
func tower_bonus_at(pos: Vector3) -> float:
	var radius := float(_cfg.get("wallAdjacentRadius", 3.0))
	var per_wall := float(_cfg.get("towerBonusPerWall", 0.15))
	var cap := maxf(1.0, float(_cfg.get("towerBonusCap", 1.6)))
	var nearby := 0
	for id: String in _walls.keys():
		var wall_pos: Variant = (_walls[id] as Dictionary).get("pos", Vector3.ZERO)
		if not (wall_pos is Vector3):
			continue
		var dx: float = (wall_pos as Vector3).x - pos.x
		var dz: float = (wall_pos as Vector3).z - pos.z
		if sqrt(dx * dx + dz * dz) <= radius:
			nearby += 1
	if nearby == 0:
		return 1.0
	return minf(cap, 1.0 + per_wall * float(nearby))


func wall_count() -> int:
	return _walls.size()


func grinder_count() -> int:
	return _grinders.size()


func walls() -> Array[Dictionary]:
	return _snapshot(_walls)


func grinders() -> Array[Dictionary]:
	return _snapshot(_grinders)


## 每台绞肉机独立冷却；到点对 triggerRadius 内的诡物造成伤害，命中才发事件。
func tick(dt: float) -> void:
	if _grinders.is_empty() or dt <= 0.0:
		return
	var monsters_obj: Object = game.call("service", Services.MONSTERS)
	if monsters_obj == null:
		return
	for id: String in _grinders.keys():
		var remain := float(_grinder_cd.get(id, 0.0)) - dt
		if remain > 0.0:
			_grinder_cd[id] = remain
			continue
		_grinder_cd[id] = 0.0
		var grinder: Dictionary = _grinders[id]
		var stats: Dictionary = game.data().call(
			"building_stats", str(grinder.get("defId", "")), int(grinder.get("level", 1))
		)
		if stats.is_empty():
			stats = _fallback_stats(int(grinder.get("level", 1)))
		var radius := maxf(0.0, float(stats.get("triggerRadius", FALLBACK_RADIUS)))
		var damage := maxf(0.0, float(stats.get("damage", FALLBACK_DAMAGE)))
		var cooldown := maxf(0.0, float(stats.get("cooldown", FALLBACK_COOLDOWN)))
		var center: Variant = grinder.get("pos", Vector3.ZERO)
		if not (center is Vector3):
			center = Vector3.ZERO
		var hits := 0
		for mid_v: Variant in monsters_obj.call("ids"):
			var mid := str(mid_v)
			var mpos: Variant = monsters_obj.call("pos_of", mid)
			if not (mpos is Vector3):
				continue
			if (center as Vector3).distance_to(mpos as Vector3) > radius:
				continue
			if bool(monsters_obj.call("damage", mid, damage)):
				hits += 1
		if hits == 0:
			continue
		_grinder_cd[id] = cooldown
		game.bus().call("emit", Events.DEFENSE_GRINDER, {
			"id": id, "pos": center, "count": hits,
		})


# ---------- 事件订阅 ----------

func _on_building_placed(payload: Dictionary) -> void:
	var id := str(payload.get("id", ""))
	if id.is_empty() or _walls.has(id) or _grinders.has(id):
		return
	var def_id := str(payload.get("defId", ""))
	if def_id == str(_cfg.get("wallDefId", "wall")):
		_walls[id] = _record(id, def_id, payload)
		_set_blocked(payload.get("pos", Vector3.ZERO), true)
	elif def_id == str(_cfg.get("grinderDefId", "grinder")):
		_grinders[id] = _record(id, def_id, payload)


func _on_building_removed(payload: Dictionary) -> void:
	var id := str(payload.get("id", ""))
	if _walls.has(id):
		_set_blocked((_walls[id] as Dictionary).get("pos", Vector3.ZERO), false)
		_walls.erase(id)
	if _grinders.has(id):
		_grinders.erase(id)
		_grinder_cd.erase(id)


# ---------- 内部 ----------

## 装配时补齐 build 服务里已有的墙与绞肉机（事件之后放置的仍走事件）。
func _sync_from_build() -> void:
	var build_obj: Object = game.call("service", Services.BUILD)
	if build_obj == null:
		return
	for id_v: Variant in build_obj.call("ids"):
		var id := str(id_v)
		if _walls.has(id) or _grinders.has(id):
			continue
		_on_building_placed({
			"id": id,
			"defId": str(build_obj.call("def_of", id)),
			"pos": build_obj.call("pos_of", id),
			"level": int(build_obj.call("level_of", id)),
		})


func _record(id: String, def_id: String, payload: Dictionary) -> Dictionary:
	var pos: Variant = payload.get("pos", Vector3.ZERO)
	if not (pos is Vector3):
		pos = Vector3.ZERO
	return {
		"id": id,
		"defId": def_id,
		"pos": pos,
		"level": maxi(1, int(payload.get("level", 1))),
	}


func _set_blocked(pos: Variant, blocked: bool) -> void:
	var nav: Object = game.call("service", Services.NAV)
	if nav != null:
		nav.call("set_blocked", pos if pos is Vector3 else Vector3.ZERO, blocked)


func _snapshot(records: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for id: String in records.keys():
		var rec: Dictionary = records[id]
		out.append({
			"id": id,
			"defId": str(rec.get("defId", "")),
			"pos": rec.get("pos", Vector3.ZERO),
			"level": int(rec.get("level", 1)),
		})
	return out


## building_stats 读不到时按配置兜底，冷却按等级取数组（越界取末端）。
func _fallback_stats(level: int) -> Dictionary:
	var levels: Array = _cfg.get("grinderCooldownByLevel", [])
	var cooldown := FALLBACK_COOLDOWN
	if not levels.is_empty():
		cooldown = float(levels[clampi(level - 1, 0, levels.size() - 1)])
	return {
		"triggerRadius": float(_cfg.get("grinderTriggerRadius", FALLBACK_RADIUS)),
		"damage": float(_cfg.get("grinderDamage", FALLBACK_DAMAGE)),
		"cooldown": cooldown,
	}
