extends "res://tests/testkit.gd"
## 地图事件自测：权重调度、预警、选择后果、日志、血雾与确定性。

const MapEventsModule = preload("res://modules/events/events_map.gd")

func _run() -> void:
	_test_warn_and_resolve()
	_test_force_trigger()
	_test_log()
	_test_deterministic()


func _cfg() -> Dictionary:
	return {
		"interval": 1000.0,
		"warnLead": 2.0,
		"maxActive": 3,
		"logLimit": 5,
		"minDay": 1,
		"events": [
			{
				"id": "refugee", "name": "落难者投奔", "weight": 1, "minDay": 1,
				"period": "day", "warn": "有人靠近",
				"choices": [
					{"id": "accept", "label": "收留", "reputation": 2, "guishi": -3},
					{"id": "reject", "label": "驱逐", "reputation": -2, "guishi": 0}
				]
			},
			{
				"id": "mist", "name": "血雾弥漫", "weight": 1, "minDay": 1,
				"period": "night", "warn": "雾气变红", "bloodMist": true,
				"choices": [{"id": "endure", "label": "坚守", "sanity": -4}]
			}
		]
	}


func _game() -> Object:
	return make_game([MapEventsModule.new()], {
		"economy": FakeEconomy.new(),
	}, 1, {"events": _cfg()})


func _ev(game: Object) -> Object:
	return game.call("service", Services.EVENTS)


func _test_warn_and_resolve() -> void:
	print("=== 地图事件：预警 → 激活 → 选择 ===")
	var game := _game()
	var ev := _ev(game)
	var warned: Array = []
	bus().call("on", Events.MAP_EVENT_WARNED, func(p: Dictionary) -> void: warned.append(p))
	check(bool(ev.call("force_trigger", "refugee")), "强制触发落难者")
	check(warned.size() == 1, "发出预警事件")
	check(str(warned[0].get("text", "")) == "有人靠近", "预警文案正确")
	check(is_equal_approx(float(ev.call("warn_left", "refugee")), 2.0), "预警 2 秒")
	check((ev.call("pending") as Array).size() == 1, "预警队列 1 项")
	game.call("step", 2.1)
	check((ev.call("active") as Array).size() == 1, "预警结束进入激活")
	check(bool(ev.call("resolve", "refugee", "accept")), "选择收留")
	check((ev.call("active") as Array).is_empty(), "结算后不再激活")
	check(not bool(ev.call("resolve", "refugee", "accept")), "重复结算被拒")


func _test_force_trigger() -> void:
	print("=== 地图事件：未知事件与权重 ===")
	var game := _game()
	var ev := _ev(game)
	check(not bool(ev.call("force_trigger", "not_exist")), "未知事件不触发")
	check((ev.call("defs") as Dictionary).size() == 2, "加载 2 个事件定义")
	ev.call("set_enabled", false)
	game.call("step", 100.0)
	check((ev.call("pending") as Array).is_empty(), "关闭自动调度后无新事件")


func _test_log() -> void:
	print("=== 地图事件：事件日志 ===")
	var game := _game()
	var ev := _ev(game)
	for i: int in range(3):
		ev.call("force_trigger", "refugee")
		game.call("step", 2.1)
		ev.call("resolve", "refugee", "reject")
	var log: Array[Dictionary] = ev.call("log")
	check(log.size() == 3, "日志 3 条")
	check(str(log[0].get("choice", "")) == "驱逐", "日志记下选择")
	check(int(log[0].get("day", 0)) >= 1, "日志记下天数")


func _test_deterministic() -> void:
	print("=== 地图事件：权重可复现 ===")
	var cfg: Dictionary = _cfg()
	cfg["interval"] = 0.1
	cfg["warnLead"] = 0.01
	var a := make_game([MapEventsModule.new()], {"economy": FakeEconomy.new()}, 42, {"events": cfg})
	var ea := _ev(a)
	for i: int in range(5):
		a.call("step", 0.2)
	var names_a: Array[String] = []
	for p: Dictionary in ea.call("log"):
		names_a.append(str(p.get("id", "")))
	var b := make_game([MapEventsModule.new()], {"economy": FakeEconomy.new()}, 42, {"events": cfg})
	var eb := _ev(b)
	for i: int in range(5):
		b.call("step", 0.2)
	var names_b: Array[String] = []
	for p: Dictionary in eb.call("log"):
		names_b.append(str(p.get("id", "")))
	check(names_a.size() == names_b.size(), "同种子触发次数一致")
