extends "res://tests/testkit.gd"
## 天气模块自测：晴/雨倍率、风向、事件与确定性。

func _run() -> void:
	_test_rain()
	_test_clear()
	_test_deterministic()


func _weather_game(rain_chance: float, seed_value: int = 7) -> Object:
	# --script 模式下 Data 还没 load_all，先把完整配置写进 override
	var cfg: Dictionary = {
		"rainChance": rain_chance,
		"windStrength": 1.2,
		"clear": {"speedMul": 1.0, "burnMul": 1.0, "visibilityMul": 1.0},
		"rain": {"speedMul": 1.25, "burnMul": 1.3, "visibilityMul": 0.65},
	}
	return make_game([WeatherModule.new()], {}, seed_value, {"weather": cfg})


func _test_rain() -> void:
	print("=== 天气：雨天 ===")
	var game := _weather_game(2.0)
	var weather: Object = game.call("service", Services.WEATHER)
	check(weather != null, "weather 服务已注册")
	check(str(weather.call("kind_of")) == "clear", "开局默认晴天")

	var events: Array = []
	bus().call("on", Events.WEATHER_CHANGED, func(p: Dictionary) -> void: events.append(p))
	bus().call("emit", Events.DAY_STARTED, {"day": 2})
	check(str(weather.call("kind_of")) == "rain", "按概率抽到雨天")
	check(is_equal_approx(float(weather.call("speed_mul")), 1.25), "雨天诡物速度 ×1.25")
	check(is_equal_approx(float(weather.call("burn_mul")), 1.3), "雨天火耗 ×1.3")
	check(is_equal_approx(float(weather.call("visibility_mul")), 0.65), "雨天可见度 ×0.65")
	check(events.size() == 1, "发出 weather.changed")
	if events.size() > 0:
		var p: Dictionary = events[0]
		check(p.has("kind") and p.has("windX") and p.has("windZ"), "事件载荷字段齐全")
		check(str(p["kind"]) == "rain", "事件带天气")
	var w: Vector2 = weather.call("wind")
	check(is_equal_approx(w.length(), 1.2), "风力长度 1.2（%.2f）" % w.length())


func _test_clear() -> void:
	print("=== 天气：晴天 ===")
	var game := _weather_game(0.0)
	var weather: Object = game.call("service", Services.WEATHER)
	bus().call("emit", Events.DAY_STARTED, {"day": 3})
	check(str(weather.call("kind_of")) == "clear", "概率为 0 时不下雨")
	check(is_equal_approx(float(weather.call("speed_mul")), 1.0), "晴天速度 ×1")
	check(is_equal_approx(float(weather.call("burn_mul")), 1.0), "晴天火耗 ×1")
	check(is_equal_approx(float(weather.call("visibility_mul")), 1.0), "晴天可见度 ×1")


func _test_deterministic() -> void:
	print("=== 天气：同种子可复现 ===")
	# make_game 会 reset 总线，所以两局要先后跑，不能先建好两个再发事件
	var a := _weather_game(0.35, 123)
	var wa: Object = a.call("service", Services.WEATHER)
	bus().call("emit", Events.DAY_STARTED, {"day": 2})
	var ka := str(wa.call("kind_of"))
	var va: Vector2 = wa.call("wind")
	var b := _weather_game(0.35, 123)
	var wb: Object = b.call("service", Services.WEATHER)
	bus().call("emit", Events.DAY_STARTED, {"day": 2})
	var kb := str(wb.call("kind_of"))
	var vb: Vector2 = wb.call("wind")
	check(ka == kb, "天气种类一致（%s）" % ka)
	check(va.is_equal_approx(vb), "风向一致（%s）" % str(va))
