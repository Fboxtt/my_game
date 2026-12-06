extends "res://tests/testkit.gd"
## 诡潮模块自测。
##
## 需要诡火 / 诡物能力时用 FakeFire / FakeMonsters，不 import 别的模块。

func _run() -> void:
	_test_night_start()
	_test_spawn_interval()
	_test_count_growth()
	_test_early_end()
	_test_phase_end()
	_test_no_fire()
	_test_multi_wave()
	_test_landing()


func _waves_game() -> Object:
	var fire := FakeFire.new()
	fire.add_fire("f1", Vector3.ZERO, 5.0)
	var monsters := FakeMonsters.new()
	return make_game([WavesModule.new()], {"fire": fire, "monsters": monsters})


func _test_night_start() -> void:
	print("=== 诡潮：入夜开波 ===")
	var game := _waves_game()
	var waves: Object = game.call("service", Services.WAVES)
	check(waves != null, "waves 服务已注册")
	check(not bool(waves.call("is_active")), "初始没有波次")

	var started: Array = []
	var start_record := func(payload: Dictionary) -> void:
		started.append(payload)
	var ended: Array = []
	var end_record := func(payload: Dictionary) -> void:
		ended.append(payload)
	var landings: Array = []
	var landing_record := func(payload: Dictionary) -> void:
		landings.append(payload)
	bus().call("on", Events.WAVE_STARTED, start_record)
	bus().call("on", Events.WAVE_ENDED, end_record)
	bus().call("on", Events.WAVE_LANDING, landing_record)

	bus().call("emit", Events.NIGHT_STARTED, {"day": 1})
	check(bool(waves.call("is_active")), "入夜后开波")
	check(int(waves.call("current_wave")) == 1, "波次号 = 第 1 夜")
	check(int(waves.call("total_count")) == 3, "首夜 3 只（firstWaveCount）")
	check(int(waves.call("sub_wave")) == 1, "从第一小波开始")
	check(int(waves.call("sub_wave_count")) == 3, "每晚 3 小波")
	check(not bool(waves.call("resting")), "开波时没有休整")
	check(int(waves.call("pending_count")) == 3, "待出 3")
	check(started.size() == 1, "发出 wave.started")
	check(int(started[0]["count"]) == 3, "事件带数量")
	check(ended.is_empty(), "开波时还没有 wave.ended")
	check(landings.size() == 4, "入夜预告 4 个登陆点")
	if not landings.is_empty():
		var first: Dictionary = landings[0]
		check((first.get("pos") as Vector3).is_equal_approx(Vector3(-30, 0, 0)), "登陆点带坐标")
		check(int(first.get("wave", 0)) == 1, "登陆点带波次")


func _test_spawn_interval() -> void:
	print("=== 诡潮：按间隔放怪 ===")
	var game := _waves_game()
	var waves: Object = game.call("service", Services.WAVES)
	var m: FakeMonsters = game.call("service", Services.MONSTERS)
	bus().call("emit", Events.NIGHT_STARTED, {"day": 1})
	game.call("step", 0.1)
	check(int(waves.call("spawned_count")) == 1, "第一只立刻出")
	check(int(m.count()) == 1, "场上 1 只")
	check(int(waves.call("pending_count")) == 2, "待出 2")
	game.call("step", 4.0)
	check(bool(waves.call("resting")), "本小波放完进入波间休整")
	check(int(waves.call("spawned_count")) == 1, "休整期间不出怪")
	game.call("step", 16.0)
	check(int(waves.call("sub_wave")) == 2, "休整结束进入第二小波")
	check(int(waves.call("spawned_count")) == 2, "第二小波出第二只")
	check(m.spawned_kinds.size() == 2, "诡物服务被调用了 2 次")

	print("=== 诡潮：落点在光圈外 ===")
	var fire: FakeFire = game.call("service", Services.FIRE)
	var all_outside := true
	for id: String in m.ids():
		var p := m.pos_of(id)
		if fire.is_safe(p):
			all_outside = false
	check(all_outside, "生成的诡物都在光圈外")


func _test_count_growth() -> void:
	print("=== 诡潮：数量随天数递增并封顶 ===")
	var game := _waves_game()
	var waves: Object = game.call("service", Services.WAVES)
	bus().call("emit", Events.NIGHT_STARTED, {"day": 3})
	check(int(waves.call("total_count")) == 7, "第 3 夜 7 只（3 + 2×2）")
	bus().call("emit", Events.NIGHT_STARTED, {"day": 100})
	check(int(waves.call("total_count")) == 20, "封顶 maxCount 20")
	bus().call("emit", Events.NIGHT_STARTED, {"day": 2})
	check(int(waves.call("total_count")) == 5, "第 2 夜 5 只")


func _test_early_end() -> void:
	print("=== 诡潮：放完且死光提前收波 ===")
	var game := _waves_game()
	var waves: Object = game.call("service", Services.WAVES)
	var m: FakeMonsters = game.call("service", Services.MONSTERS)
	var ended: Array = []
	var end_record := func(payload: Dictionary) -> void:
		ended.append(payload)
	bus().call("on", Events.WAVE_ENDED, end_record)

	bus().call("emit", Events.NIGHT_STARTED, {"day": 1})
	for i: int in 60:
		game.call("step", 1.0)
	check(int(waves.call("pending_count")) == 0, "60 秒后已放完")
	m.clear("test")
	game.call("step", 0.1)
	check(not bool(waves.call("is_active")), "放完且场上无怪时收波")
	check(ended.size() >= 1, "发出 wave.ended")
	check(bool(ended[ended.size() - 1]["survived"]), "诡火还亮着算 survived")

	print("=== 诡潮：放完但还有怪在场上不收波 ===")
	bus().call("emit", Events.NIGHT_STARTED, {"day": 1})
	for i: int in 60:
		game.call("step", 1.0)
	check(bool(waves.call("is_active")), "场上还有诡物时波次继续")


func _test_phase_end() -> void:
	print("=== 诡潮：离开永夜收波 ===")
	var game := _waves_game()
	var waves: Object = game.call("service", Services.WAVES)
	bus().call("emit", Events.NIGHT_STARTED, {"day": 2})
	check(bool(waves.call("is_active")), "重新开波")
	bus().call("emit", Events.PHASE_CHANGED, {"phase": Clock.PHASE_DAY, "day": 2})
	check(not bool(waves.call("is_active")), "天亮收波")
	check(int(waves.call("pending_count")) == 0, "收波后待出清零")

	print("=== 诡潮：进入永夜不收波 ===")
	bus().call("emit", Events.NIGHT_STARTED, {"day": 3})
	bus().call("emit", Events.PHASE_CHANGED, {"phase": Clock.PHASE_NIGHT, "day": 3})
	check(bool(waves.call("is_active")), "phase.changed 为 night 时波次继续")


func _test_no_fire() -> void:
	print("=== 诡潮：没有亮着的诡火时放不出来 ===")
	var game := _waves_game()
	var waves: Object = game.call("service", Services.WAVES)
	var fire: FakeFire = game.call("service", Services.FIRE)
	var ended: Array = []
	var end_record := func(payload: Dictionary) -> void:
		ended.append(payload)
	bus().call("on", Events.WAVE_ENDED, end_record)

	fire.set_alive("f1", false)
	bus().call("emit", Events.NIGHT_STARTED, {"day": 1})
	game.call("step", 1.0)
	check(int(waves.call("spawned_count")) == 0, "诡火灭着时放不出怪")
	check(int(waves.call("pending_count")) == 3, "待出数量不变")
	check(bool(waves.call("is_active")), "波次仍在（等天亮）")
	bus().call("emit", Events.PHASE_CHANGED, {"phase": Clock.PHASE_DAY, "day": 2})
	check(not bool(waves.call("is_active")), "天亮收波")
	check(not bool(ended[ended.size() - 1]["survived"]), "诡火灭了算没撑过")


func _test_multi_wave() -> void:
	print("=== 诡潮：每夜三波、波间休整 ===")
	var game := _waves_game()
	var waves: Object = game.call("service", Services.WAVES)
	var m: FakeMonsters = game.call("service", Services.MONSTERS)
	var started: Array = []
	var ended: Array = []
	bus().call("on", Events.WAVE_STARTED, func(p: Dictionary) -> void: started.append(p))
	bus().call("on", Events.WAVE_ENDED, func(p: Dictionary) -> void: ended.append(p))
	bus().call("emit", Events.NIGHT_STARTED, {"day": 2})

	for i: int in 60:
		game.call("step", 1.0)
	check(int(waves.call("sub_wave")) == 3, "推进到第三小波")
	check(started.size() == 3, "三个小波各发一次 wave.started（%d）" % started.size())
	if started.size() >= 3:
		check(int((started[2] as Dictionary).get("subWave", 0)) == 3, "事件带小波号")
	m.clear("test")
	game.call("step", 0.1)
	check(not bool(waves.call("is_active")), "全部放完且死光后收波")
	check(ended.size() == 1, "一整夜只发一次 wave.ended")


func _test_landing() -> void:
	print("=== 诡潮：从地图边缘登陆 ===")
	var game := _waves_game()
	var m: FakeMonsters = game.call("service", Services.MONSTERS)
	bus().call("emit", Events.NIGHT_STARTED, {"day": 1})
	game.call("step", 0.1)
	var points: Array = [
		Vector3(-30, 0, 0), Vector3(30, 0, 0),
		Vector3(0, 0, -30), Vector3(0, 0, 30),
	]
	for id: String in m.ids():
		var p: Vector3 = m.pos_of(id)
		var nearest := INF
		for point: Vector3 in points:
			nearest = minf(nearest, Vector2(p.x - point.x, p.z - point.z).length())
		check(nearest <= 5.0, "诡物从登陆点附近出现（距 %.2f 米）" % nearest)

	print("=== 诡潮：关闭登陆后回退随机圈 ===")
	var cfg: Dictionary = {
		"landingEnabled": false, "firstWaveCount": 1,
		"wavesPerNight": 1, "spawnDistance": 12,
	}
	var fire := FakeFire.new()
	fire.add_fire("f1", Vector3.ZERO, 5.0)
	var g2 := make_game(
		[WavesModule.new()],
		{"fire": fire, "monsters": FakeMonsters.new()},
		7, {"waves": cfg}
	)
	var landings: Array = []
	bus().call("on", Events.WAVE_LANDING, func(p: Dictionary) -> void: landings.append(p))
	bus().call("emit", Events.NIGHT_STARTED, {"day": 1})
	check(landings.is_empty(), "关闭登陆后不发 wave.landing")
