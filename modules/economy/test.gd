extends "res://tests/testkit.gd"
## 经济模块自测（诡石账本 + 捕兽夹）。
##
## 需要诡火能力时用 FakeFire，不 import 真的诡火模块。

func _run() -> void:
	_test_ledger()
	_test_trap_cycle()
	_test_trap_rules()
	_test_trap_finish_ignores_light()
	_test_trap_timeout()
	_test_trap_no_prey()
	_test_trap_broke()


## 造一个带假诡火（半径 5、中心在原点）的 Game。
## override 是要替换的 economy 配置内容（不是包着配置名的字典）。
func _eco_game(override: Dictionary = {}) -> Object:
	var fire := FakeFire.new()
	fire.add_fire("f1", Vector3.ZERO, 5.0)
	var overrides: Dictionary = {}
	if not override.is_empty():
		overrides["economy"] = override
	return make_game([EconomyModule.new()], {"fire": fire}, 1, overrides)


func _test_ledger() -> void:
	print("=== 经济：账本 ===")
	var game := _eco_game()
	var eco: Object = game.call("service", Services.ECONOMY)
	check(eco != null, "economy 服务已注册")
	check(is_equal_approx(float(eco.call("get_guishi")), 10.0), "开局 10 诡石")

	eco.call("add", 5.0)
	check(is_equal_approx(float(eco.call("get_guishi")), 15.0), "加 5 后 15")

	check(bool(eco.call("spend", 10.0)), "花 10 成功")
	check(is_equal_approx(float(eco.call("get_guishi")), 5.0), "剩 5")

	print("=== 经济：余额不足 ===")
	check(not bool(eco.call("spend", 99.0)), "余额不足时 spend 失败")
	check(is_equal_approx(float(eco.call("get_guishi")), 5.0), "失败不扣款")
	check(not bool(eco.call("can_afford", 99.0)), "can_afford 判定买得起")
	check(bool(eco.call("can_afford", 5.0)), "can_afford 恰好够")
	check(bool(eco.call("can_afford", 0.0)), "0 总是买得起")

	print("=== 经济：异常输入 ===")
	eco.call("add", -5.0)
	check(is_equal_approx(float(eco.call("get_guishi")), 5.0), "负数增加无效")
	check(not bool(eco.call("spend", -1.0)), "负数花费被拒")

	print("=== 经济：击杀入账 ===")
	bus().call("emit", Events.MONSTER_KILLED, {
		"id": "m1", "kind": "monkey_ghost", "pos": Vector3.ZERO, "guishi": 1.0,
	})
	check(is_equal_approx(float(eco.call("get_guishi")), 6.0), "击杀 +1 诡石")
	bus().call("emit", Events.MONSTER_KILLED, {
		"id": "m2", "kind": "flesh_worm", "pos": Vector3.ZERO, "guishi": 2.0,
	})
	check(is_equal_approx(float(eco.call("get_guishi")), 8.0), "击杀 +2 诡石")

	print("=== 经济：捕兽夹自己发的击杀不重复入账 ===")
	bus().call("emit", Events.MONSTER_KILLED, {
		"id": "trap_prey", "kind": "monkey_ghost", "pos": Vector3.ZERO, "guishi": 1.0,
	})
	check(is_equal_approx(float(eco.call("get_guishi")), 8.0), "trap_prey 的击杀被跳过")

	print("=== 经济：事件 ===")
	var changes: Array = []
	var record := func(payload: Dictionary) -> void:
		changes.append(payload)
	bus().call("on", Events.RESOURCE_CHANGED, record)
	eco.call("add", 3.0)
	check(changes.size() == 1, "加钱发一次事件")
	check(str(changes[0]["key"]) == "guishi", "事件 key 是 guishi")
	check(is_equal_approx(float(changes[0]["delta"]), 3.0), "delta 正确")
	check(is_equal_approx(float(changes[0]["value"]), 11.0), "value 是变动后的余额")


func _test_trap_cycle() -> void:
	print("=== 捕兽夹：完整循环 ===")
	var game := _eco_game()
	var eco: Object = game.call("service", Services.ECONOMY)
	var trap: Object = game.call("service", Services.TRAP)
	check(trap != null, "trap 服务已注册")
	check(str(trap.call("state")) == "idle", "初始 idle")
	check(int(trap.call("durability")) == 5, "耐久 5")

	var safe := Vector3.ZERO
	var outside := Vector3(7, 0, 0)
	var before := float(eco.call("get_guishi"))

	# 抛夹：免费，不扣诡石
	var thrown := bool(trap.call("throw_trap", safe, outside))
	check(thrown, "抛夹成功")
	check(str(trap.call("state")) == "waiting", "状态 waiting")
	check(is_equal_approx(float(eco.call("get_guishi")), before), "抛夹免费（普通人力机械）")

	print("=== 捕兽夹：等待咬钩 ===")
	check(not bool(trap.call("throw_trap", safe, outside)), "waiting 时不能再抛")
	game.call("step", 20.0)
	check(str(trap.call("state")) == "sprung", "等待后咬钩 sprung")

	# 拉回
	check(bool(trap.call("reel")), "拉回成功")
	check(str(trap.call("state")) == "reeled", "状态 reeled")
	game.call("step", 2.0)

	var pos: Vector3 = trap.get("trap_monster_pos")
	var fire: Object = game.call("service", Services.FIRE)
	check(bool(fire.call("is_safe", pos)), "诡物被拖进光圈")
	check(int(trap.call("durability")) == 5, "补刀前耐久不变")

	# 补刀
	var g_before := float(eco.call("get_guishi"))
	var finished := bool(trap.call("finish"))
	check(finished, "补刀成功")
	check(str(trap.call("state")) == "idle", "回到 idle")
	check(int(trap.call("durability")) == 4, "补刀后耐久 4")
	check(is_equal_approx(float(eco.call("get_guishi")), g_before + 1.0), "获得 1 诡石（猴头鬼）")


func _test_trap_rules() -> void:
	print("=== 捕兽夹：抛夹位置规则 ===")
	var game := _eco_game()
	var trap: Object = game.call("service", Services.TRAP)
	var fire: Object = game.call("service", Services.FIRE)
	var safe := Vector3.ZERO
	var outside := Vector3(7, 0, 0)
	# 人不在光圈内
	check(not bool(trap.call("throw_trap", Vector3(20, 0, 0), outside)), "人在圈外不能抛")
	# 落点在光圈内
	check(not bool(trap.call("throw_trap", safe, Vector3(2, 0, 0))), "落点在圈内不能抛")
	# 距离太近
	check(not bool(trap.call("throw_trap", safe, Vector3(0.5, 0, 0))), "距离过近不能抛")
	# 距离太远
	check(not bool(trap.call("throw_trap", safe, Vector3(20, 0, 0))), "距离过远不能抛")
	check(str(trap.call("state")) == "idle", "失败的抛夹不改变状态")

	print("=== 捕兽夹：状态机守卫 ===")
	check(not bool(trap.call("reel")), "idle 时不能拉回")
	check(not bool(trap.call("finish")), "idle 时不能补刀")
	check(str(trap.call("state")) == "idle", "失败的调用不改变状态")

	print("=== 捕兽夹：拉回未完成不能补刀 ===")
	trap.call("throw_trap", safe, outside)
	game.call("step", 20.0)
	trap.call("reel")
	game.call("step", 0.1)
	# 只拉了 0.1 秒，还没拉回手边
	check(not bool(trap.call("finish")), "拉回未完成时补刀被拒")
	check(str(trap.call("state")) == "reeled", "被拒后仍是 reeled")
	game.call("step", 2.0)
	check(bool(trap.call("finish")), "拉回完成后可以补刀")

	fire.call("set_alive", "f1", true)

	print("=== 捕兽夹：咬钩后不拉回就一直等着 ===")
	trap.call("throw_trap", safe, outside)
	game.call("step", 20.0)
	check(str(trap.call("state")) == "sprung", "咬钩后停在 sprung")
	game.call("step", 60.0)
	check(str(trap.call("state")) == "sprung", "sprung 不会自己超时")
	check(not bool(trap.call("throw_trap", safe, outside)), "sprung 时不能再抛")


## 补刀只看拉回完成，不受光圈存亡影响（用独立 game，避免污染其他用例）。
func _test_trap_finish_ignores_light() -> void:
	print("=== 捕兽夹：光圈熄灭也能补刀 ===")
	var game := _eco_game()
	var trap: Object = game.call("service", Services.TRAP)
	var fire: Object = game.call("service", Services.FIRE)
	check(bool(trap.call("throw_trap", Vector3.ZERO, Vector3(7, 0, 0))), "抛夹成功")
	game.call("step", 20.0)
	check(bool(trap.call("reel")), "拉回成功")
	game.call("step", 2.0)
	fire.call("set_alive", "f1", false)
	check(not bool(fire.call("is_safe", Vector3.ZERO)), "此时手边已不在光圈内")
	check(bool(trap.call("finish")), "光圈消失后仍可补刀")


func _test_trap_timeout() -> void:
	print("=== 捕兽夹：超时落空 ===")
	# 咬钩延迟比 maxWait 还长 -> 永远等不到
	var override := {
		"startGuishi": 100.0,
		"trap": {
			"cost": 0.0,
			"durability": 5,
			"minBiteDelay": 60.0,
			"maxBiteDelay": 90.0,
			"maxWait": 10.0,
			"reelTime": 1.5,
			"minThrowDistance": 1.0,
			"maxThrowDistance": 8.0,
		},
		"trappable": ["monkey_ghost"],
	}
	var game := _eco_game(override)
	var trap: Object = game.call("service", Services.TRAP)
	var reasons: Array = []
	var record := func(payload: Dictionary) -> void:
		reasons.append(str(payload.get("reason", "")))
	bus().call("on", Events.TRAP_EXPIRED, record)

	trap.call("throw_trap", Vector3.ZERO, Vector3(7, 0, 0))
	check(str(trap.call("state")) == "waiting", "抛夹后 waiting")
	game.call("step", 15.0)
	check(str(trap.call("state")) == "idle", "超时后回到 idle")
	check(reasons.has("timeout"), "发出 trap.expired(timeout)")
	check(int(trap.call("durability")) == 5, "落空不损耐久")

	print("=== 捕兽夹：免费工具不看余额 ===")
	var override2 := {
		"startGuishi": 0.0,
		"trap": {
			"cost": 0.0, "durability": 5,
			"minBiteDelay": 1.0, "maxBiteDelay": 2.0, "maxWait": 30.0,
			"reelTime": 1.5, "minThrowDistance": 1.0, "maxThrowDistance": 8.0,
		},
		"trappable": ["monkey_ghost"],
	}
	var game2 := _eco_game(override2)
	var trap2: Object = game2.call("service", Services.TRAP)
	check(bool(trap2.call("throw_trap", Vector3.ZERO, Vector3(7, 0, 0))), "0 诡石也能抛夹")
	check(str(trap2.call("state")) == "waiting", "状态变为 waiting")


func _test_trap_no_prey() -> void:
	print("=== 捕兽夹：没有可捕获诡物 ===")
	var override := {
		"startGuishi": 100.0,
		"trap": {
			"cost": 0.0, "durability": 5,
			"minBiteDelay": 1.0, "maxBiteDelay": 2.0, "maxWait": 30.0,
			"reelTime": 1.5, "minThrowDistance": 1.0, "maxThrowDistance": 8.0,
		},
		"trappable": [],
	}
	var game := _eco_game(override)
	var trap: Object = game.call("service", Services.TRAP)
	var reasons: Array = []
	var record := func(payload: Dictionary) -> void:
		reasons.append(str(payload.get("reason", "")))
	bus().call("on", Events.TRAP_EXPIRED, record)
	trap.call("throw_trap", Vector3.ZERO, Vector3(7, 0, 0))
	game.call("step", 5.0)
	check(str(trap.call("state")) == "idle", "无可捕获诡物时落空")
	check(reasons.has("empty"), "发出 trap.expired(empty)")


func _test_trap_broke() -> void:
	print("=== 捕兽夹：耐久耗尽 ===")
	var game := _eco_game()
	var trap: Object = game.call("service", Services.TRAP)
	var safe := Vector3.ZERO
	var outside := Vector3(7, 0, 0)
	# 直接把耐久调到 1，验证"最后一点耐久用完就损坏"
	trap.set("trap_durability", 1)
	var expired: Array = []
	var record := func(payload: Dictionary) -> void:
		expired.append(str(payload.get("reason", "")))
	bus().call("on", Events.TRAP_EXPIRED, record)
	trap.call("throw_trap", safe, outside)
	game.call("step", 20.0)
	trap.call("reel")
	game.call("step", 2.0)
	trap.call("finish")
	check(expired.has("worn"), "耐久耗尽发出 trap.expired(worn)")
	check(int(trap.call("durability")) == 5, "夹子免费，坏了自动换新（耐久回到 5）")
	check(bool(trap.call("throw_trap", safe, outside)), "换新后能立刻再抛")
