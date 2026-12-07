extends "res://tests/testkit.gd"
## gameover 模块自测：入夜火灭、白天火灭不算、玩家死亡、只发一次、结算数据。

func _make_go_game() -> Object:
	var fire := FakeFire.new()
	fire.add_fire("f1", Vector3.ZERO, 5.0)
	return make_game([GameOverModule.new()], {"fire": fire, "economy": FakeEconomy.new()}, 1)


func _run() -> void:
	_test_fire_out()
	_test_player_dead()
	_test_summary()
	_test_victory()


func _test_fire_out() -> void:
	print("=== 失败：白天火灭不算 ===")
	var game := _make_go_game()
	var go: Object = game.call("service", Services.GAMEOVER)
	var over: Array = []
	var record := func(payload: Dictionary) -> void:
		over.append(str(payload.get("reason", "")))
	bus().call("on", Events.GAME_OVER, record)

	bus().call("emit", Events.FIRE_EXTINGUISHED, {"fireId": "f1"})
	check(not bool(go.call("is_over")), "白天火灭不失败")
	check(over.is_empty(), "白天不发 game.over")

	print("=== 失败：入夜有火不算 ===")
	bus().call("emit", Events.PHASE_CHANGED, {"phase": Clock.PHASE_NIGHT, "day": 2})
	check(not bool(go.call("is_over")), "入夜还有火不失败")

	print("=== 失败：夜里火全灭 ===")
	var fire: Object = game.call("service", Services.FIRE)
	fire.call("set_alive", "f1", false)
	bus().call("emit", Events.FIRE_EXTINGUISHED, {"fireId": "f1"})
	check(bool(go.call("is_over")), "夜里火灭触发失败")
	check(over.size() == 1 and over[0] == "fire_out", "reason 是 fire_out")
	check(not bool(game.get("running")), "失败后逻辑停止推进")
	bus().call("emit", Events.FIRE_EXTINGUISHED, {"fireId": "f1"})
	check(over.size() == 1, "重复触发只发一次")


func _test_player_dead() -> void:
	print("=== 失败：玩家死亡 ===")
	var game := _make_go_game()
	var go: Object = game.call("service", Services.GAMEOVER)
	var over: Array = []
	var record := func(payload: Dictionary) -> void:
		over.append(str(payload.get("reason", "")))
	bus().call("on", Events.GAME_OVER, record)

	bus().call("emit", Events.PLAYER_DIED, {"reason": "monster"})
	check(bool(go.call("is_over")), "玩家死亡触发失败")
	check(over.size() == 1 and over[0] == "player_dead", "reason 是稳定的 player_dead")
	bus().call("emit", Events.PLAYER_DIED, {"reason": "monster"})
	check(over.size() == 1, "死亡事件重复也只发一次 game.over")


func _test_summary() -> void:
	print("=== 结算：从模块读数据 ===")
	var game := _make_go_game()
	var go: Object = game.call("service", Services.GAMEOVER)
	bus().call("emit", Events.MONSTER_KILLED, {
		"id": "m1", "kind": "monkey_ghost", "pos": Vector3.ZERO, "guishi": 1.0,
	})
	bus().call("emit", Events.PLAYER_DIED, {"reason": "monster"})
	var s: Dictionary = go.call("summary")
	check(s.has("day") and s.has("kills") and s.has("guishi") and s.has("reason"), "结算字段齐全")
	check(int(s["kills"]) == 1, "击杀数来自 monster.killed")
	check(is_equal_approx(float(s["guishi"]), 11.0), "诡石来自 economy（10+1）")
	check(str(s["reason"]) == "player_dead", "失败原因正确")


func _test_victory() -> void:
	print("=== 胜利：撑到目标天数 ===")
	var game := _make_go_game()
	var go: Object = game.call("service", Services.GAMEOVER)
	var over: Array = []
	bus().call("on", Events.GAME_OVER, func(p: Dictionary) -> void: over.append(str(p.get("reason", ""))))
	bus().call("emit", Events.DAY_STARTED, {"day": 3})
	check(not bool(go.call("is_over")), "第 3 天不算胜利")
	check(not bool(go.call("won")), "未结算时 won 为假")
	bus().call("emit", Events.DAY_STARTED, {"day": 8})
	check(bool(go.call("is_over")), "第 8 天触发结算")
	check(bool(go.call("won")), "won 为真")
	check(over.size() == 1 and str(over[0]) == "victory", "发出 game.over(victory)")
	check(not bool(game.call("is_running")) if game.has_method("is_running") else true, "游戏停止")
	bus().call("emit", Events.DAY_STARTED, {"day": 9})
	check(over.size() == 1, "胜利后不重复结算")

	print("=== 胜利后失败不再覆盖 ===")
	bus().call("emit", Events.PLAYER_DIED, {"reason": "monster"})
	check(over.size() == 1 and str(over[0]) == "victory", "已胜利不会被失败覆盖")
