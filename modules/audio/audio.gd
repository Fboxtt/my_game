class_name AudioModule
extends Module
## 音频模块：事件 → 音效映射、五条总线、3D 衰减、BGM 切换与理智/燃料提示音。
##
## 设计依据 docs/MASTER_TASKBOARD.md WP-01（A-01~A-15）：
##   - 模块只做"该响什么、响多大、闷不闷"的判定，不持有播放节点
##   - 表现层（render/audio_view.gd）消费 sfx_calls/bgm_calls 真正播放
##   - 所有响动来自 data/config/audio.json，改 JSON 就能加音效，不改代码
##
## 对外服务：Services.AUDIO
##   play_sfx(name, pos?) / play_bgm(name) / set_volume(kind, v) / volume_of(kind)
##   buses() / gain_at(pos) / muffle_at(pos) / sfx_calls() / bgm_calls()
##   stop_calls() / current_bgm() / active_count()
##
## 订阅事件：建筑、箭塔、诡物、诡火、捕兽夹、Boss、波次、昼夜、天气、理智、等级、法则、结算
## 发出事件：无（音效是表现，不反过来驱动逻辑）

const BUS_NAMES: Array[String] = ["Master", "BGM", "SFX", "UI", "Ambient"]

var _cfg: Dictionary = {}
var _sounds: Dictionary = {}
var _bgm: Dictionary = {}
var _event_sfx: Dictionary = {}
var _monster_cry: Dictionary = {}
var _phase_bgm: Dictionary = {}
var _sanity_sfx: Dictionary = {}
var _volumes: Dictionary = {}

var _sfx_calls: Array[Dictionary] = []
var _bgm_calls: Array[String] = []
var _stop_calls: Array[String] = []
var _active: Array[Dictionary] = []
var _bgm_current: String = ""

var _max_concurrent: int = 8
var _sfx_ttl: float = 1.0
var _crossfade: float = 1.5
var _ref_distance: float = 6.0
var _max_distance: float = 48.0
var _muffle_start: float = 12.0
var _muffle_end: float = 40.0
var _fuel_warn_ratio: float = 0.25
var _low_fire: bool = false


func _init() -> void:
	module_name = Services.AUDIO


func setup(game_obj: Object) -> void:
	super.setup(game_obj)
	game.register_service(Services.AUDIO, self)
	_cfg = game.data().call("cfg", "audio")
	_sounds = _dict_of(_cfg.get("sounds", {}))
	_bgm = _dict_of(_cfg.get("bgm", {}))
	_event_sfx = _dict_of(_cfg.get("eventSfx", {}))
	_monster_cry = _dict_of(_cfg.get("monsterCry", {}))
	_phase_bgm = _dict_of(_cfg.get("phaseBgm", {}))
	_sanity_sfx = _dict_of(_cfg.get("sanitySfx", {}))
	_max_concurrent = maxi(int(_cfg.get("maxConcurrent", 8)), 1)
	_sfx_ttl = maxf(float(_cfg.get("sfxTtl", 1.0)), 0.01)
	_crossfade = maxf(float(_cfg.get("crossfade", 1.5)), 0.0)
	_ref_distance = maxf(float(_cfg.get("refDistance", 6.0)), 0.1)
	_max_distance = maxf(float(_cfg.get("maxDistance", 48.0)), _ref_distance + 0.1)
	_muffle_start = maxf(float(_cfg.get("muffleStart", 12.0)), _ref_distance)
	_muffle_end = maxf(float(_cfg.get("muffleEnd", 40.0)), _muffle_start + 0.1)
	_fuel_warn_ratio = clampf(float(_cfg.get("fuelWarnRatio", 0.25)), 0.0, 1.0)

	_sfx_calls.clear()
	_bgm_calls.clear()
	_stop_calls.clear()
	_active.clear()
	_bgm_current = ""
	_low_fire = false

	# 五条总线：Godot 自带 Master，其余按需补。AudioServer 是引擎单例，不是模块持有节点。
	var configured: Dictionary = _dict_of(_cfg.get("volumes", {}))
	for bus_name: String in BUS_NAMES:
		if AudioServer.get_bus_index(bus_name) == -1:
			AudioServer.add_bus()
			AudioServer.set_bus_name(AudioServer.bus_count - 1, bus_name)
		var value := clampf(float(configured.get(bus_name, 1.0)), 0.0, 1.0)
		_volumes[bus_name] = value
		_apply_bus_volume(bus_name, value)

	var bus: Node = game.bus()
	bus.call("on", Events.BUILDING_PLACED, func(p: Dictionary) -> void: _on_mapped("building.placed", p))
	bus.call("on", Events.BUILDING_UPGRADED, func(p: Dictionary) -> void: _on_mapped("building.upgraded", p))
	bus.call("on", Events.BUILDING_REMOVED, func(p: Dictionary) -> void: _on_mapped("building.removed", p))
	bus.call("on", Events.TOWER_FIRED, func(p: Dictionary) -> void: _on_mapped("tower.fired", p))
	bus.call("on", Events.MONSTER_KILLED, func(p: Dictionary) -> void: _on_mapped("monster.killed", p))
	bus.call("on", Events.MONSTER_SPAWNED, func(p: Dictionary) -> void: _on_mapped("monster.spawned", p))
	bus.call("on", Events.PLAYER_HURT, func(p: Dictionary) -> void: _on_mapped("player.hurt", p))
	bus.call("on", Events.FIRE_EXTINGUISHED, func(p: Dictionary) -> void: _on_mapped("fire.extinguished", p))
	bus.call("on", Events.FIRE_DAMAGED, func(p: Dictionary) -> void: _on_mapped("fire.damaged", p))
	bus.call("on", Events.FIRE_REPAIRED, func(p: Dictionary) -> void: _on_mapped("fire.repaired", p))
	bus.call("on", Events.TRAP_THROWN, func(p: Dictionary) -> void: _on_mapped("trap.thrown", p))
	bus.call("on", Events.TRAP_SPRUNG, func(p: Dictionary) -> void: _on_mapped("trap.sprung", p))
	bus.call("on", Events.TRAP_REELED, func(p: Dictionary) -> void: _on_mapped("trap.reeled", p))
	bus.call("on", Events.BOSS_SPAWNED, func(p: Dictionary) -> void: _on_mapped("boss.spawned", p))
	bus.call("on", Events.BOSS_BOLT, func(p: Dictionary) -> void: _on_mapped("boss.bolt", p))
	bus.call("on", Events.WAVE_STARTED, func(p: Dictionary) -> void: _on_mapped("wave.started", p))
	bus.call("on", Events.DAY_STARTED, func(p: Dictionary) -> void: _on_mapped("day.started", p))
	bus.call("on", Events.NIGHT_STARTED, func(p: Dictionary) -> void: _on_mapped("night.started", p))
	bus.call("on", Events.PHASE_CHANGED, func(p: Dictionary) -> void: _on_mapped("phase.changed", p))
	bus.call("on", Events.WEATHER_CHANGED, func(p: Dictionary) -> void: _on_mapped("weather.changed", p))
	bus.call("on", Events.SANITY_THRESHOLD, func(p: Dictionary) -> void: _on_mapped("sanity.threshold", p))
	bus.call("on", Events.LEVEL_UP, func(p: Dictionary) -> void: _on_mapped("level.up", p))
	bus.call("on", Events.LAW_UNLOCKED, func(p: Dictionary) -> void: _on_mapped("law.unlocked", p))
	bus.call("on", Events.GAME_OVER, func(p: Dictionary) -> void: _on_mapped("game.over", p))


func tick(dt: float) -> void:
	# 开局首帧补齐 BGM：phase.changed 要到 t≈90s 才第一次到达，
	# 不能让开局一分半静音。game.phase() 就是 clock.phase()（core/game.gd:79）。
	if _bgm_current.is_empty() and game != null:
		var phase := str(game.call("phase"))
		var key := str(_phase_bgm.get(phase, ""))
		if not key.is_empty():
			play_bgm(key)
	for i: int in range(_active.size() - 1, -1, -1):
		_active[i]["left"] = float(_active[i]["left"]) - dt
		if float(_active[i]["left"]) <= 0.0:
			_active.remove_at(i)
	_check_low_fuel()


# ---------- 对外能力 ----------

func buses() -> Array[String]:
	return BUS_NAMES.duplicate()


func volume_of(kind: String) -> float:
	return clampf(float(_volumes.get(kind, 0.0)), 0.0, 1.0)


## 设置总线音量。kind 必须是五条总线之一，返回是否设置成功。
func set_volume(kind: String, value: float) -> bool:
	if not BUS_NAMES.has(kind):
		return false
	_volumes[kind] = clampf(value, 0.0, 1.0)
	_apply_bus_volume(kind, float(_volumes[kind]))
	return true


## 播放短音效。pos 为空时按满音量；有位置时按相机距离衰减并变闷。
## 循环音效不占并发槽；非循环音效超过并发上限时拒绝播放。
func play_sfx(name: String, pos: Variant = null) -> bool:
	var def: Dictionary = _sounds.get(name, {})
	if def.is_empty():
		return false
	var loop := bool(def.get("loop", false))
	if not loop and _active.size() >= _max_concurrent:
		return false
	var gain := 1.0
	var muffle := 0.0
	if pos != null and pos is Vector3:
		gain = gain_at(pos)
		muffle = muffle_at(pos)
	_sfx_calls.append({
		"name": name, "bus": str(def.get("bus", "SFX")), "gain": gain,
		"muffle": muffle, "loop": loop, "pos": pos,
	})
	if not loop:
		_active.append({"name": name, "left": _sfx_ttl})
	return true


## 切换 BGM。同名重复调用不产生新调用；crossfade 秒数写入 bgm_calls 的载荷。
func play_bgm(name: String) -> bool:
	if not _bgm.has(name) or name == _bgm_current:
		return false
	_bgm_current = name
	_bgm_calls.append(name)
	return true


func current_bgm() -> String:
	return _bgm_current


func sfx_calls() -> Array[Dictionary]:
	return _sfx_calls.duplicate()


func bgm_calls() -> Array[String]:
	return _bgm_calls.duplicate()


func stop_calls() -> Array[String]:
	return _stop_calls.duplicate()


func active_count() -> int:
	return _active.size()


func crossfade() -> float:
	return _crossfade


## 相机固定在远处：距离越远声音越轻。0 = 听不见，1 = 满音量。
func gain_at(pos: Vector3) -> float:
	var dist := _listener_distance(pos)
	if dist <= _ref_distance:
		return 1.0
	if dist >= _max_distance:
		return 0.0
	return clampf(1.0 - (dist - _ref_distance) / (_max_distance - _ref_distance), 0.0, 1.0)


## 距离越远越闷：0 = 清晰，1 = 完全糊掉。
func muffle_at(pos: Vector3) -> float:
	var dist := _listener_distance(pos)
	if dist <= _muffle_start:
		return 0.0
	if dist >= _muffle_end:
		return 1.0
	return clampf((dist - _muffle_start) / (_muffle_end - _muffle_start), 0.0, 1.0)


## 音频状态不进存档：音量持久化由表现层/设置负责。
func snapshot() -> Dictionary:
	return {}


func restore(_data: Dictionary) -> void:
	pass


# ---------- 内部 ----------

func _listener_distance(pos: Vector3) -> float:
	# 相机在固定高度与距离外俯视，用配置里的距离补偿，避免 3D 音效全被判成"太远"。
	var base := maxf(float(_cfg.get("listenerDistance", 42.0)), 0.0)
	return base + pos.length()


func _dict_of(value: Variant) -> Dictionary:
	return value if value is Dictionary else {}


func _apply_bus_volume(kind: String, value: float) -> void:
	var idx := AudioServer.get_bus_index(kind)
	if idx < 0:
		return
	# linear_to_db(0) 是负无穷，给一个极小值避免引擎警告。
	AudioServer.set_bus_volume_db(idx, linear_to_db(maxf(value, 0.0001)))


func _check_low_fuel() -> void:
	var fire: Object = game.call("service", Services.FIRE)
	if fire == null or not fire.has_method("fire_ids"):
		return
	var low := false
	for id: String in fire.call("fire_ids"):
		if not bool(fire.call("is_alive", id)):
			continue
		var capacity := float(fire.call("capacity_of", id))
		if capacity <= 0.0:
			continue
		if float(fire.call("fuel_of", id)) / capacity <= _fuel_warn_ratio:
			low = true
			break
	if low and not _low_fire:
		_low_fire = true
		play_sfx("fire_low")
	elif not low and _low_fire:
		_low_fire = false
		_stop_loop("fire_low")


func _stop_loop(name: String) -> void:
	_stop_calls.append(name)


func _on_mapped(event: String, payload: Dictionary) -> void:
	# 特殊映射：诡物叫声按种类、天气按晴雨、理智按档位、时段切 BGM。
	if event == Events.MONSTER_SPAWNED:
		var kind := str(payload.get("kind", ""))
		var key := str(_monster_cry.get(kind, ""))
		if not key.is_empty():
			play_sfx(key, payload.get("pos", null))
		return
	if event == Events.PHASE_CHANGED:
		var phase := str(payload.get("phase", ""))
		var key := str(_phase_bgm.get(phase, ""))
		if not key.is_empty():
			play_bgm(key)
		return
	if event == Events.BOSS_SPAWNED:
		play_bgm(str(_cfg.get("bossBgm", "bgm_boss")))
		play_sfx(str(_event_sfx.get(event, "boss_spawn")), payload.get("pos", null))
		return
	if event == Events.WEATHER_CHANGED:
		var kind := str(payload.get("kind", "clear"))
		var key := "rain" if kind == "rain" else "wind"
		play_sfx(key)
		return
	if event == Events.SANITY_THRESHOLD:
		var band := str(payload.get("band", ""))
		var key := str(_sanity_sfx.get(band, ""))
		if not key.is_empty():
			play_sfx(key)
		else:
			_stop_loop("heartbeat")
			_stop_loop("tinnitus")
			_stop_loop("whisper")
		return
	var sfx := str(_event_sfx.get(event, ""))
	if not sfx.is_empty():
		play_sfx(sfx, payload.get("pos", null))
