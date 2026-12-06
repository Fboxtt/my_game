class_name BossModule
extends Module
## 诡王与天灾：按夜数生成诡王，远程能量弹打玩家，死亡分裂小怪。
##
## 诡王本体走 monsters.spawn()，本模块只持有诡王 id 与放弹计时，
## 不自己生成/持有诡物节点。数值来自 data/config/boss.json 与 data/monsters/*.json。
##
## 对外能力（服务名见 core/services.gd）：
##   alive_count / boss_ids / current_night / is_boss
## 订阅事件：night.started / monster.killed / phase.changed
## 发出事件：boss.spawned / boss.bolt / boss.split

## 主诡火 id（与 scenes/main.gd 一致）
const MAIN_FIRE_ID := "fire_main"

var _cfg: Dictionary = {}
## 当前存活的诡王 id -> 放弹计时
var _bosses: Dictionary = {}
var _night: int = 0
var _spawned_night: int = -1


func _init() -> void:
	module_name = Services.BOSS


func setup(game: Object) -> void:
	super.setup(game)
	game.register_service(Services.BOSS, self)
	_cfg = game.data().call("cfg", "boss")
	game.bus().call("on", Events.NIGHT_STARTED, _on_night_started)
	game.bus().call("on", Events.MONSTER_KILLED, _on_monster_killed)
	game.bus().call("on", Events.PHASE_CHANGED, _on_phase_changed)


func tick(dt: float) -> void:
	if _bosses.is_empty():
		return
	var monsters: Object = game.call("service", Services.MONSTERS)
	var player: Object = game.call("service", Services.PLAYER)
	if monsters == null or player == null or bool(player.call("is_dead")):
		return
	var ppos: Vector3 = player.call("position")
	var fire_rate := 1.0
	var weather: Object = game.call("service", Services.WEATHER)
	if weather != null and str(weather.call("kind_of")) == "rain":
		fire_rate = maxf(float(_cfg.get("rainFireRateMul", 1.25)), 0.01)
	var base_interval := maxf(float(_cfg.get("boltInterval", 6.0)), 0.1)
	var live_ids: Array = monsters.call("ids")

	for id: String in _bosses.keys():
		if not live_ids.has(id):
			_bosses.erase(id)
			continue
		var t := float(_bosses[id]) - dt * fire_rate
		if t > 0.0:
			_bosses[id] = t
			continue
		_bosses[id] = base_interval
		var pos: Vector3 = monsters.call("pos_of", id)
		var damage := float(_cfg.get("boltDamage", 4.0))
		# P1：部分能量弹改打主火，命中则熄火（reason=bolted）
		var fire: Object = game.call("service", Services.FIRE)
		var fire_chance := clampf(float(_cfg.get("boltFireChance", 0.0)), 0.0, 1.0)
		if fire != null and bool(fire.call("is_alive", MAIN_FIRE_ID)) \
				and game.rng.next() < fire_chance:
			var fpos: Vector3 = fire.call("pos_of", MAIN_FIRE_ID)
			var fdist := Vector2(fpos.x - pos.x, fpos.z - pos.z).length()
			if fdist <= float(_cfg.get("boltRange", 30.0)):
				fire.call("extinguish", MAIN_FIRE_ID, "bolted")
				game.bus().call("emit", Events.BOSS_BOLT, {
					"id": id, "targetId": MAIN_FIRE_ID, "pos": pos, "damage": damage,
				})
				continue
		var dist := Vector2(ppos.x - pos.x, ppos.z - pos.z).length()
		if dist > float(_cfg.get("boltRange", 30.0)):
			continue
		# 完整版：诡王魅惑弹——不扣血，但让角色反向跑一段时间
		var charm_chance := clampf(float(_cfg.get("charmChance", 0.0)), 0.0, 1.0)
		if charm_chance > 0.0 and game.rng.next() < charm_chance:
			var duration := maxf(float(_cfg.get("charmDuration", 4.0)), 0.0)
			if bool(player.call("charm", duration, "boss_charm")):
				game.bus().call("emit", Events.PLAYER_CHARMED, {
					"duration": duration, "source": "boss_charm",
				})
				game.bus().call("emit", Events.BOSS_BOLT, {
					"id": id, "targetId": "player_charm", "pos": pos, "damage": 0.0,
				})
				continue
		player.call("damage", damage, "boss_bolt")
		game.bus().call("emit", Events.BOSS_BOLT, {
			"id": id, "targetId": "player", "pos": pos, "damage": damage,
		})


# ---------- 对外服务 ----------

func alive_count() -> int:
	return _bosses.size()


func boss_ids() -> Array[String]:
	var result: Array[String] = []
	for id: String in _bosses.keys():
		result.append(id)
	return result


func current_night() -> int:
	return _night


func is_boss(id: String) -> bool:
	return _bosses.has(id)


# ---------- 内部 ----------

func _on_night_started(payload: Dictionary) -> void:
	var day := int(payload.get("day", 1))
	_night = day
	var first := int(_cfg.get("firstNight", 4))
	var interval := maxi(int(_cfg.get("intervalNights", 3)), 1)
	if day < first or _spawned_night == day or (day - first) % interval != 0:
		return
	var monsters: Object = game.call("service", Services.MONSTERS)
	var fire: Object = game.call("service", Services.FIRE)
	if monsters == null or fire == null:
		return
	var center: Vector3 = fire.call("pos_of", MAIN_FIRE_ID)
	var dist := float(_cfg.get("spawnDistance", 26.0))
	var angle: float = game.rng.range_f(0.0, TAU)
	var pos := Vector3(center.x + cos(angle) * dist, 0.0, center.z + sin(angle) * dist)
	var kind := str(_cfg.get("kind", "ghost_king"))
	var id := str(monsters.call("spawn", kind, pos))
	if id.is_empty():
		return
	_spawned_night = day
	_bosses[id] = float(_cfg.get("boltInterval", 6.0))
	game.bus().call("emit", Events.BOSS_SPAWNED, {
		"id": id, "kind": kind, "pos": pos, "night": day,
	})


func _on_monster_killed(payload: Dictionary) -> void:
	var id := str(payload.get("id", ""))
	if not _bosses.has(id):
		return
	_bosses.erase(id)
	var monsters: Object = game.call("service", Services.MONSTERS)
	if monsters == null:
		return
	var pos: Vector3 = payload.get("pos", Vector3.ZERO)
	var kind := str(_cfg.get("splitKind", "monkey_ghost"))
	var split_count := maxi(int(_cfg.get("splitCount", 2)), 0)
	var children: Array[String] = []
	for i: int in split_count:
		var angle := TAU * float(i) / float(maxi(split_count, 1))
		var offset := Vector3(cos(angle) * 1.5, 0.0, sin(angle) * 1.5)
		var child := str(monsters.call("spawn", kind, pos + offset))
		if not child.is_empty():
			children.append(child)
	game.bus().call("emit", Events.BOSS_SPLIT, {
		"id": id, "childIds": children, "pos": pos,
	})


func _on_phase_changed(payload: Dictionary) -> void:
	if str(payload.get("phase", "")) == "day":
		_bosses.clear()
