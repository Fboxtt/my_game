extends "res://tests/testkit.gd"
## 昼夜模块自测。

func _run() -> void:
	_test_phase_switch()
	_test_day_rollover()
	_test_night_event()
	_test_helpers()


func _test_phase_switch() -> void:
	print("=== 昼夜：阶段切换 ===")
	var game := make_game([DayNightModule.new()])
	var clock: Clock = game.get("clock")
	var phases: Array = []
	var record := func(payload: Dictionary) -> void:
		phases.append(str(payload.get("phase", "")))
	bus().call("on", Events.PHASE_CHANGED, record)

	check(game.call("phase") == Clock.PHASE_DAY, "初始白天")
	# dayLength 180：0.5 = 90 秒进黄昏
	game.call("step", 95.0)
	check(phases.has(Clock.PHASE_DUSK), "进入黄昏")
	check(game.call("phase") == Clock.PHASE_DUSK, "当前是黄昏")
	game.call("step", 20.0)
	check(game.call("phase") == Clock.PHASE_NIGHT, "进入夜晚")

	print("=== 昼夜：阶段事件载荷 ===")
	var payloads: Array = []
	var payload_record := func(payload: Dictionary) -> void:
		payloads.append(payload)
	bus().call("on", Events.PHASE_CHANGED, payload_record)
	# 推进 100 秒：仍在同一天内，必然发生一次阶段切换
	game.call("step", 100.0)
	check(payloads.size() >= 1, "再次切换阶段时发出事件")
	if payloads.size() > 0:
		var p: Dictionary = payloads[0]
		check(p.has("phase") and p.has("day"), "phase.changed 带 phase 与 day")


func _test_day_rollover() -> void:
	print("=== 昼夜：跨天 ===")
	var game := make_game([DayNightModule.new()])
	var clock: Clock = game.get("clock")
	var days: Array = []
	var day_record := func(payload: Dictionary) -> void:
		days.append(int(payload.get("day", 0)))
	bus().call("on", Events.DAY_STARTED, day_record)
	# dayLength 180：推进 190 秒跨到第 2 天
	game.call("step", 190.0)
	check(clock.day == 2, "进入第 2 天")
	check(days.size() == 1 and int(days[0]) == 2, "发出 day.started")


func _test_night_event() -> void:
	print("=== 昼夜：夜晚事件 ===")
	var game := make_game([DayNightModule.new()])
	var nights: Array = []
	var night_record := func(payload: Dictionary) -> void:
		nights.append(int(payload.get("day", 0)))
	bus().call("on", Events.NIGHT_STARTED, night_record)
	# dayLength 180，nightStart 0.6 → 108 秒入夜
	game.call("step", 130.0)
	check(nights.size() >= 1, "进入夜晚时发出 night.started")
	if nights.size() > 0:
		check(int(nights[0]) >= 1, "night.started 带天数")


func _test_helpers() -> void:
	print("=== 昼夜：查询方法 ===")
	var game := make_game([DayNightModule.new()])
	var mod: Object = game.get("modules")[0]
	check(str(mod.call("current_phase")) == Clock.PHASE_DAY, "current_phase 初始为白天")
	check(not bool(mod.call("is_night")), "is_night 初始为假")
	game.call("step", 115.0)
	check(bool(mod.call("is_night")), "推进到夜里后 is_night 为真")
	check(str(mod.call("current_phase")) == Clock.PHASE_NIGHT, "current_phase 与 is_night 一致")
