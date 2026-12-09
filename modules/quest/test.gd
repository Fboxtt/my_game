extends "res://tests/testkit.gd"
## 任务节点自测：只通过 bus().call("emit", ...) 模拟事件推进，
## 经济用 FakeEconomy 记账，不需要真的 waves / monsters / boss 模块。

const QuestScript = preload("res://modules/quest/quest.gd")


func _run() -> void:
	_test_initial()
	_test_chain()
	_test_guards()


func _make_game() -> Object:
	var eco := FakeEconomy.new()
	return make_game([QuestScript.new()], {"economy": eco})


func _kill() -> void:
	bus().call("emit", Events.MONSTER_KILLED, {
		"id": "m_test", "kind": "monkey_ghost",
		"pos": Vector3.ZERO, "guishi": 0.0,
	})


func _wave(n: int) -> void:
	bus().call("emit", Events.WAVE_ENDED, {"wave": n, "survived": true})


func _day(n: int) -> void:
	bus().call("emit", Events.DAY_STARTED, {"day": n})


func _boss() -> void:
	bus().call("emit", Events.BOSS_SPAWNED, {
		"id": "boss_test", "kind": "ghost_king",
		"pos": Vector3.ZERO, "night": 4,
	})


## 开局：自动开启第一个节点并发出 quest.started。
func _test_initial() -> void:
	print("=== 任务：初始状态 ===")
	var game := _make_game()
	var quest: Object = game.call("service", Services.QUEST)
	check(quest != null, "quest 服务已注册")
	check((quest.call("all") as Array).size() == 7, "配置里共 7 个任务节点（含链尾新增任务）")
	var active: Array = quest.call("active")
	check(active.size() == 1, "当前只有 1 个任务")
	check(str(active[0]["id"]) == "first_gold", "开局任务是 first_gold")
	check(str(active[0]["title"]) == "第一桶金", "任务标题来自配置")
	check(int(active[0]["count"]) == 0, "开局进度为 0")
	check(int(quest.call("progress", "first_gold")) == 0, "progress 初始为 0")
	check(int(quest.call("target_of", "first_gold")) == 3, "target_of 读取配置目标 3")
	check(not bool(quest.call("is_complete", "first_gold")), "开局任务未完成")
	check(int(quest.call("completed_count")) == 0, "开局已完成数 0")
	var counts: Dictionary = bus().get("emit_counts")
	check(int(counts.get(Events.QUEST_STARTED, 0)) == 1, "setup 发出一次 quest.started")
	check(int(counts.get(Events.QUEST_COMPLETED, 0)) == 0, "setup 不发 quest.completed")


## 完整链路：击杀 → 波次 → 天数 → Boss → 第8天，逐项领奖。
func _test_chain() -> void:
	print("=== 任务：击杀推进与领奖 ===")
	var game := _make_game()
	var quest: Object = game.call("service", Services.QUEST)
	var eco: Object = game.call("service", Services.ECONOMY)
	# make_game 会 reset 总线，订阅必须放在装配之后
	var started: Array = []
	var completed: Array = []
	bus().call("on", Events.QUEST_STARTED, func(p: Dictionary) -> void: started.append(str(p.get("questId", ""))))
	bus().call("on", Events.QUEST_COMPLETED, func(p: Dictionary) -> void: completed.append(p))

	check(not bool(quest.call("claim", "first_gold")), "未完成不能领取奖励")
	check(is_equal_approx(float(eco.call("get_guishi")), 10.0), "领取失败不入账")
	check(completed.is_empty(), "领取失败不发 quest.completed")

	_kill()
	check(int(quest.call("progress", "first_gold")) == 1, "第 1 次击杀进度 1")
	_kill()
	check(int(quest.call("progress", "first_gold")) == 2, "第 2 次击杀进度 2")
	check(not bool(quest.call("is_complete", "first_gold")), "2/3 时仍未完成")
	_kill()
	check(int(quest.call("progress", "first_gold")) == 3, "第 3 次击杀进度 3")
	check(bool(quest.call("is_complete", "first_gold")), "达到目标即完成")
	check(int(quest.call("completed_count")) == 0, "完成不会自动领取")
	_kill()
	check(int(quest.call("progress", "first_gold")) == 3, "完成后进度封顶不溢出")

	check(bool(quest.call("claim", "first_gold")), "完成后领奖成功")
	check(is_equal_approx(float(eco.call("get_guishi")), 15.0), "奖励 5 诡石入账")
	check(completed.size() == 1, "发一次 quest.completed")
	check(str(completed[0]["questId"]) == "first_gold", "完成事件 questId 正确")
	check(is_equal_approx(float(completed[0]["reward"]), 5.0), "完成事件 reward 正确")
	check(int(quest.call("completed_count")) == 1, "已完成数变为 1")
	check(started.size() == 1 and str(started[0]) == "mimic_expose", "链式开启 mimic_expose 并发 quest.started")
	var active: Array = quest.call("active")
	check(str(active[0]["id"]) == "mimic_expose", "当前任务切换为 mimic_expose")

	print("=== 任务：波次推进 ===")
	_wave(1)
	check(int(quest.call("progress", "mimic_expose")) == 1, "熬过第 1 波进度 1")
	check(bool(quest.call("is_complete", "mimic_expose")), "伪装者目标 1，一波即完成")
	_wave(2)
	check(int(quest.call("progress", "rain_wall")) == 2, "雨季守城随波次推进到 2")
	check(bool(quest.call("is_complete", "mimic_expose")), "伪装者完成")
	check(bool(quest.call("claim", "mimic_expose")), "领取伪装者奖励")
	check(is_equal_approx(float(eco.call("get_guishi")), 25.0), "累计 15 + 10")
	check(started.has("rain_wall"), "链式开启 rain_wall")
	check(bool(quest.call("claim", "rain_wall")), "已完成的雨季守城可直接领取")
	check(is_equal_approx(float(eco.call("get_guishi")), 40.0), "累计 +15")
	check(started.has("grinder_start"), "链式开启 grinder_start")

	print("=== 任务：天数推进 ===")
	for i: int in 4:
		_day(i + 1)
	check(int(quest.call("progress", "grinder_start")) == 4, "到第 4 天进度 4")
	check(bool(quest.call("is_complete", "grinder_start")), "绞肉机启动完成")
	check(int(quest.call("progress", "enduring_night")) == 4, "撑过永夜同日推进到 4")
	check(not bool(quest.call("is_complete", "enduring_night")), "撑过永夜需 8 天")
	check(bool(quest.call("claim", "grinder_start")), "领取绞肉机启动奖励")
	check(is_equal_approx(float(eco.call("get_guishi")), 60.0), "累计 +20")
	check(started.has("king_slayer"), "链式开启 king_slayer")

	print("=== 任务：Boss 现身 ===")
	check(not bool(quest.call("is_complete", "king_slayer")), "诡王未现身时未完成")
	_boss()
	check(int(quest.call("progress", "king_slayer")) == 1, "诡王现身进度 1")
	check(bool(quest.call("is_complete", "king_slayer")), "诡王现世完成")
	check(bool(quest.call("claim", "king_slayer")), "领取诡王奖励")
	check(is_equal_approx(float(eco.call("get_guishi")), 100.0), "累计 +40")
	check(started.has("enduring_night"), "链式开启 enduring_night")

	print("=== 任务：撑过第 8 天 ===")
	for i: int in 4:
		_day(i + 5)
	check(int(quest.call("progress", "enduring_night")) == 8, "到第 8 天进度 8")
	check(bool(quest.call("is_complete", "enduring_night")), "撑过永夜完成")
	check(bool(quest.call("claim", "enduring_night")), "领取撑过永夜奖励")
	check(is_equal_approx(float(eco.call("get_guishi")), 200.0), "累计 +100")
	check(completed.size() == 6, "共发出 6 次 quest.completed")
	check(int(quest.call("completed_count")) == 6, "6 个任务全部完成")
	# v3：新增任务置于链尾，领取完原 6 个后应轮到它（验证 main 链未被打断）
	var tail_active: Array = quest.call("active")
	check(tail_active.size() == 1, "链尾仍有 1 个当前任务")
	check(str((tail_active[0] as Dictionary).get("id", "")) == "three_day_survive", "链尾节点为 three_day_survive")

	# A6：链尾三日任务（day/target=3/reward=10）随天数推进完成，claim 拿到 +10。
	# 天数已推进到第 8 天，_advance 遍历所有未领取的 day 任务，链尾 count 同步到 3。
	var tail: Dictionary = tail_active[0] as Dictionary
	check(str(tail.get("trigger", "")) == "day", "链尾任务 trigger 为 day（与配置一致）")
	check(int(tail.get("target", 0)) == 3, "链尾任务 target=3（与配置一致）")
	check(int(tail.get("reward", 0)) == 10, "链尾任务 reward=10（与配置一致）")
	check(int(quest.call("progress", "three_day_survive")) == 3, "链尾任务随天数推进到 3")
	check(bool(quest.call("is_complete", "three_day_survive")), "链尾三日任务已完成可领取")
	check(bool(quest.call("claim", "three_day_survive")), "链尾三日任务领取成功")
	check(is_equal_approx(float(eco.call("get_guishi")), 210.0), "三日奖励 +10 入账：200→210")
	check(int(quest.call("completed_count")) == 7, "7 个任务全部完成")
	check(completed.size() == 7, "共发出 7 次 quest.completed")
	check((quest.call("active") as Array).is_empty(), "领取链尾后无当前任务")


## 守卫：重复领取、未知 id、全部任务的读取接口。
func _test_guards() -> void:
	print("=== 任务：异常与查询 ===")
	var game := _make_game()
	var quest: Object = game.call("service", Services.QUEST)
	var eco: Object = game.call("service", Services.ECONOMY)

	check(not bool(quest.call("claim", "not_exist")), "未知任务领取失败")
	check(int(quest.call("progress", "not_exist")) == 0, "未知任务进度为 0")
	check(int(quest.call("target_of", "not_exist")) == 0, "未知任务目标为 0")
	check(not bool(quest.call("is_complete", "not_exist")), "未知任务不算完成")

	for i: int in 3:
		_kill()
	check(bool(quest.call("claim", "first_gold")), "正常领取 first_gold")
	check(not bool(quest.call("claim", "first_gold")), "重复领取失败")
	check(is_equal_approx(float(eco.call("get_guishi")), 15.0), "重复领取不发奖励")

	var all_nodes: Array = quest.call("all")
	check(all_nodes.size() == 7, "all() 返回 7 个节点（含链尾新增任务）")
	check(str(all_nodes[0]["id"]) == "first_gold", "all() 保持配置顺序")
	check(int(all_nodes[0]["count"]) == 3, "all() 的 count 是实时进度")
	check(int(all_nodes[5]["target"]) == 8, "all() 读取末节点目标 8")
