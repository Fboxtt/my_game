extends "res://tests/testkit.gd"
## 天气模块自测：晴/雨倍率、风向、事件与确定性。

func _run() -> void:
	_test_rain()
	_test_clear()
	_test_deterministic()
	_test_rain_drown()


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


func _test_rain_drown() -> void:
	print("=== 天气：暴雨浇灭低燃料诡火（P1） ===")
	var cfg: Dictionary = {
		"rainChance": 2.0,
		"windStrength": 1.2,
		"rainDrownThreshold": 0.2,
		"rainDrownChance": 1.0,  # 必然浇灭，验证链路
		"clear": {"speedMul": 1.0},
		"rain": {"speedMul": 1.25},
	}
	var fire := FakeFire.new()
	fire.add_fire("f1", Vector3.ZERO, 5.0)
	(fire.fires["f1"] as Dictionary)["fuel"] = 0.5  # 10% 燃料，低于阈值
	var game := make_game([WeatherModule.new()], {"fire": fire}, 7, {"weather": cfg})
	var weather: Object = game.call("service", Services.WEATHER)
	bus().call("emit", Events.DAY_STARTED, {"day": 2})
	check(str(weather.call("kind_of")) == "rain", "切到雨天")
	game.call("step", 1.0)  # chance=1.0 × dt=1.0 → 必然浇灭
	var drowned := false
	for rec: Array in fire.extinguished:
		if str(rec[0]) == "f1" and str(rec[1]) == "drowned":
			drowned = true
	check(drowned, "雨天低燃料火被浇灭，原因 drowned")

	print("=== 天气：高燃料火不会被浇灭 ===")
	var fire2 := FakeFire.new()
	fire2.add_fire("f2", Vector3.ZERO, 5.0)
	(fire2.fires["f2"] as Dictionary)["fuel"] = 5.0  # 满燃料
	var game2 := make_game([WeatherModule.new()], {"fire": fire2}, 7, {"weather": cfg})
	bus().call("emit", Events.DAY_STARTED, {"day": 2})
	game2.call("step", 0.1)
	check(bool(fire2.call("is_alive", "f2")), "满燃料火不会被暴雨浇灭")

	print("=== 天气：晴天不浇水 ===")
	var fire3 := FakeFire.new()
	fire3.add_fire("f3", Vector3.ZERO, 5.0)
	(fire3.fires["f3"] as Dictionary)["fuel"] = 0.1
	var game3 := make_game([WeatherModule.new()], {"fire": fire3}, 7, {"weather": cfg})
	bus().call("emit", Events.DAY_STARTED, {"day": 2})
	# 强制晴天后推进（rainChance=2 必然雨，这里直接改 kind）
	weather.set("kind", "clear")
	game3.call("step", 0.1)
	check(bool(fire3.call("is_alive", "f3")), "晴天不浇水")
