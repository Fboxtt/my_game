class_name MonstersModule
extends Module
## 诡物模块：生成、趋光/追人移动、光圈灼烧、攻击诡火与玩家、死亡结算、天亮撤退。
##
## 核心规则（来自原著）：诡物怕光。夜里诡物从圈外扑向诡火，
## 进到光圈里会被灼烧，贴近诡火就抽燃料；圈外的玩家会被追击，光圈内免疫。
##
## 对外能力（服务名见 core/services.gd）：
##   spawn / count / ids / pos_of / kind_of / hp_of / state_of / damage / clear
##
## 发出事件：monster.spawned / monster.killed / monster.removed
## 订阅事件：phase.changed（天亮撤退）
##
## 数值来自 data/config/combat.json 与 data/monsters/*.json（hp/speed/guishi/attack/altitude）。
## 有 nav 服务时地面诡物沿路径走，飞行诡物直线飞；没有 nav 服务时全部直线走。

const STATE_WALK := "walk"
const STATE_ATTACK := "attack"
const STATE_CHASE := "chase"
const STATE_HIT := "hit"

var monsters: Dictionary = {}
var _next_id: int = 1
var _light_burn: float = 6.0
var _attack_range: float = 1.5
var _fire_drain: float = 0.5
var _chase_radius: float = 8.0
var _player_range: float = 1.5


func _init() -> void:
	module_name = Services.MONSTERS


func setup(game: Object) -> void:
	super.setup(game)
	game.register_service(Services.MONSTERS, self)
	var combat: Dictionary = game.data().call("cfg", "combat")
	_light_burn = float(combat.get("lightBurnPerSec", 6.0))
	_attack_range = float(combat.get("attackRange", 1.5))
	_fire_drain = float(combat.get("fireDrainPerSec", 0.5))
	_chase_radius = float(combat.get("chaseRadius", 8.0))
	_player_range = float(combat.get("playerAttackRange", _attack_range))
	game.bus().call("on", Events.PHASE_CHANGED, _on_phase_changed)


func tick(dt: float) -> void:
	if monsters.is_empty():
		return
	var fire: Object = game.call("service", Services.FIRE)
	var player: Object = game.call("service", Services.PLAYER)
	var ids: Array = monsters.keys()
	for id: String in ids:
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

		# 2) 圈外遇玩家：追击/攻击。光圈内玩家免疫（怕光）
		if player != null and not bool(player.call("is_dead")) and not bool(player.call("is_safe")):
			var ppos: Vector3 = player.call("position")
			var pdist := _flat_distance(pos, ppos)
			if pdist <= _chase_radius:
				if pdist <= _player_range:
					m["state"] = STATE_HIT
					player.call("damage", float(m["attack"]) * dt, "monster")
				else:
					m["state"] = STATE_CHASE
					_step_toward(m, ppos, float(m["speed"]) * dt)
				continue

		if fire == null:
			continue

		# 3) 找最近且还亮着的诡火
		var target_id := _nearest_alive_fire(fire, pos)
		m["targetFire"] = target_id
		if target_id.is_empty():
			m["state"] = STATE_WALK
			continue

		var center: Vector3 = fire.call("pos_of", target_id)
		var dist := _flat_distance(pos, center)

		# 4) 贴上了：抽燃料
		if dist <= _attack_range:
			m["state"] = STATE_ATTACK
			fire.call("drain_fuel", target_id, _fire_drain * dt)
			continue

		# 5) 没贴上：趋光移动
		m["state"] = STATE_WALK
		_step_toward(m, center, float(m["speed"]) * dt)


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
		"attack": float(def.get("attack", 1.0)),
		"flying": bool(def.get("flying", false)) or float(def.get("altitude", 0.0)) > 0.0,
		"state": STATE_WALK,
		"targetFire": "",
		"path": [],
		"pathIndex": 0,
		"pathKey": "",
	}
	game.bus().call("emit", Events.MONSTER_SPAWNED, {"id": id, "kind": kind, "pos": start})
	return id


func count() -> int:
	return monsters.size()


func ids() -> Array[String]:
	var result: Array[String] = []
	for id: String in monsters.keys():
		result.append(id)
	return result


func pos_of(id: String) -> Vector3:
	if not monsters.has(id):
		return Vector3.ZERO
	var p: Vector3 = (monsters[id] as Dictionary)["pos"]
	return p


func kind_of(id: String) -> String:
	if not monsters.has(id):
		return ""
	return str((monsters[id] as Dictionary)["kind"])


## 状态：walk / attack / chase / hit。不存在返回空。
func state_of(id: String) -> String:
	if not monsters.has(id):
		return ""
	return str((monsters[id] as Dictionary)["state"])


func hp_of(id: String) -> float:
	if not monsters.has(id):
		return 0.0
	return float((monsters[id] as Dictionary)["hp"])


## 造成伤害。死亡时只发一次 monster.killed，供箭塔/地刺调用。
func damage(id: String, amount: float) -> bool:
	if not monsters.has(id) or amount <= 0.0:
		return false
	var m: Dictionary = monsters[id]
	m["hp"] = float(m["hp"]) - amount
	if float(m["hp"]) <= 0.0:
		_kill(id, m)
	return true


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
	game.bus().call("emit", Events.MONSTER_KILLED, {
		"id": id, "kind": kind, "pos": pos, "guishi": reward,
	})


func _flat_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func _step_toward(m: Dictionary, target: Vector3, step: float) -> void:
	var pos: Vector3 = m["pos"]
	var nav: Object = game.call("service", Services.NAV)
	if nav == null or bool(m["flying"]):
		var to := Vector3(target.x - pos.x, 0.0, target.z - pos.z)
		var dist := to.length()
		if dist <= step:
			pos = Vector3(target.x, pos.y, target.z)
		elif dist > 0.0001:
			pos += to / dist * step
		m["pos"] = pos
		return

	var key := "%.2f,%.2f" % [target.x, target.z]
	var path: Array = m["path"]
	if str(m["pathKey"]) != key or path.is_empty():
		var found: Array = nav.call("find_path", Vector3(pos.x, 0.0, pos.z), Vector3(target.x, 0.0, target.z))
		m["path"] = found
		m["pathIndex"] = 0
		m["pathKey"] = key
		path = found
	if path.is_empty():
		return

	var idx := int(m["pathIndex"])
	var remaining := step
	while remaining > 0.0 and idx < path.size():
		var wp: Vector3 = path[idx]
		var to := Vector3(wp.x - pos.x, 0.0, wp.z - pos.z)
		var dist := to.length()
		if dist <= remaining:
			pos = Vector3(wp.x, pos.y, wp.z)
			remaining -= dist
			idx += 1
		elif dist > 0.0001:
			pos += to / dist * remaining
			remaining = 0.0
		else:
			idx += 1
	m["pos"] = pos
	m["pathIndex"] = idx
	if idx >= path.size():
		m["path"] = []


func _nearest_alive_fire(fire: Object, pos: Vector3) -> String:
	var best := ""
	var best_dist := INF
	var fire_ids: Array = fire.call("fire_ids")
	for id: String in fire_ids:
		if not bool(fire.call("is_alive", id)):
			continue
		var center: Vector3 = fire.call("pos_of", id)
		var d := _flat_distance(center, pos)
		if d < best_dist:
			best_dist = d
			best = id
	return best


func _on_phase_changed(payload: Dictionary) -> void:
	if str(payload.get("phase", "")) == Clock.PHASE_DAY:
		clear("dawn")
