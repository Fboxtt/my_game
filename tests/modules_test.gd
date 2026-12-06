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
## 只实现别的模块用到的那几个方法。
class FakeFire:
	var radius := 5.0
	var center := Vector3.ZERO
	var alive := true
	## 记录被抽走的燃料：[fire_id, amount]
	var drained: Array = []

	func is_safe(pos: Vector3) -> bool:
		var dx := pos.x - center.x
		var dz := pos.z - center.z
		return dx * dx + dz * dz <= radius * radius

	func add_fuel(_id: String, _amount: float) -> float:
		return 0.0

	func radius_of(_id: String) -> float:
		return radius if alive else 0.0

	func fire_ids() -> Array[String]:
		var result: Array[String] = ["f1"]
		return result

	func is_alive(_id: String) -> bool:
		return alive

	func pos_of(_id: String) -> Vector3:
		return center

	func drain_fuel(id: String, amount: float) -> float:
		drained.append([id, amount])
		return amount


## 构造一个装好模块的 Game。
## with_fire=true 用真诡火模块，false 用 FakeFire。
## extra 是额外要装的模块（按顺序追加在 economy 之后）。
func make_game(with_fire: bool, eco_override: Dictionary = {}, extra: Array = []) -> Object:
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
	for m: Variant in extra:
		mods.append(m)
	game.call("install", mods)
	if not with_fire:
		game.call("register_service", "fire", FakeFire.new())
	return game


func _initialize() -> void:
	_test_fire()
	_test_fire_upgrade()
	_test_fire_drain()
	_test_daynight()
	_test_economy_ledger()
	_test_trap_cycle()
	_test_trap_timeout()
	_test_player()
	_test_monsters()
	_test_monsters_fire_choice()
	_test_waves()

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


func _test_fire_drain() -> void:
	print("=== 诡火：被抽燃料 ===")
	var game := make_game(true)
	var fire: Object = game.call("service", "fire")
	bus().call("emit", Events.BUILDING_PLACED, {"id": "f1", "defId": "fire", "pos": Vector3.ZERO, "level": 1})
	var before := float(fire.call("fuel_of", "f1"))
	var taken := float(fire.call("drain_fuel", "f1", 5.0))
	check(is_equal_approx(taken, 5.0), "抽走 5 燃料")
	check(is_equal_approx(float(fire.call("fuel_of", "f1")), before - 5.0), "燃料减少 5")
	check(bool(fire.call("is_alive", "f1")), "还有燃料时仍亮着")

	print("=== 诡火：抽到熄灭 ===")
	var extinguished: Array = []
	var record := func(payload: Dictionary) -> void:
		extinguished.append(str(payload.get("fireId", "")))
	bus().call("on", Events.FIRE_EXTINGUISHED, record)
	var taken2 := float(fire.call("drain_fuel", "f1", 999.0))
	check(is_equal_approx(taken2, before - 5.0), "抽走的量不超过剩余燃料")
	check(not bool(fire.call("is_alive", "f1")), "抽干后熄灭")
	check(is_equal_approx(float(fire.call("radius_of", "f1")), 0.0), "熄灭后半径 0")
	check(extinguished.has("f1"), "发出 fire.extinguished")

	print("=== 诡火：抽燃料边界 ===")
	check(is_equal_approx(float(fire.call("drain_fuel", "f1", 5.0)), 0.0), "已熄灭时抽不动")
	check(is_equal_approx(float(fire.call("drain_fuel", "nonexistent", 5.0)), 0.0), "不存在的诡火返回 0")
	fire.call("add_fuel", "f1", 10.0)
	check(is_equal_approx(float(fire.call("drain_fuel", "f1", -5.0)), 0.0), "负数无效")
	check(is_equal_approx(float(fire.call("drain_fuel", "f1", 0.0)), 0.0), "0 无效")


func _test_player() -> void:
	print("=== 玩家：注册与初始状态 ===")
	var game := make_game(false, {}, [PlayerModule.new()])
	var player: Object = game.call("service", Services.PLAYER)
	check(player != null, "player 服务已注册")
	var p0: Vector3 = player.call("position")
	check(p0.is_equal_approx(Vector3.ZERO), "初始在原点")
	check(not bool(player.call("is_moving")), "初始没在走")
	check(is_equal_approx(float(player.call("move_speed")), 4.0), "速度取自配置（4 米/秒）")

	print("=== 玩家：移动 ===")
	check(bool(player.call("move_to", Vector3(4, 0, 0))), "设目标后开始走")
	check(bool(player.call("is_moving")), "is_moving 为真")
	game.call("step", 0.1)
	var p1: Vector3 = player.call("position")
	check(is_equal_approx(p1.x, 0.4), "0.1 秒走 0.4 米")
	check(is_equal_approx(p1.z, 0.0), "不偏离直线")
	game.call("step", 1.0)
	var p2: Vector3 = player.call("position")
	check(is_equal_approx(p2.x, 4.0), "走到目标点")
	check(not bool(player.call("is_moving")), "到达后停下")

	print("=== 玩家：不会走过头 ===")
	player.call("place", Vector3.ZERO)
	player.call("move_to", Vector3(0, 0, 0.2))
	game.call("step", 1.0)
	var p3: Vector3 = player.call("position")
	check(is_equal_approx(p3.z, 0.2), "一步比目标远时正好停在目标上")
	check(not bool(player.call("is_moving")), "没有来回抖")

	print("=== 玩家：只动水平面 ===")
	player.call("place", Vector3(0, 5, 0))
	player.call("move_to", Vector3(2, 99, 0))
	game.call("step", 0.1)
	var p4: Vector3 = player.call("position")
	check(is_equal_approx(p4.y, 5.0), "高度不变")
	check(is_equal_approx(p4.x, 0.4), "水平方向照常移动")

	print("=== 玩家：停与摆位 ===")
	player.call("place", Vector3.ZERO)
	player.call("move_to", Vector3(10, 0, 0))
	player.call("stop")
	check(not bool(player.call("is_moving")), "stop 后不再移动")
	game.call("step", 1.0)
	var p5: Vector3 = player.call("position")
	check(p5.is_equal_approx(Vector3.ZERO), "停下后位置不变")
	check(not bool(player.call("move_to", Vector3.ZERO)), "目标就是当前位置时返回 false")
	check(not bool(player.call("is_moving")), "原地不动不算移动")
	player.call("move_to", Vector3(10, 0, 0))
	player.call("place", Vector3(3, 0, 3))
	check(not bool(player.call("is_moving")), "place 清掉移动状态")
	var p6: Vector3 = player.call("position")
	check(p6.is_equal_approx(Vector3(3, 0, 3)), "place 直接摆位")

	print("=== 玩家：安全判定 ===")
	player.call("place", Vector3.ZERO)
	check(bool(player.call("is_safe")), "在光圈内算安全")
	player.call("place", Vector3(20, 0, 0))
	check(not bool(player.call("is_safe")), "在圈外不安全")


func _test_monsters() -> void:
	print("=== 诡物：生成 ===")
	var mm := MonstersModule.new()
	var game := make_game(false, {}, [mm])
	var monsters: Object = game.call("service", Services.MONSTERS)
	check(monsters != null, "monsters 服务已注册")
	check(int(monsters.call("count")) == 0, "初始没有诡物")

	var spawned: Array = []
	var record := func(payload: Dictionary) -> void:
		spawned.append(payload)
	bus().call("on", Events.MONSTER_SPAWNED, record)

	check(str(monsters.call("spawn", "nonexistent_kind", Vector3.ZERO)).is_empty(), "不存在的种类生成失败")
	var id := str(monsters.call("spawn", "monkey_ghost", Vector3(10, 0, 0)))
	check(not id.is_empty(), "生成猴头鬼成功")
	check(int(monsters.call("count")) == 1, "数量 1")
	check(spawned.size() == 1, "发出 monster.spawned")
	check(str(spawned[0]["kind"]) == "monkey_ghost", "事件带种类")
	var mpos: Vector3 = monsters.call("pos_of", id)
	check(is_equal_approx(mpos.x, 10.0), "位置正确")
	check(str(monsters.call("kind_of", id)) == "monkey_ghost", "kind_of 正确")
	check(str(monsters.call("state_of", id)) == "walk", "初始状态 walk")
	check(is_equal_approx(float(monsters.call("hp_of", id)), 20.0), "生命取自数据（20）")

	print("=== 诡物：飞行高度 ===")
	var worm_id := str(monsters.call("spawn", "flesh_worm", Vector3(0, 0, 12)))
	var wpos: Vector3 = monsters.call("pos_of", worm_id)
	check(is_equal_approx(wpos.y, 6.0), "肉虫诡按 altitude 浮在 6 米")

	print("=== 诡物：查询不存在的 id ===")
	check(str(monsters.call("kind_of", "nope")).is_empty(), "kind_of 返回空")
	check(str(monsters.call("state_of", "nope")).is_empty(), "state_of 返回空")
	check(is_equal_approx(float(monsters.call("hp_of", "nope")), 0.0), "hp_of 返回 0")
	var npos: Vector3 = monsters.call("pos_of", "nope")
	check(npos.is_equal_approx(Vector3.ZERO), "pos_of 返回原点")

	print("=== 诡物：趋光移动 ===")
	var mm2 := MonstersModule.new()
	var game2 := make_game(false, {}, [mm2])
	var m2: Object = game2.call("service", Services.MONSTERS)
	var fake: FakeFire = game2.call("service", Services.FIRE)
	var id2 := str(m2.call("spawn", "monkey_ghost", Vector3(10, 0, 0)))
	game2.call("step", 1.0)
	var p2: Vector3 = m2.call("pos_of", id2)
	check(is_equal_approx(p2.x, 10.0 - 2.2), "1 秒走 2.2 米（朝诡火）")
	check(is_equal_approx(p2.y, 0.0), "地面诡物高度不变")

	print("=== 诡物：贴上诡火就抽燃料 ===")
	game2.call("step", 5.0)
	game2.call("step", 0.1)
	check(str(m2.call("state_of", id2)) == "attack", "贴上后状态 attack")
	check(fake.drained.size() > 0, "调用了 drain_fuel")

	print("=== 诡物：光圈灼烧致死并结算 ===")
	var killed: Array = []
	var kill_record := func(payload: Dictionary) -> void:
		killed.append(payload)
	bus().call("on", Events.MONSTER_KILLED, kill_record)
	var eco2: Object = game2.call("service", Services.ECONOMY)
	var g_before := float(eco2.call("get_guishi"))
	game2.call("step", 5.0)
	check(int(m2.call("count")) == 0, "烧死后移除")
	check(killed.size() == 1, "发出 monster.killed")
	check(str(killed[0]["kind"]) == "monkey_ghost", "事件带种类")
	check(is_equal_approx(float(killed[0]["guishi"]), 1.0), "事件带诡石收益")
	check(is_equal_approx(float(eco2.call("get_guishi")), g_before + 1.0), "击杀入账 1 诡石")

	print("=== 诡物：清场不算击杀 ===")
	var removed: Array = []
	var remove_record := func(payload: Dictionary) -> void:
		removed.append(str(payload.get("reason", "")))
	bus().call("on", Events.MONSTER_REMOVED, remove_record)
	m2.call("spawn", "monkey_ghost", Vector3(20, 0, 0))
	m2.call("spawn", "flesh_worm", Vector3(-20, 0, 0))
	check(int(m2.call("count")) == 2, "生成 2 只")
	var g2 := float(eco2.call("get_guishi"))
	m2.call("clear", "test")
	check(int(m2.call("count")) == 0, "清场后数量 0")
	check(removed.size() == 2, "每只都发出 monster.removed")
	check(removed.has("test"), "事件带原因")
	check(is_equal_approx(float(eco2.call("get_guishi")), g2), "清场不给诡石")

	print("=== 诡物：天亮撤退 ===")
	m2.call("spawn", "monkey_ghost", Vector3(20, 0, 0))
	m2.call("spawn", "flesh_worm", Vector3(-20, 0, 0))
	bus().call("emit", Events.PHASE_CHANGED, {"phase": Clock.PHASE_DAY, "day": 2})
	check(int(m2.call("count")) == 0, "天亮后全部撤退")
	check(removed.has("dawn"), "撤退原因是 dawn")

	print("=== 诡物：没有亮着的诡火时原地不动 ===")
	fake.alive = false
	var id5 := str(m2.call("spawn", "monkey_ghost", Vector3(20, 0, 0)))
	game2.call("step", 1.0)
	var p5: Vector3 = m2.call("pos_of", id5)
	check(is_equal_approx(p5.x, 20.0), "无目标时不动")
	check(str(m2.call("state_of", id5)) == "walk", "状态保持 walk")


func _test_monsters_fire_choice() -> void:
	print("=== 诡物：选最近的亮着的诡火 ===")
	var mm := MonstersModule.new()
	var game := make_game(true, {}, [mm])
	var fire: Object = game.call("service", "fire")
	bus().call("emit", Events.BUILDING_PLACED, {"id": "near", "defId": "fire", "pos": Vector3.ZERO, "level": 1})
	bus().call("emit", Events.BUILDING_PLACED, {"id": "far", "defId": "fire", "pos": Vector3(40, 0, 0), "level": 1})
	var m: Object = game.call("service", Services.MONSTERS)
	var id := str(m.call("spawn", "monkey_ghost", Vector3(30, 0, 0)))
	game.call("step", 0.1)
	var entry: Dictionary = mm.monsters[id]
	check(str(entry["targetFire"]) == "far", "选更近的诡火")

	fire.call("drain_fuel", "far", 999.0)
	check(not bool(fire.call("is_alive", "far")), "far 已熄灭")
	game.call("step", 0.1)
	entry = mm.monsters[id]
	check(str(entry["targetFire"]) == "near", "近的灭了改选另一座")


func _test_waves() -> void:
	print("=== 诡潮：入夜开波 ===")
	var mm := MonstersModule.new()
	var wm := WavesModule.new()
	var game := make_game(false, {}, [mm, wm])
	var waves: Object = game.call("service", Services.WAVES)
	var m: Object = game.call("service", Services.MONSTERS)
	check(waves != null, "waves 服务已注册")
	check(not bool(waves.call("is_active")), "初始没有波次")

	var started: Array = []
	var start_record := func(payload: Dictionary) -> void:
		started.append(payload)
	var ended: Array = []
	var end_record := func(payload: Dictionary) -> void:
		ended.append(payload)
	bus().call("on", Events.WAVE_STARTED, start_record)
	bus().call("on", Events.WAVE_ENDED, end_record)

	bus().call("emit", Events.NIGHT_STARTED, {"day": 1})
	check(bool(waves.call("is_active")), "入夜后开波")
	check(int(waves.call("current_wave")) == 1, "波次号 = 第 1 夜")
	check(int(waves.call("total_count")) == 3, "首夜 3 只（firstWaveCount）")
	check(int(waves.call("pending_count")) == 3, "待出 3")
	check(started.size() == 1, "发出 wave.started")
	check(int(started[0]["count"]) == 3, "事件带数量")

	print("=== 诡潮：按间隔放怪 ===")
	game.call("step", 0.1)
	check(int(waves.call("spawned_count")) == 1, "第一只立刻出")
	check(int(m.call("count")) == 1, "场上 1 只")
	check(int(waves.call("pending_count")) == 2, "待出 2")
	game.call("step", 4.0)
	check(int(waves.call("spawned_count")) == 2, "4 秒后出第二只")

	print("=== 诡潮：数量随天数递增并封顶 ===")
	bus().call("emit", Events.NIGHT_STARTED, {"day": 3})
	check(int(waves.call("total_count")) == 7, "第 3 夜 7 只（3 + 2×2）")
	bus().call("emit", Events.NIGHT_STARTED, {"day": 100})
	check(int(waves.call("total_count")) == 20, "封顶 maxCount 20")

	print("=== 诡潮：放完且死光提前收波 ===")
	bus().call("emit", Events.NIGHT_STARTED, {"day": 1})
	for i: int in 12:
		game.call("step", 1.0)
	m.call("clear", "test")
	game.call("step", 0.1)
	check(not bool(waves.call("is_active")), "放完且场上无怪时收波")
	check(ended.size() >= 1, "发出 wave.ended")
	check(bool(ended[ended.size() - 1]["survived"]), "诡火还亮着算 survived")

	print("=== 诡潮：离开永夜收波 ===")
	bus().call("emit", Events.NIGHT_STARTED, {"day": 2})
	check(bool(waves.call("is_active")), "重新开波")
	bus().call("emit", Events.PHASE_CHANGED, {"phase": Clock.PHASE_DAY, "day": 2})
	check(not bool(waves.call("is_active")), "天亮收波")
	check(int(waves.call("pending_count")) == 0, "收波后待出清零")

	print("=== 诡潮：没有亮着的诡火时放不出来 ===")
	var fake: FakeFire = game.call("service", Services.FIRE)
	fake.alive = false
	bus().call("emit", Events.NIGHT_STARTED, {"day": 1})
	game.call("step", 1.0)
	check(int(waves.call("spawned_count")) == 0, "诡火灭着时放不出怪")
	check(int(waves.call("pending_count")) == 3, "待出数量不变")
	check(bool(waves.call("is_active")), "波次仍在（等天亮）")
	bus().call("emit", Events.PHASE_CHANGED, {"phase": Clock.PHASE_DAY, "day": 2})
	check(not bool(waves.call("is_active")), "天亮收波")
	check(not bool(ended[ended.size() - 1]["survived"]), "诡火灭了算没撑过")
