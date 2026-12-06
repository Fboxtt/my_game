extends SceneTree
## 模块自测：fire / daynight / economy。
## 运行：godot --headless --path . --script res://tests/modules_test.gd
##
## 规则：**测试不 import 别的模块**。需要别的模块的能力时，
## 在测试里写一个假实现注册同名服务（见 FakeFire）。

var passes := 0
var fails := 0

var _bus: Node
var _data: Node


func bus() -> Node:
	if _bus == null:
		_bus = root.get_node("Bus")
	return _bus


func data() -> Node:
	if _data == null:
		_data = root.get_node("Data")
	return _data


func check(cond: bool, label: String) -> void:
	if cond:
		passes += 1
		print("  PASS ", label)
	else:
		fails += 1
		print("  FAIL ", label)


## 假的诡火服务：光圈半径固定 5 米，中心在原点。
## 只实现 economy 用到的那几个方法。
class FakeFire:
	var radius := 5.0

	func is_safe(pos: Vector3) -> bool:
		var dx := pos.x
		var dz := pos.z
		return dx * dx + dz * dz <= radius * radius

	func add_fuel(_id: String, _amount: float) -> float:
		return 0.0

	func radius_of(_id: String) -> float:
		return radius


## 构造一个装好模块的 Game。
## with_fire=true 用真诡火模块，false 用 FakeFire。
func make_game(with_fire: bool, eco_override: Dictionary = {}) -> Object:
	bus().call("reset")
	data().call("load_all")
	if not eco_override.is_empty():
		# 测试要改经济配置时，直接改内存里的配置
		var cfg: Dictionary = data().get("config")
		cfg["economy"] = eco_override
	var game: Node = root.get_node("Game")
	game.call("shutdown")
	game.call("bind", bus(), data())
	game.call("init_runtime", 1)
	var mods: Array = []
	if with_fire:
		mods.append(FireModule.new())
	mods.append(DayNightModule.new())
	mods.append(EconomyModule.new())
	game.call("install", mods)
	if not with_fire:
		game.call("register_service", "fire", FakeFire.new())
	return game


func _initialize() -> void:
	_test_fire()
	_test_fire_upgrade()
	_test_daynight()
	_test_economy_ledger()
	_test_trap_cycle()
	_test_trap_timeout()

	print("")
	print("通过 %d 项，失败 %d 项" % [passes, fails])
	quit(1 if fails > 0 else 0)


func _test_fire() -> void:
	print("=== 诡火：放置与光圈 ===")
	var game := make_game(true)
	var fire: Object = game.call("service", "fire")
	check(fire != null, "fire 服务已注册")

	bus().call("emit", Events.BUILDING_PLACED, {"id": "f1", "defId": "fire", "pos": Vector3.ZERO, "level": 1})
	check(int(fire.call("level_of", "f1")) == 1, "诡火等级为 1")
	check(bool(fire.call("is_alive", "f1")), "放置后是亮的")
	# 1 级半径 5，容量 30
	check(is_equal_approx(float(fire.call("radius_of", "f1")), 5.0), "满燃料半径等于 1 级半径 5")
	check(is_equal_approx(float(fire.call("capacity_of", "f1")), 30.0), "容量 30")
	check(is_equal_approx(float(fire.call("fuel_of", "f1")), 30.0), "初始满燃料")

	print("=== 诡火：安全判定 ===")
	check(bool(fire.call("is_safe", Vector3(3, 0, 0))), "3 米处在圈内")
	check(bool(fire.call("is_safe", Vector3(0, 0, -4.5))), "z 方向 4.5 米在圈内")
	check(not bool(fire.call("is_safe", Vector3(6, 0, 0))), "6 米处在圈外")
	check(not bool(fire.call("is_safe", Vector3(10, 0, 10))), "远处在圈外")
	# 光圈是地面上的圆：高度不影响判定
	check(bool(fire.call("is_safe", Vector3(0, 100, 0))), "高度不影响判定（地面圆）")

	print("=== 诡火：燃料消耗 ===")
	game.call("step", 10.0)
	# burnPerSec 0.2，10 秒烧 2
	check(is_equal_approx(float(fire.call("fuel_of", "f1")), 28.0), "10 秒后燃料 28")
	var r := float(fire.call("radius_of", "f1"))
	check(r < 5.0 and r > 4.5, "燃料减少后半径收缩（%.2f）" % r)

	print("=== 诡火：熄灭 ===")
	game.call("step", 200.0)
	check(not bool(fire.call("is_alive", "f1")), "燃料烧尽后熄灭")
	check(is_equal_approx(float(fire.call("radius_of", "f1")), 0.0), "熄灭后半径为 0")
	check(not bool(fire.call("is_safe", Vector3.ZERO)), "熄灭后原点也不安全")

	print("=== 诡火：重新点燃 ===")
	var added := float(fire.call("add_fuel", "f1", 10.0))
	check(is_equal_approx(added, 10.0), "加 10 燃料")
	check(bool(fire.call("is_alive", "f1")), "加燃料后重新亮起")
	check(float(fire.call("radius_of", "f1")) > 0.0, "重新亮起后有半径")

	print("=== 诡火：容量上限 ===")
	fire.call("add_fuel", "f1", 9999.0)
	check(is_equal_approx(float(fire.call("fuel_of", "f1")), 30.0), "超出容量部分丢弃")

	print("=== 诡火：异常输入 ===")
	check(is_equal_approx(float(fire.call("add_fuel", "nonexistent", 5.0)), 0.0), "不存在的诡火返回 0")
	check(is_equal_approx(float(fire.call("add_fuel", "f1", -5.0)), 0.0), "负数燃料返回 0")
	check(is_equal_approx(float(fire.call("radius_of", "nonexistent")), 0.0), "不存在的诡火半径 0")

	print("=== 诡火：事件 ===")
	# 注意：不能在装配后调 bus().reset()——那会连模块自己注册的订阅一起清掉。
	# 要换干净的监听环境，得重新 make_game()。
	var game2 := make_game(true)
	var fire2: Object = game2.call("service", "fire")
	var events: Array = []
	var record := func(payload: Dictionary) -> void:
		events.append(payload)
	bus().call("on", Events.FIRE_EXTINGUISHED, record)
	bus().call("on", Events.FIRE_FUEL_CHANGED, record)
	bus().call("emit", Events.BUILDING_PLACED, {"id": "f2", "defId": "fire", "pos": Vector3(50, 0, 50), "level": 1})
	check(events.size() >= 1, "放置时发出事件")
	game2.call("step", 500.0)
	var saw_ext := false
	for e: Dictionary in events:
		if e.has("fireId") and str(e["fireId"]) == "f2" and not e.has("fuel"):
			saw_ext = true
	check(saw_ext, "熄灭时发出 fire.extinguished")

	print("=== 诡火：非诡火建筑不处理 ===")
	var before := int(fire.call("level_of", "f1"))
	bus().call("emit", Events.BUILDING_PLACED, {"id": "t1", "defId": "arrow_tower", "pos": Vector3(3, 0, 3), "level": 1})
	check(int(fire.call("level_of", "f1")) == before, "箭塔不影响诡火")
	check(not bool(fire.call("is_alive", "t1")), "箭塔不会被当成诡火")


func _test_fire_upgrade() -> void:
	print("=== 诡火：升级 ===")
	var game := make_game(true)
	var fire: Object = game.call("service", "fire")
	bus().call("emit", Events.BUILDING_PLACED, {"id": "f1", "defId": "fire", "pos": Vector3.ZERO, "level": 1})
	game.call("step", 15.0)
	var fuel_before := float(fire.call("fuel_of", "f1"))

	var ok := bool(fire.call("upgrade", "f1", 2))
	check(ok, "升级到 2 级成功")
	check(int(fire.call("level_of", "f1")) == 2, "等级变为 2")
	check(is_equal_approx(float(fire.call("capacity_of", "f1")), 80.0), "2 级容量 80")
	# 升级保留燃料比例：原来 30 容量烧到 27（90%），升级后应是 72
	var ratio := fuel_before / 30.0
	var expected := ratio * 80.0
	check(is_equal_approx(float(fire.call("fuel_of", "f1")), expected), "升级保留燃料比例（%.1f）" % expected)
	check(is_equal_approx(float(fire.call("radius_of", "f1")), 10.0 * ratio), "升级后半径按比例（10 * %.2f）" % ratio)

	print("=== 诡火：升级边界 ===")
	check(not bool(fire.call("upgrade", "f1", 2)), "同级升级无效")
	check(not bool(fire.call("upgrade", "f1", 1)), "降级无效")
	check(not bool(fire.call("upgrade", "f1", 99)), "不存在的等级无效")
	check(not bool(fire.call("upgrade", "nonexistent", 2)), "不存在的诡火升级无效")

	print("=== 诡火：经事件升级 ===")
	bus().call("emit", Events.BUILDING_UPGRADED, {"id": "f1", "defId": "fire", "level": 3})
	check(int(fire.call("level_of", "f1")) == 3, "经事件升到 3 级")
	check(is_equal_approx(float(fire.call("capacity_of", "f1")), 200.0), "3 级容量 200")
	# 重复的旧等级事件不应回退
	bus().call("emit", Events.BUILDING_UPGRADED, {"id": "f1", "defId": "fire", "level": 2})
	check(int(fire.call("level_of", "f1")) == 3, "旧等级事件不回退")


func _test_daynight() -> void:
	print("=== 昼夜：阶段切换 ===")
	var game := make_game(false)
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

	print("=== 昼夜：跨天 ===")
	var days: Array = []
	var day_record := func(payload: Dictionary) -> void:
		days.append(int(payload.get("day", 0)))
	bus().call("on", Events.DAY_STARTED, day_record)
	game.call("step", 100.0)
	check(clock.day == 2, "进入第 2 天")
	check(days.size() == 1 and int(days[0]) == 2, "发出 day.started")

	print("=== 昼夜：夜晚事件 ===")
	var nights: Array = []
	var night_record := func(payload: Dictionary) -> void:
		nights.append(int(payload.get("day", 0)))
	bus().call("on", Events.NIGHT_STARTED, night_record)
	game.call("step", 130.0)
	check(nights.size() >= 1, "再次进入夜晚时发出 night.started")


func _test_economy_ledger() -> void:
	print("=== 经济：账本 ===")
	var game := make_game(false)
	var eco: Object = game.call("service", "economy")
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
	bus().call("emit", Events.MONSTER_KILLED, {"id": "m1", "kind": "monkey_ghost", "pos": Vector3.ZERO, "guishi": 1.0})
	check(is_equal_approx(float(eco.call("get_guishi")), 6.0), "击杀 +1 诡石")
	bus().call("emit", Events.MONSTER_KILLED, {"id": "m2", "kind": "flesh_worm", "pos": Vector3.ZERO, "guishi": 2.0})
	check(is_equal_approx(float(eco.call("get_guishi")), 8.0), "击杀 +2 诡石")

	print("=== 经济：事件 ===")
	var changes: Array = []
	var record := func(payload: Dictionary) -> void:
		changes.append(payload)
	bus().call("on", Events.RESOURCE_CHANGED, record)
	eco.call("add", 3.0)
	check(changes.size() == 1, "加钱发一次事件")
	check(str(changes[0]["key"]) == "guishi", "事件 key 是 guishi")
	check(is_equal_approx(float(changes[0]["delta"]), 3.0), "delta 正确")


func _test_trap_cycle() -> void:
	print("=== 捕兽夹：完整循环 ===")
	var game := make_game(false)
	var eco: Object = game.call("service", "economy")
	var trap: Object = game.call("service", "trap")
	check(trap != null, "trap 服务已注册")
	check(str(trap.call("state")) == "idle", "初始 idle")
	check(int(trap.call("durability")) == 5, "耐久 5")

	var safe := Vector3.ZERO
	var outside := Vector3(7, 0, 0)
	var cost := 3.0
	var before := float(eco.call("get_guishi"))

	# 抛夹
	var thrown := bool(trap.call("throw_trap", safe, outside))
	check(thrown, "抛夹成功")
	check(str(trap.call("state")) == "waiting", "状态 waiting")
	check(is_equal_approx(float(eco.call("get_guishi")), before - cost), "抛夹扣 3 诡石")

	print("=== 捕兽夹：抛夹规则 ===")
	check(not bool(trap.call("throw_trap", safe, outside)), "waiting 时不能再抛")
	game.call("step", 20.0)
	check(str(trap.call("state")) == "sprung", "等待后咬钩 sprung")

	# 拉回
	check(bool(trap.call("reel")), "拉回成功")
	check(str(trap.call("state")) == "reeled", "状态 reeled")
	game.call("step", 2.0)

	var pos: Vector3 = trap.get("trap_monster_pos")
	check(bool((game.call("service", "fire") as Object).call("is_safe", pos)), "诡物被拖进光圈")
	check(int(trap.call("durability")) == 5, "补刀前耐久不变")

	# 补刀
	var g_before := float(eco.call("get_guishi"))
	var finished := bool(trap.call("finish"))
	check(finished, "补刀成功")
	check(str(trap.call("state")) == "idle", "回到 idle")
	check(int(trap.call("durability")) == 4, "补刀后耐久 4")
	check(is_equal_approx(float(eco.call("get_guishi")), g_before + 1.0), "获得 1 诡石（猴头鬼）")

	print("=== 捕兽夹：抛夹位置规则 ===")
	# 人不在光圈内
	check(not bool(trap.call("throw_trap", Vector3(20, 0, 0), outside)), "人在圈外不能抛")
	# 落点在光圈内
	check(not bool(trap.call("throw_trap", safe, Vector3(2, 0, 0))), "落点在圈内不能抛")
	# 距离太近
	check(not bool(trap.call("throw_trap", safe, Vector3(0.5, 0, 0))), "距离过近不能抛")
	# 距离太远
	check(not bool(trap.call("throw_trap", safe, Vector3(20, 0, 0))), "距离过远不能抛")

	print("=== 捕兽夹：状态机守卫 ===")
	check(not bool(trap.call("reel")), "idle 时不能拉回")
	check(not bool(trap.call("finish")), "idle 时不能补刀")
	check(str(trap.call("state")) == "idle", "失败的调用不改变状态")

	print("=== 捕兽夹：没拖进光圈不能补刀 ===")
	trap.call("throw_trap", safe, outside)
	game.call("step", 20.0)
	trap.call("reel")
	game.call("step", 0.1)
	# 只拉了 0.1 秒，还在圈外
	check(not bool(trap.call("finish")), "未进光圈时补刀被拒")
	check(str(trap.call("state")) == "reeled", "被拒后仍是 reeled")
	game.call("step", 2.0)
	check(bool(trap.call("finish")), "拖进光圈后可以补刀")

	print("=== 捕兽夹：耐久耗尽 ===")
	# 到这里已成功补刀 2 次（完整循环 1 次 + 没拖进光圈用例 1 次），耐久 5→3
	check(int(trap.call("durability")) == 3, "耐久已剩 3")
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
	check(int(trap.call("durability")) == 0, "耐久归零")
	check(expired.has("worn"), "耐久耗尽发出 trap.expired(worn)")
	check(not bool(trap.call("throw_trap", safe, outside)), "耐久为 0 时不能抛夹")


func _test_trap_timeout() -> void:
	print("=== 捕兽夹：超时落空 ===")
	# 咬钩延迟比 maxWait 还长 -> 永远等不到
	var override := {
		"startGuishi": 100.0,
		"trap": {
			"cost": 3.0,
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
	var game := make_game(false, override)
	var trap: Object = game.call("service", "trap")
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

	print("=== 捕兽夹：没有可捕获诡物 ===")
	var override2 := {
		"startGuishi": 100.0,
		"trap": {
			"cost": 3.0, "durability": 5,
			"minBiteDelay": 1.0, "maxBiteDelay": 2.0, "maxWait": 30.0,
			"reelTime": 1.5, "minThrowDistance": 1.0, "maxThrowDistance": 8.0,
		},
		"trappable": [],
	}
	var game2 := make_game(false, override2)
	var trap2: Object = game2.call("service", "trap")
	trap2.call("throw_trap", Vector3.ZERO, Vector3(7, 0, 0))
	game2.call("step", 5.0)
	check(str(trap2.call("state")) == "idle", "无可捕获诡物时落空")

	print("=== 捕兽夹：余额不足 ===")
	var override3 := {
		"startGuishi": 1.0,
		"trap": {
			"cost": 3.0, "durability": 5,
			"minBiteDelay": 1.0, "maxBiteDelay": 2.0, "maxWait": 30.0,
			"reelTime": 1.5, "minThrowDistance": 1.0, "maxThrowDistance": 8.0,
		},
		"trappable": ["monkey_ghost"],
	}
	var game3 := make_game(false, override3)
	var trap3: Object = game3.call("service", "trap")
	check(not bool(trap3.call("throw_trap", Vector3.ZERO, Vector3(7, 0, 0))), "余额不足不能抛夹")
	check(str(trap3.call("state")) == "idle", "状态仍为 idle")
