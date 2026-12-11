extends "res://tests/testkit.gd"
## gameover 模块自测：黑暗宽限期（A1/A5/P1-P5）、白天火灭不算、玩家死亡、只发一次、结算数据、胜利。
## 对齐 storyline/feedback-loop/design/FIRE-GRACE-PERIOD-DESIGN.md §1 状态机与 §5 验收。

## graceSeconds 缩短到 3 秒跑失败/恢复路径；graceEnabled=false 回归老行为。
func _make_go_game(grace_seconds: float = 3.0, grace_enabled: bool = true) -> Object:
	var fire := FakeFire.new()
	fire.add_fire("f1", Vector3.ZERO, 5.0)
	var go_cfg := {"winDay": 8, "graceEnabled": grace_enabled, "graceSeconds": grace_seconds}
	return make_game([GameOverModule.new()], {"fire": fire, "economy": FakeEconomy.new()}, 1,
		{"gameover": go_cfg})


func _run() -> void:
	_test_fire_out_grace()
	_test_day_fire_out()
	_test_multi_fire()
	_test_grace_recovered()
	_test_grace_dawn()
	_test_death_priority()
	_test_grace_disabled_legacy()
	_test_grace_save_restore()
	_test_player_dead()
	_test_summary()
	_test_victory()


func _record_over() -> Array:
	var over: Array = []
	bus().call("on", Events.GAME_OVER, func(payload: Dictionary) -> void:
		over.append(payload.duplicate())
	)
	return over


## 把夜晚时钟推进 grace_seconds + 余量；只有 game.running 为真才推进。
func _advance(game: Object, seconds: float, step: float = 0.5) -> void:
	var t := 0.0
	while t < seconds and bool(game.get("running")):
		game.call("step", step)
		t += step


func _test_fire_out_grace() -> void:
	print("=== A1/A5：夜里火全灭 → 宽限期不立即判负，耗尽才 fire_out_after_grace ===")
	var game := _make_go_game()
	var go: Object = game.call("service", Services.GAMEOVER)
	var over := _record_over()

	# 入夜仍有火：不进宽限期
	bus().call("emit", Events.PHASE_CHANGED, {"phase": Clock.PHASE_NIGHT, "day": 2})
	check(not bool(go.call("is_over")), "入夜还有火不失败")
	check(not bool(go.call("grace_active")), "入夜有火不进宽限期")

	# 夜里最后一座火熄灭
	var fire: Object = game.call("service", Services.FIRE)
	fire.call("set_alive", "f1", false)
	bus().call("emit", Events.FIRE_EXTINGUISHED, {"fireId": "f1", "reason": "burnt_out"})
	check(not bool(go.call("is_over")), "A1：火灭瞬间不判负")
	check(bool(go.call("grace_active")), "A1：进入宽限期")
	check(is_equal_approx(float(go.call("grace_remaining")), 3.0), "倒计时初始化为 graceSeconds")
	check(bool(game.get("running")), "A1：宽限期不停止逻辑推进")
	check(over.is_empty(), "A1：宽限期开始不发 game.over")

	# 推进到 2.5s（3 秒宽限）：仍未失败，倒计时单调递减
	_advance(game, 2.5)
	check(not bool(go.call("is_over")), "t<graceSeconds 不判负")
	check(float(go.call("grace_remaining")) > 0.0, "倒计时仍 >0")
	check(float(go.call("grace_remaining")) < 3.0, "倒计时单调递减")
	check(over.is_empty(), "倒计时期间不发 game.over")

	# 推进过 3 秒：此时才失败
	_advance(game, 1.0)
	check(bool(go.call("is_over")), "A5：宽限期耗尽才失败")
	check(str(go.call("reason")) == "fire_out_after_grace", "A5 reason=fire_out_after_grace")
	check(over.size() == 1, "game.over 恰好一次")
	var payload: Dictionary = over[0]
	check(str(payload.get("reason", "")) == "fire_out_after_grace", "A5 payload.reason 一致")
	check(str(payload.get("legacyReason", "")) == "fire_out", "A5 legacyReason=fire_out")
	check(is_equal_approx(float(payload.get("graceSeconds", 0.0)), 3.0), "A5 payload 带 graceSeconds")
	check(bool(payload.get("graceExpired", false)), "A5 payload graceExpired=true（字段镜像）")
	check(not bool(game.get("running")), "A5：失败后逻辑停止")

	var s: Dictionary = go.call("summary")
	check(str(s.get("reason", "")) == str(payload.get("reason", "")), "A5 summary().reason 与 payload 一致")
	check(str(s.get("legacyReason", "")) == str(payload.get("legacyReason", "")), "A5 summary legacyReason 镜像")
	check(bool(s.get("graceExpired", false)) == bool(payload.get("graceExpired", false)),
		"A5 summary graceExpired 与 payload 镜像")

	bus().call("emit", Events.FIRE_EXTINGUISHED, {"fireId": "f1", "reason": "burnt_out"})
	check(over.size() == 1, "P0：结算后事件全部忽略")


func _test_day_fire_out() -> void:
	print("=== 白天火灭不算失败、不进宽限期 ===")
	var game := _make_go_game()
	var go: Object = game.call("service", Services.GAMEOVER)
	var over := _record_over()
	var fire: Object = game.call("service", Services.FIRE)
	fire.call("set_alive", "f1", false)
	bus().call("emit", Events.FIRE_EXTINGUISHED, {"fireId": "f1", "reason": "burnt_out"})
	check(not bool(go.call("is_over")), "白天火灭不失败")
	check(not bool(go.call("grace_active")), "白天火灭不进宽限期")
	_advance(game, 6.0)
	check(not bool(go.call("is_over")), "白天火灭推进多秒仍不失败")
	check(over.is_empty(), "白天不发 game.over")


func _test_multi_fire() -> void:
	print("=== 多座火只灭一座：不进宽限期 ===")
	var game := _make_go_game()
	var fire := FakeFire.new()
	fire.add_fire("f1", Vector3.ZERO, 5.0)
	fire.add_fire("f2", Vector3(2, 0, 0), 5.0)
	# 用同一配置重建，换带两座火的假服务
	var go_cfg := {"winDay": 8, "graceEnabled": true, "graceSeconds": 3.0}
	game = make_game([GameOverModule.new()], {"fire": fire, "economy": FakeEconomy.new()}, 1,
		{"gameover": go_cfg})
	var go: Object = game.call("service", Services.GAMEOVER)
	bus().call("emit", Events.PHASE_CHANGED, {"phase": Clock.PHASE_NIGHT, "day": 2})
	fire.call("set_alive", "f1", false)
	bus().call("emit", Events.FIRE_EXTINGUISHED, {"fireId": "f1", "reason": "drained"})
	check(not bool(go.call("grace_active")), "还有一座亮火不进宽限期")
	check(not bool(go.call("is_over")), "还有一座亮火不失败")


func _test_grace_recovered() -> void:
	print("=== P3：宽限期内复燃 → 清宽限期，不发 game.over ===")
	var game := _make_go_game()
	var go: Object = game.call("service", Services.GAMEOVER)
	var over := _record_over()
	bus().call("emit", Events.PHASE_CHANGED, {"phase": Clock.PHASE_NIGHT, "day": 2})
	var fire: Object = game.call("service", Services.FIRE)
	fire.call("set_alive", "f1", false)
	bus().call("emit", Events.FIRE_EXTINGUISHED, {"fireId": "f1", "reason": "drained"})
	check(bool(go.call("grace_active")), "复燃测试：已进入宽限期")
	# 复燃：tick 轮询发现任一 is_alive 即清宽限期（不依赖 fire.repaired 事件时序）
	fire.call("set_alive", "f1", true)
	game.call("step", 0.5)
	check(not bool(go.call("grace_active")), "P3：复燃清宽限期")
	check(not bool(go.call("is_over")), "P3：复燃不判负")
	check(over.is_empty(), "P3：复燃不发 game.over")
	_advance(game, 4.0)
	check(not bool(go.call("is_over")), "P3：清宽限期后继续推进不失败")


func _test_grace_dawn() -> void:
	print("=== P4：宽限期内天亮 → 按幸存清除，不发 game.over ===")
	var game := _make_go_game()
	var go: Object = game.call("service", Services.GAMEOVER)
	var over := _record_over()
	bus().call("emit", Events.PHASE_CHANGED, {"phase": Clock.PHASE_NIGHT, "day": 2})
	var fire: Object = game.call("service", Services.FIRE)
	fire.call("set_alive", "f1", false)
	bus().call("emit", Events.FIRE_EXTINGUISHED, {"fireId": "f1", "reason": "burnt_out"})
	check(bool(go.call("grace_active")), "天亮测试：已进入宽限期")
	bus().call("emit", Events.PHASE_CHANGED, {"phase": Clock.PHASE_DAY, "day": 3})
	check(not bool(go.call("grace_active")), "P4：天亮清宽限期")
	check(not bool(go.call("is_over")), "P4：天亮不判负")
	check(over.is_empty(), "P4：天亮不发 game.over")
	_advance(game, 4.0)
	check(not bool(go.call("is_over")), "P4：白天不因宽限期失败")


func _test_death_priority() -> void:
	print("=== P1：宽限期内玩家死亡绝对优先；P2：胜利取消宽限期 ===")
	var game := _make_go_game()
	var go: Object = game.call("service", Services.GAMEOVER)
	var over := _record_over()
	bus().call("emit", Events.PHASE_CHANGED, {"phase": Clock.PHASE_NIGHT, "day": 2})
	var fire: Object = game.call("service", Services.FIRE)
	fire.call("set_alive", "f1", false)
	bus().call("emit", Events.FIRE_EXTINGUISHED, {"fireId": "f1", "reason": "pounced"})
	_advance(game, 2.4)  # 5 步 × 0.5 = 2.5s，倒计时剩 0.5s（未耗尽）
	check(bool(go.call("grace_active")), "死亡测试：宽限期濒临耗尽仍激活")
	check(float(go.call("grace_remaining")) > 0.0, "死亡测试：倒计时尚未归零")
	bus().call("emit", Events.PLAYER_DIED, {"reason": "monster"})
	check(str(go.call("reason")) == "player_dead", "P1：死亡优先于倒计时归零")
	check(over.size() == 1 and str(over[0].get("reason", "")) == "player_dead", "P1：只发 player_dead")
	check(not bool(go.call("grace_active")), "P1：死亡终止宽限期")

	# 胜利取消宽限期（另起一局）
	var game2 := _make_go_game()
	var go2: Object = game2.call("service", Services.GAMEOVER)
	var over2 := _record_over()
	bus().call("emit", Events.PHASE_CHANGED, {"phase": Clock.PHASE_NIGHT, "day": 7})
	var fire2: Object = game2.call("service", Services.FIRE)
	fire2.call("set_alive", "f1", false)
	bus().call("emit", Events.FIRE_EXTINGUISHED, {"fireId": "f1", "reason": "burnt_out"})
	check(bool(go2.call("grace_active")), "胜利测试：已进入宽限期")
	bus().call("emit", Events.DAY_STARTED, {"day": 8})
	check(str(go2.call("reason")) == "victory", "P2：胜利优先于宽限期耗尽")
	check(not bool(go2.call("grace_active")), "P2：胜利取消宽限期")
	check(over2.size() == 1 and str(over2[0].get("reason", "")) == "victory", "P2：只发 victory")


func _test_grace_disabled_legacy() -> void:
	print("=== 回归：graceEnabled=false → 立即 fire_out（旧行为） ===")
	var game := _make_go_game(25.0, false)
	var go: Object = game.call("service", Services.GAMEOVER)
	var over := _record_over()
	bus().call("emit", Events.PHASE_CHANGED, {"phase": Clock.PHASE_NIGHT, "day": 2})
	var fire: Object = game.call("service", Services.FIRE)
	fire.call("set_alive", "f1", false)
	bus().call("emit", Events.FIRE_EXTINGUISHED, {"fireId": "f1", "reason": "burnt_out"})
	check(bool(go.call("is_over")), "回归：火灭立即判负")
	check(str(go.call("reason")) == "fire_out", "回归：reason 仍为 fire_out")
	check(not bool(go.call("grace_active")), "回归：不进宽限期")
	check(over.size() == 1 and str(over[0].get("reason", "")) == "fire_out", "回归：只发一次 game.over")
	check(not bool(game.get("running")), "回归：立即停止逻辑")


func _test_grace_save_restore() -> void:
	print("=== 存档：宽限期状态随 Module 反射快照往返 ===")
	var game := _make_go_game()
	var go: Object = game.call("service", Services.GAMEOVER)
	bus().call("emit", Events.PHASE_CHANGED, {"phase": Clock.PHASE_NIGHT, "day": 2})
	var fire: Object = game.call("service", Services.FIRE)
	fire.call("set_alive", "f1", false)
	bus().call("emit", Events.FIRE_EXTINGUISHED, {"fireId": "f1", "reason": "burnt_out"})
	_advance(game, 1.0)
	var r_at_save := float(go.call("grace_remaining"))  # 存档瞬间的剩余值
	var saved: Dictionary = game.call("save_state")
	var modules: Dictionary = saved.get("modules", {})
	var snap: Dictionary = modules.get("gameover", {})
	check(bool(snap.get("_grace_active", false)), "快照含 _grace_active=true")
	check(is_equal_approx(float(snap.get("_grace_remaining", 0.0)), r_at_save),
		"快照 _grace_remaining 等于存档瞬间值")
	check(str(snap.get("_grace_source", "")) != "", "快照含 _grace_source")
	# 篡改运行态后读档，应精确恢复到 r_at_save（不是>0 假绿、不是重置满=无限宽限）
	go.set("_grace_active", false)
	go.set("_grace_remaining", 0.0)
	game.call("load_state", saved)
	check(bool(go.call("grace_active")), "读档恢复宽限期激活")
	check(not bool(go.call("is_over")), "读档后不瞬间判负")
	check(is_equal_approx(float(go.call("grace_remaining")), r_at_save),
		"读档恢复剩余倒计时≈存档值（非归零/非重置满）")

	# 旧档兼容：真实读档是新装模块（声明默认 _grace_active=false）后 restore 旧快照。
	# 旧快照的 gameover 段没有 _grace_* 键 → 只回写存在的键，宽限期保持默认关闭，不瞬间失败。
	var game2 := _make_go_game()
	var go2: Object = game2.call("service", Services.GAMEOVER)
	var old_save: Dictionary = game2.call("save_state")
	var old_mods: Dictionary = old_save.get("modules", {})
	var old_go: Dictionary = old_mods.get("gameover", {})
	for k: Variant in old_go.keys():
		if str(k).begins_with("_grace"):
			old_go.erase(k)
	old_mods["gameover"] = old_go
	check(not bool(go2.call("grace_active")), "旧档测试：新装模块默认非宽限期")
	game2.call("load_state", old_save)
	check(not bool(go2.call("grace_active")), "旧档无 _grace_* 键：读回后仍非宽限期")
	check(not bool(go2.call("is_over")), "旧档读回不瞬间判负")


func _test_player_dead() -> void:
	print("=== 失败：玩家死亡 ===")
	var game := _make_go_game()
	var go: Object = game.call("service", Services.GAMEOVER)
	var over := _record_over()
	bus().call("emit", Events.PLAYER_DIED, {"reason": "monster"})
	check(bool(go.call("is_over")), "玩家死亡触发失败")
	check(over.size() == 1 and str(over[0].get("reason", "")) == "player_dead", "reason 是稳定的 player_dead")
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
	var over := _record_over()
	bus().call("emit", Events.DAY_STARTED, {"day": 3})
	check(not bool(go.call("is_over")), "第 3 天不算胜利")
	check(not bool(go.call("won")), "未结算时 won 为假")
	bus().call("emit", Events.DAY_STARTED, {"day": 8})
	check(bool(go.call("is_over")), "第 8 天触发结算")
	check(bool(go.call("won")), "won 为真")
	check(over.size() == 1 and str(over[0].get("reason", "")) == "victory", "发出 game.over(victory)")
	bus().call("emit", Events.DAY_STARTED, {"day": 9})
	check(over.size() == 1, "胜利后不重复结算")

	print("=== 胜利后失败不再覆盖 ===")
	bus().call("emit", Events.PLAYER_DIED, {"reason": "monster"})
	check(over.size() == 1 and str(over[0].get("reason", "")) == "victory", "已胜利不会被失败覆盖")
