class_name EcologyModule
extends Module
## 生态侵染度场（WP-16 / TASKBOARD_R2 第5节）。
##
## 侵染度是 0~100 的区域值，决定区域能存在什么生物（净土/微侵染/侵染/深侵染/诡域）。
## 核心咬合：诡火光圈内侵染归零 → 正常生物才能存活 → 玩家扩张光圈等于扩张生态边界。
## 血雾/尸堆/献祭提升局部侵染，清理尸堆降低侵染。
## 侵染区内生物面临三条路：死亡 / 诡异化 / 变异（概率数据驱动）。
##
## 对外服务：Services.ECOLOGY
##   corruption_at(pos) / add_corruption(pos, delta, source) / purify(pos, radius)
##   tier_of(pos) / tier_name(value) / resolve_creature(species, pos) -> Dictionary
##   mutant_of(id) / plant_of(id) / ghost_of(id) / species_ids()
## 发出事件：corruption.changed / creature.ghostified / creature.mutated / creature.died
## 订阅事件：血雾、献祭、怪物死亡（尸体堆积）

## 侵染格子边长（米）。量化存储避免无限增长。
const CELL := 4.0

var _cfg: Dictionary = {}
var _corruption_root: Dictionary = {}
var _cells: Dictionary = {}  # Vector3i -> float
var _tiers: Array = []
var _species: Dictionary = {}
var _mutants: Dictionary = {}
var _plants: Dictionary = {}
var _ghosts: Dictionary = {}
var _eating: Dictionary = {}
## 本帧是否有格子变化（用于节流事件）
var _dirty: Dictionary = {}


func _init() -> void:
	module_name = Services.ECOLOGY


func setup(game_obj: Object) -> void:
	super.setup(game_obj)
	game.register_service(Services.ECOLOGY, self)
	_cfg = game.data().call("cfg", "ecology")
	var c: Dictionary = _cfg.get("corruption", {})
	_corruption_root = c.duplicate()
	_tiers = (c.get("tiers", []) as Array).duplicate()
	_species = (_cfg.get("species", {}) as Dictionary).duplicate()
	_mutants = (_cfg.get("mutants", {}) as Dictionary).duplicate()
	_plants = (_cfg.get("plants", {}) as Dictionary).duplicate()
	_ghosts = (_cfg.get("ghostified", {}) as Dictionary).duplicate()
	_eating = (_cfg.get("eating", {}) as Dictionary).duplicate()
	_cells.clear()
	_dirty.clear()
	var bus: Node = game.bus()
	bus.call("on", Events.RITUAL_SACRIFICED, _on_sacrifice)
	bus.call("on", Events.MONSTER_KILLED, _on_monster_killed)


func tick(dt: float) -> void:
	# 侵染度缓慢回落（远离侵染源时），并推送变化事件。
	# 只在有格子时遍历，规模小（地图格数有限）。
	var max_val := float(_corruption_root.get("max", 100.0))
	for key: Variant in _cells.keys():
		var v := float(_cells[key])
		if v > 0.0:
			v = maxf(0.0, v - dt * 0.05)
			_cells[key] = v
	for key: Variant in _dirty.keys():
		var v2 := float(_cells.get(key, 0.0))
		game.bus().call("emit", Events.CORRUPTION_CHANGED, {
			"pos": _cell_center(key as Vector3i), "value": v2, "tier": tier_index(v2),
		})
	_dirty.clear()


# ---------- 侵染度场 ----------

static func _cell_key(pos: Vector3) -> Vector3i:
	return Vector3i(
		int(floor(pos.x / CELL)),
		int(floor(pos.y / CELL)),
		int(floor(pos.z / CELL))
	)


static func _cell_center(key: Vector3i) -> Vector3:
	return Vector3(
		(float(key.x) + 0.5) * CELL,
		(float(key.y) + 0.5) * CELL,
		(float(key.z) + 0.5) * CELL
	)


## 查询某位置侵染度（0~100）。诡火圈内由 purify 归零。
func corruption_at(pos: Vector3) -> float:
	return clampf(float(_cells.get(_cell_key(pos), 0.0)), 0.0, float(_corruption_root.get("max", 100.0)))


## 增加/减少侵染度。source 仅用于日志/调试。
func add_corruption(pos: Vector3, delta: float, source: String = "") -> float:
	var key := _cell_key(pos)
	var max_val := float(_corruption_root.get("max", 100.0))
	var v := clampf(float(_cells.get(key, 0.0)) + delta, 0.0, max_val)
	_cells[key] = v
	_dirty[key] = true
	return v


## 直接设定侵染度。
func set_corruption(pos: Vector3, value: float) -> float:
	var key := _cell_key(pos)
	var v := clampf(value, 0.0, float(_corruption_root.get("max", 100.0)))
	_cells[key] = v
	_dirty[key] = true
	return v


## 诡火净化：范围内侵染度归零（AN/EC-02 核心机制）。
func purify(pos: Vector3, radius: float) -> void:
	var r2 := radius * radius
	for key: Variant in _cells.keys():
		var k := key as Vector3i
		if _cell_center(k).distance_squared_to(pos) <= r2:
			_cells[k] = 0.0
			_dirty[k] = true


## 血雾/尸堆等来源的默认增量。
func source_delta(source: String) -> float:
	var src: Dictionary = _corruption_root.get("sources", {})
	return float(src.get(source, 0.0))


# ---------- 分档 ----------

## 侵染度 -> 档位序号（0=净土 ... 4=诡域）。
func tier_index(value: float) -> int:
	for i: int in _tiers.size():
		var t: Dictionary = _tiers[i]
		if value >= float(t.get("min", 0)) and value <= float(t.get("max", 0)):
			return i
	return _tiers.size() - 1


## 位置 -> 档位名。
func tier_name_at(pos: Vector3) -> String:
	return tier_name(corruption_at(pos))


## 侵染度 -> 档位名。
func tier_name(value: float) -> String:
	var i := tier_index(value)
	if i >= 0 and i < _tiers.size():
		return str((_tiers[i] as Dictionary).get("name", ""))
	return ""


## 档位定义列表（只读副本）。
func tiers() -> Array:
	return _tiers.duplicate()


# ---------- 三条路判定 ----------

## 判定某物种在给定位置的结局。返回 { outcome, assetId, species }。
## outcome: "die" / "ghostify" / "mutate" / "survive"
## 使用 game.rng 保证确定性（存档可复现）。
func resolve_creature(species: String, pos: Vector3) -> Dictionary:
	var def: Dictionary = _species.get(species, {})
	if def.is_empty():
		return {"outcome": "survive", "assetId": "", "species": species}
	var corruption := corruption_at(pos)
	var tol := float(def.get("corruptionTolerance", 0.0))
	var result := {"outcome": "survive", "assetId": str(def.get("assetId", "")), "species": species}
	# 侵染度未超耐受 → 存活（净土/微侵染的正常生物）
	if corruption <= tol or corruption <= 0.0:
		return result
	# 超过耐受：按概率三选一，剩余概率死亡
	var roll := _roll()
	var mut := float(def.get("mutationChance", 0.0))
	var ghost := float(def.get("ghostifyChance", 0.0))
	if roll < ghost:
		result["outcome"] = "ghostify"
		result["assetId"] = str(def.get("ghostForm", ""))
		game.bus().call("emit", Events.CREATURE_GHOSTIFIED, {
			"species": species, "pos": pos, "assetId": result["assetId"],
		})
	elif roll < ghost + mut:
		result["outcome"] = "mutate"
		result["assetId"] = str(def.get("mutantForm", ""))
		game.bus().call("emit", Events.CREATURE_MUTATED, {
			"species": species, "pos": pos, "assetId": result["assetId"],
		})
	else:
		result["outcome"] = "die"
		game.bus().call("emit", Events.CREATURE_DIED, {"species": species, "pos": pos})
	return result


func _roll() -> float:
	if game.rng != null and game.rng.has_method("next"):
		return float(game.rng.call("next"))
	return randf()


# ---------- 定义查询 ----------

func species_ids() -> Array:
	return _species.keys()


func species_def(id: String) -> Dictionary:
	return (_species.get(id, {}) as Dictionary).duplicate()


func mutant_of(id: String) -> Dictionary:
	return (_mutants.get(id, {}) as Dictionary).duplicate()


func mutants() -> Dictionary:
	return _mutants.duplicate()


func plant_of(id: String) -> Dictionary:
	return (_plants.get(id, {}) as Dictionary).duplicate()


func plants() -> Dictionary:
	return _plants.duplicate()


func ghost_of(id: String) -> Dictionary:
	return (_ghosts.get(id, {}) as Dictionary).duplicate()


func ghostified() -> Dictionary:
	return _ghosts.duplicate()


## 生吃诡物的中毒代价。
func raw_ghost_penalty() -> Dictionary:
	return (_eating.get("rawGhost", {}) as Dictionary).duplicate()


## 屠宰理智代价分级。
func slaughter_sanity() -> Dictionary:
	var e: Dictionary = _eating.get("slaughterSanity", {})
	return e.duplicate()


# ---------- 事件回调 ----------

func _on_sacrifice(payload: Dictionary) -> void:
	var delta := source_delta("sacrifice")
	if delta != 0.0:
		var pos: Vector3 = payload.get("pos", Vector3.ZERO)
		add_corruption(pos, delta, "sacrifice")


func _on_monster_killed(payload: Dictionary) -> void:
	var delta := source_delta("corpsePile")
	if delta != 0.0:
		var pos: Vector3 = payload.get("pos", Vector3.ZERO)
		add_corruption(pos, delta, "corpsePile")


## 当前有侵染的格子数（自检用）。
func cell_count() -> int:
	return _cells.size()
