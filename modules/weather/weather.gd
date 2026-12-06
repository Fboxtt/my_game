class_name WeatherModule
extends Module
## 天气模块：每天抽晴/雨并定风向，给战斗与表现层提供倍率。
##
## 订阅 day.started：新的一天抽天气与风向，发 weather.changed。
## 其他模块按服务查询倍率，不需要订阅事件：
##   - monsters：雨天诡物更躁（speedMul），飞行诡物被风吹偏
##   - fire：雨天燃料烧得更快（burnMul）
##   - 表现层：雨天可见度下降（visibilityMul）
##
## 对外能力：kind / wind / speed_mul / burn_mul / visibility_mul
## 数值来自 data/config/weather.json。用 game.rng，同种子可复现。
##
## P1 敌对熄灭：雨天点火燃料低于阈值时，每秒有小概率把火浇灭。

var kind: String = "clear"
var _wind: Vector2 = Vector2.ZERO

var _cfg: Dictionary = {}


func _init() -> void:
	module_name = Services.WEATHER


func setup(game: Object) -> void:
	super.setup(game)
	game.register_service(Services.WEATHER, self)
	_cfg = game.data().call("cfg", "weather")
	_wind = Vector2.RIGHT * maxf(float(_cfg.get("windStrength", 1.0)), 0.0)
	game.bus().call("on", Events.DAY_STARTED, _on_day_started)


func tick(dt: float) -> void:
	if kind != "rain":
		return
	var chance := clampf(float(_cfg.get("rainDrownChance", 0.0)), 0.0, 1.0)
	if chance <= 0.0:
		return
	var threshold := clampf(float(_cfg.get("rainDrownThreshold", 0.15)), 0.0, 1.0)
	var fire: Object = game.call("service", Services.FIRE)
	if fire == null:
		return
	# 每帧对每团低燃料火掷一次骰：概率按 dt 缩放，同种子可复现
	for id: String in fire.call("fire_ids"):
		if not bool(fire.call("is_alive", id)):
			continue
		var capacity := float(fire.call("capacity_of", id))
		if capacity <= 0.0:
			continue
		var ratio := float(fire.call("fuel_of", id)) / capacity
		if ratio > threshold:
			continue
		if game.rng.next() < chance * dt:
			fire.call("extinguish", id, "drowned")


func kind_of() -> String:
	return kind


func wind() -> Vector2:
	return _wind


func speed_mul() -> float:
	return float(_stats().get("speedMul", 1.0))


func burn_mul() -> float:
	return float(_stats().get("burnMul", 1.0))


func visibility_mul() -> float:
	return float(_stats().get("visibilityMul", 1.0))


# ---------- 内部 ----------

func _stats() -> Dictionary:
	var row: Variant = _cfg.get(kind, {})
	return row if row is Dictionary else {}


func _on_day_started(payload: Dictionary) -> void:
	var roll: float = game.rng.next()
	var rain: bool = roll < clampf(float(_cfg.get("rainChance", 0.35)), 0.0, 1.0)
	kind = "rain" if rain else "clear"
	var angle: float = game.rng.range_f(0.0, TAU)
	var strength := maxf(float(_cfg.get("windStrength", 1.0)), 0.0)
	_wind = Vector2(cos(angle), sin(angle)) * strength
	# payload 只用于确认事件链路；天气本身不依赖 day 数值
	var day := int(payload.get("day", 1))
	game.bus().call("emit", Events.WEATHER_CHANGED, {
		"kind": kind, "windX": _wind.x, "windZ": _wind.y, "day": day,
	})
