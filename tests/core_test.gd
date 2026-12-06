extends SceneTree
## 核心层自测。
## 运行：godot --headless --path . --script res://tests/core_test.gd
##
## 注意：`--script` 模式下 autoload 的全局名（Bus/Data）在**编译期**不可见，
## 必须用 `bus()` / `data()` 运行时取节点。正式运行时（走场景）可以直接用全局名。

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


func _initialize() -> void:
	print("=== 时钟 ===")
	var clock := Clock.new({"dayLength": 100.0, "duskStart": 0.5, "nightStart": 0.6, "dawnStart": 0.95})
	check(clock.day == 1, "初始是第 1 天")
	check(clock.phase() == Clock.PHASE_DAY, "初始是白天")
	check(is_equal_approx(clock.progress, 0.0), "初始进度为 0")

	var wrapped := clock.advance(60.0)
	check(not wrapped, "推进 60 秒不跨天")
	check(is_equal_approx(clock.progress, 0.6), "进度 0.6")
	check(clock.phase() == Clock.PHASE_NIGHT, "0.6 进入夜晚")

	clock.advance(40.0)
	check(clock.day == 2, "推进到第 2 天")
	check(is_equal_approx(clock.progress, 0.0), "跨天后进度归零")

	print("=== 时钟：分界点 ===")
	clock.progress = 0.3
	check(clock.phase() == Clock.PHASE_DAY, "0.3 是白天")
	clock.progress = 0.55
	check(clock.phase() == Clock.PHASE_DUSK, "0.55 是黄昏")
	clock.progress = 0.7
	check(clock.phase() == Clock.PHASE_NIGHT, "0.7 是夜晚")
	clock.progress = 0.98
	check(clock.phase() == Clock.PHASE_DAY, "0.98 黎明后算白天")
	check(clock.is_night() == false, "is_night 与 phase 一致")

	print("=== 随机数确定性 ===")
	var a := Rng.new(42)
	var b := Rng.new(42)
	var same := true
	for i: int in 20:
		if not is_equal_approx(a.next(), b.next()):
			same = false
	check(same, "同种子产生相同序列")

	var c := Rng.new(43)
	var differs := false
	for i: int in 20:
		if not is_equal_approx(a.next(), c.next()):
			differs = true
	check(differs, "不同种子产生不同序列")

	print("=== 随机数边界 ===")
	var r := Rng.new(7)
	var in_range := true
	for i: int in 100:
		var v := r.range_f(2.0, 5.0)
		if v < 2.0 or v > 5.0:
			in_range = false
	check(in_range, "range_f 落在区间内")

	var int_ok := true
	for i: int in 100:
		var v := r.range_i(1, 8)
		if v < 1 or v > 8:
			int_ok = false
	check(int_ok, "range_i 落在闭区间内")

	check(r.pick([]) == null, "pick 空数组返回 null")
	check(r.pick([1, 2, 3]) != null, "pick 非空数组返回元素")

	print("=== 事件总线 ===")
	bus().call("reset")
	var received: Array = []
	var handler := func(payload: Dictionary) -> void:
		received.append(payload)
	bus().call("on", "test.event", handler)
	bus().call("emit", "test.event", {"v": 1})
	check(received.size() == 1, "订阅后收到一次")
	check(int(received[0]["v"]) == 1, "载荷正确传递")

	bus().call("emit", "test.event", {"v": 2})
	check(received.size() == 2, "再次发布也收到")

	bus().call("off", "test.event", handler)
	bus().call("emit", "test.event", {"v": 3})
	check(received.size() == 2, "取消订阅后不再收到")

	print("=== 事件总线：重复订阅 ===")
	# 注意：GDScript 的 lambda 按**值**捕获局部变量，回调里改局部变量不会影响外部。
	# 要在回调里累积状态，必须用数组/字典（引用类型）或成员变量。
	bus().call("reset")
	var counter: Array = [0]
	var h := func(_p: Dictionary) -> void:
		counter[0] += 1
	bus().call("on", "dup", h)
	bus().call("on", "dup", h)
	check(int(bus().call("handler_count", "dup")) == 1, "重复订阅只保留一份")
	bus().call("emit", "dup")
	check(int(counter[0]) == 1, "同一 handler 重复订阅只触发一次")

	print("=== 事件总线：回调里取消订阅 ===")
	# 注意：lambda 里直接引用自己（`var self_off: Callable` 再在回调里用它）
	# 拿到的是初始空值，off 的不是同一个 Callable。
	# 要在回调里取消自己，得用数组/字典间接持有引用。
	bus().call("reset")
	var n: Array = [0]
	var holder: Array = []
	var self_off := func(_p: Dictionary) -> void:
		n[0] += 1
		bus().call("off", "selfoff", holder[0])
	holder.append(self_off)
	bus().call("on", "selfoff", self_off)
	bus().call("emit", "selfoff")
	bus().call("emit", "selfoff")
	check(int(n[0]) == 1, "回调里取消订阅不会破坏遍历")

	print("=== 事件登记表 ===")
	check(Events.is_known(Events.MONSTER_KILLED), "已登记的事件可识别")
	check(not Events.is_known("not.registered"), "未登记的事件被拒绝")
	check(Events.fields_of(Events.MONSTER_KILLED).has("guishi"), "monster.killed 要求 guishi 字段")
	check(Events.is_known(Events.TRAP_SPRUNG), "捕兽夹事件已登记")

	print("=== 服务登记表 ===")
	check(Services.is_known(Services.FIRE), "fire 服务已登记")
	check(not Services.is_known("nonexistent"), "未登记的服务被拒绝")

	print("=== 数据加载 ===")
	data().call("load_all")
	check(data().get("errors").is_empty(), "数据校验无错误（%s）" % str(data().get("errors")))
	check(data().get("buildings").has("fire"), "加载到诡火建筑")
	check(data().get("monsters").has("monkey_ghost"), "加载到猴头鬼")
	check(data().get("maps").has("site37"), "加载到地图")

	print("=== 数据：JSON 数字是 float ===")
	var fire: Dictionary = data().call("building", "fire")
	var levels: Array = fire.get("levels", [])
	check(levels.size() >= 1, "诡火有等级数据")
	var lv1: Dictionary = levels[0]
	var stats: Dictionary = lv1.get("stats", {})
	check(typeof(stats.get("radius")) == TYPE_FLOAT, "JSON 整数解析为 float")
	check(is_equal_approx(float(stats.get("radius", 0.0)), 5.0), "1 级半径为 5")

	print("=== 数据：按等级取属性 ===")
	check(is_equal_approx(float(data().call("building_stats", "fire", 1).get("radius", 0.0)), 5.0), "取 1 级半径")
	check(is_equal_approx(float(data().call("building_stats", "fire", 2).get("radius", 0.0)), 10.0), "取 2 级半径")
	check(data().call("building_stats", "fire", 99).is_empty(), "不存在的等级返回空")
	check(data().call("building_stats", "nonexistent", 1).is_empty(), "不存在的建筑返回空")

	print("=== 数据：缺失时返回空字典 ===")
	check(data().call("building", "nonexistent").is_empty(), "缺失建筑返回空")
	check(data().call("monster", "nonexistent").is_empty(), "缺失诡物返回空")
	check(data().call("cfg", "nonexistent").is_empty(), "缺失配置返回空")

	print("")
	print("通过 %d 项，失败 %d 项" % [passes, fails])
	quit(1 if fails > 0 else 0)
