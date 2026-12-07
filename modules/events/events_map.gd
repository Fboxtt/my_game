class_name MapEventsModule
extends Module
## 地图事件：按权重与条件调度随机事件，预警 → 激活 → 选择 → 后果链 → 日志。
##
## 设计依据 docs/MAP_EVENTS.md WP-09（E-01~E-14）：
##   - 所有事件都有预警时间（生存游戏的公平性底线）
##   - 事件定义来自 data/config/events.json，加事件只改 JSON
##   - 选择影响声望/诡石/理智，形成后果链；落难者可能是伪人鬼伪装
##   - 事件日志可回看，最多 logLimit 条
##
## 对外服务：Services.EVENTS
##   pending() / active() / resolve(eventId, choiceId) / log()
##   warn_left(eventId) / force_trigger(id) / set_enabled(bool)
##
## 发出事件：mapEvent.warned / mapEvent.started / mapEvent.resolved
## 订阅事件：day.started、night.started、sanity.threshold

const ST_WARN := "warn"
const ST_ACTIVE := "active"

var _cfg: Dictionary = {}
var _defs: Dictionary = {}
var _pending: Array[Dictionary] = []
var _active: Array[Dictionary] = []
var _log: Array[Dictionary] = []
var _timer: float = 0.0
var _enabled: bool = true
var _period: String = "day"
var _day: int = 1


func _init() -> void:
	module_name = Services.EVENTS


func setup(game_obj: Object) -> void:
	super.setup(game_obj)
	game.register_service(Services.EVENTS, self)
	_cfg = game.data().call("cfg", "events")
	_defs.clear()
	for entry: Variant in _cfg.get("events", []):
		var d: Dictionary = entry
		var id := str(d.get("id", ""))
		if not id.is_empty():
			_defs[id] = d
	_pending.clear()
	_active.clear()
	_log.clear()
	_timer = 0.0
	var bus: Node = game.bus()
	bus.call("on", Events.DAY_STARTED, _on_day_started)
	bus.call("on", Events.NIGHT_STARTED, _on_night_started)


func tick(dt: float) -> void:
	# 预警倒计时 → 激活
	for i: int in range(_pending.size() - 1, -1, -1):
		var p: Dictionary = _pending[i]
		p["left"] = float(p.get("left", 0.0)) - dt
		if float(p["left"]) <= 0.0:
			_pending.remove_at(i)
			if _active.size() < int(_cfg.get("maxActive", 3)):
				var a := p.duplicate()
				a["state"] = ST_ACTIVE
				_active.append(a)
				game.bus().call("emit", Events.MAP_EVENT_STARTED, {
					"id": str(a.get("id", "")), "name": str(a.get("name", "")),
				})
	# 随机触发新事件
	if not _enabled:
		return
	_timer = maxf(_timer - dt, 0.0)
	if _timer > 0.0 or _active.size() >= int(_cfg.get("maxActive", 3)):
		return
	_timer = maxf(float(_cfg.get("interval", 20.0)), 1.0)
	var def := _roll()
	if not def.is_empty():
		_begin_warn(def)


# ---------- 对外能力 ----------

func pending() -> Array[Dictionary]:
	return _pending.duplicate()


func active() -> Array[Dictionary]:
	return _active.duplicate()


func log() -> Array[Dictionary]:
	return _log.duplicate()


func defs() -> Dictionary:
	return _defs.duplicate()


func set_enabled(on: bool) -> void:
	_enabled = on


## 预警剩余时间；不存在返回 0。
func warn_left(event_id: String) -> float:
	for p: Dictionary in _pending:
		if str(p.get("id", "")) == event_id:
			return maxf(float(p.get("left", 0.0)), 0.0)
	return 0.0


## 强制触发（剧情事件/测试用）：跳过随机权重，直接进入预警。
func force_trigger(id: String) -> bool:
	if not _defs.has(id):
		return false
	_begin_warn(_defs[id] as Dictionary)
	return true


## 玩家选择：按事件定义施加后果，写日志，移除激活事件。
func resolve(event_id: String, choice_id: String) -> bool:
	var event: Dictionary = {}
	for i: int in range(_active.size() - 1, -1, -1):
		if str((_active[i] as Dictionary).get("id", "")) == event_id:
			event = _active[i]
			_active.remove_at(i)
			break
	if event.is_empty():
		return false
	var choice := _find_choice(event, choice_id)
	if choice.is_empty():
		return false
	_apply_choice(event, choice)
	_append_log(event, choice)
	game.bus().call("emit", Events.MAP_EVENT_RESOLVED, {
		"id": event_id, "choice": choice_id, "name": str(event.get("name", "")),
	})
	return true


# ---------- 内部 ----------

func _roll() -> Dictionary:
	var candidates: Array[Dictionary] = []
	var total := 0.0
	for id: String in _defs.keys():
		var d: Dictionary = _defs[id]
		if int(d.get("minDay", 1)) > _day:
			continue
		var period := str(d.get("period", "any"))
		if period != "any" and period != _period:
			continue
		var w := maxf(float(d.get("weight", 1.0)), 0.0)
		if w <= 0.0:
			continue
		candidates.append(d)
		total += w
	if candidates.is_empty() or total <= 0.0:
		return {}
	# 用 Game 的确定性 RNG，同种子可复现
	var roll := 0.0
	var rng: Object = game.get("rng")
	if rng != null and rng.has_method("next"):
		roll = float(rng.call("next")) * total
	else:
		roll = fmod(float(Time.get_ticks_msec()), total)
	for d: Dictionary in candidates:
		roll -= maxf(float(d.get("weight", 1.0)), 0.0)
		if roll <= 0.0:
			return d
	return candidates[candidates.size() - 1]


func _begin_warn(def: Dictionary) -> void:
	var lead := maxf(float(_cfg.get("warnLead", 5.0)), 0.0)
	var entry := def.duplicate()
	entry["left"] = lead
	entry["state"] = ST_WARN
	_pending.append(entry)
	game.bus().call("emit", Events.MAP_EVENT_WARNED, {
		"id": str(def.get("id", "")), "text": str(def.get("warn", "")),
		"seconds": lead,
	})


func _find_choice(event: Dictionary, choice_id: String) -> Dictionary:
	for c: Variant in event.get("choices", []):
		var choice: Dictionary = c
		if str(choice.get("id", "")) == choice_id:
			return choice
	return {}


func _apply_choice(event: Dictionary, choice: Dictionary) -> void:
	var eco: Object = game.call("service", Services.ECONOMY)
	var delta := float(choice.get("guishi", 0.0))
	if delta != 0.0 and eco != null:
		if delta > 0.0:
			eco.call("add", delta)
		else:
			eco.call("spend", -delta)
	var faction: Object = game.call("service", Services.FACTION)
	var rep := int(choice.get("reputation", 0))
	if rep != 0 and faction != null and faction.has_method("add_reputation"):
		faction.call("add_reputation", rep)
	var mind: Object = game.call("service", Services.MIND)
	var san := float(choice.get("sanity", 0.0))
	if san != 0.0 and mind != null and mind.has_method("set_san"):
		mind.call("set_san", "player", float(mind.call("san")) + san, "map_event")
	# 血雾 → 视野遮罩
	if bool(event.get("bloodMist", false)):
		var vis: Object = game.call("service", Services.VISION)
		if vis != null and vis.has_method("add_mask"):
			var cfg: Dictionary = _cfg.get("bloodMist", {})
			vis.call("add_mask", "event_bloodmist", Vector3.ZERO,
				float(cfg.get("radius", 6.0)), float(cfg.get("duration", 30.0)))
	# 尸堆吸引诡物：下一波 +N（通过 waves 服务，有则调）
	var attract := int(event.get("attractMonsters", 0))
	if attract > 0:
		var waves: Object = game.call("service", Services.WAVES)
		if waves != null and waves.has_method("add_bonus_count"):
			waves.call("add_bonus_count", attract)


func _append_log(event: Dictionary, choice: Dictionary) -> void:
	_log.append({
		"id": str(event.get("id", "")), "name": str(event.get("name", "")),
		"choice": str(choice.get("label", choice.get("id", ""))),
		"day": _day,
	})
	var limit := maxi(int(_cfg.get("logLimit", 40)), 1)
	while _log.size() > limit:
		_log.remove_at(0)


func _on_day_started(payload: Dictionary) -> void:
	_day = int(payload.get("day", _day))
	_period = "day"


func _on_night_started(_payload: Dictionary) -> void:
	_period = "night"
