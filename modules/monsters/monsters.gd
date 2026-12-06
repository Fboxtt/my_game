class_name MonstersModule
extends Module
## 诡物模块：生成、趋光移动、光圈灼烧、攻击诡火、死亡结算、天亮撤退。
##
## 核心规则（来自原著）：诡物怕光。夜里诡物从圈外扑向诡火，
## 进到光圈里会被灼烧，贴近诡火就抽它的燃料。
##
## 对外能力（服务名见 core/services.gd）：
##   - spawn(kind, pos) -> String   生成一只，返回 id；种类不存在返回 ""
##   - count() -> int               当前存活数量
##   - ids() -> Array[String]       所有存活 id
##   - pos_of(id) -> Vector3        位置
##   - kind_of(id) -> String        种类
##   - state_of(id) -> String       walk / attack
##   - clear(reason)                清场
##
## 发出事件：monster.spawned / monster.killed / monster.removed
## 订阅事件：phase.changed（天亮撤退）
##
## 数值来自 `data/config/combat.json`（灼烧、攻击距离、抽燃料速度）
## 与 `data/monsters/*.json`（hp / speed / guishi / altitude）。
##
## 已知限制：不做寻路，直线走向最近的诡火，会穿过岩石格。

const STATE_WALK := "walk"
const STATE_ATTACK := "attack"

## 存活诡物：id -> { "id", "kind", "pos", "hp", "maxHp", "speed", "state", "targetFire" }
var monsters: Dictionary = {}

var _next_id: int = 1
## 光圈内每秒灼烧伤害
var _light_burn: float = 6.0
## 离诡火多近算"贴上了"
var _attack_range: float = 1.5
## 贴上后每秒抽走多少燃料
var _fire_drain: float = 0.5


func _init() -> void:
	module_name = Services.MONSTERS


func setup(game: Object) -> void:
	super.setup(game)
	game.register_service(Services.MONSTERS, self)
	var combat: Dictionary = game.data().call("cfg", "combat")
	_light_burn = float(combat.get("lightBurnPerSec", 6.0))
	_attack_range = float(combat.get("attackRange", 1.5))
	_fire_drain = float(combat.get("fireDrainPerSec", 0.5))
	game.bus().call("on", Events.PHASE_CHANGED, _on_phase_changed)


func tick(dt: float) -> void:
	if monsters.is_empty():
		return
	var fire: Object = game.call("service", Services.FIRE)
	var ids: Array = monsters.keys()
	for id: String in ids:
		# 本轮里可能被前面的逻辑移除，先确认还在
		if not monsters.has(id):
			continue
		var m: Dictionary = monsters[id]
		var pos: Vector3 = m["pos"]

		# 1) 光圈灼烧：进了光圈就掉血
		if fire != null and bool(fire.call("is_safe", pos)):
			m["hp"] = float(m["hp"]) - _light_burn * dt
			if float(m["hp"]) <= 0.0:
				_kill(id, m)
				continue
		if fire == null:
			continue

		# 2) 找最近且还亮着的诡火
		var target_id := _nearest_alive_fire(fire, pos)
		m["targetFire"] = target_id
		if target_id.is_empty():
			# 没有亮着的诡火：原地待着
			m["state"] = STATE_WALK
			continue

		var center: Vector3 = fire.call("pos_of", target_id)
		var to := Vector3(center.x - pos.x, 0.0, center.z - pos.z)
		var dist := to.length()

		# 3) 贴上了：抽燃料
		if dist <= _attack_range:
			m["state"] = STATE_ATTACK
			fire.call("drain_fuel", target_id, _fire_drain * dt)
			continue

		# 4) 没贴上：继续走（只动水平面，飞行高度保持不变）
		m["state"] = STATE_WALK
		var step := float(m["speed"]) * dt
		if step >= dist:
			pos = Vector3(center.x, pos.y, center.z)
		else:
			pos += to / dist * step
		m["pos"] = pos


# ---------- 对外服务 ----------

## 生成一只诡物。kind 不存在返回 ""。pos 的 y 会被换成该种类的飞行高度。
func spawn(kind: String, pos: Vector3) -> String:
	var def: Dictionary = game.data().call("monster", kind)
	if def.is_empty():
		return ""
	var id := "m%d" % _next_id
	_next_id += 1
	var hp := float(def.get("hp", 10.0))
	var start := Vector3(pos.x, float(def.get("altitude", 0.0)), pos.z)
	monsters[id] = {
		"id": id,
		"kind": kind,
		"pos": start,
		"hp": hp,
		"maxHp": hp,
		"speed": float(def.get("speed", 2.0)),
		"state": STATE_WALK,
		"targetFire": "",
	}
	game.bus().call("emit", Events.MONSTER_SPAWNED, {"id": id, "kind": kind, "pos": start})
	return id


## 当前存活数量。
func count() -> int:
	return monsters.size()


## 所有存活 id。
func ids() -> Array[String]:
	var result: Array[String] = []
	for id: String in monsters.keys():
		result.append(id)
	return result


## 某只的位置。不存在返回 Vector3.ZERO。
func pos_of(id: String) -> Vector3:
	if not monsters.has(id):
		return Vector3.ZERO
	var m: Dictionary = monsters[id]
	var p: Vector3 = m["pos"]
	return p


## 某只的种类。不存在返回 ""。
func kind_of(id: String) -> String:
	if not monsters.has(id):
		return ""
	var m: Dictionary = monsters[id]
	return str(m["kind"])


## 某只的状态：walk / attack。不存在返回 ""。
func state_of(id: String) -> String:
	if not monsters.has(id):
		return ""
	var m: Dictionary = monsters[id]
	return str(m["state"])


## 某只的当前生命。不存在返回 0。
func hp_of(id: String) -> float:
	if not monsters.has(id):
		return 0.0
	var m: Dictionary = monsters[id]
	return float(m["hp"])


## 清场：移除所有诡物，不算击杀（不给诡石）。reason 写进 monster.removed 事件。
func clear(reason: String = "cleared") -> void:
	var ids: Array = monsters.keys()
	for id: String in ids:
		monsters.erase(id)
		game.bus().call("emit", Events.MONSTER_REMOVED, {"id": id, "reason": reason})


# ---------- 内部 ----------

func _kill(id: String, m: Dictionary) -> void:
	var kind := str(m["kind"])
	var pos: Vector3 = m["pos"]
	var def: Dictionary = game.data().call("monster", kind)
	var reward := float(def.get("guishi", 0.0))
	monsters.erase(id)
	# 先移除再发事件：订阅者（经济、渲染）在回调里读到的状态已经是一致的
	game.bus().call("emit", Events.MONSTER_KILLED, {
		"id": id, "kind": kind, "pos": pos, "guishi": reward,
	})


## 最近且还亮着的诡火 id。没有返回 ""。
func _nearest_alive_fire(fire: Object, pos: Vector3) -> String:
	var best := ""
	var best_dist := INF
	var fire_ids: Array = fire.call("fire_ids")
	for id: String in fire_ids:
		if not bool(fire.call("is_alive", id)):
			continue
		var center: Vector3 = fire.call("pos_of", id)
		var d := Vector2(center.x - pos.x, center.z - pos.z).length()
		if d < best_dist:
			best_dist = d
			best = id
	return best


func _on_phase_changed(payload: Dictionary) -> void:
	# 天亮：诡物退散（不给诡石）
	if str(payload.get("phase", "")) == Clock.PHASE_DAY:
		clear("dawn")
