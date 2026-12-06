extends "res://tests/testkit.gd"
## 核心层自测（总控维护）。
##
## 注意：`--script` 模式下 autoload 的全局名（Bus/Data）在**编译期**不可见，
## 必须用 `bus()` / `data()` 运行时取节点。正式运行时（走场景）可以直接用全局名。

func _run() -> void:
	_test_clock()
	_test_clock_boundaries()
	_test_rng_determinism()
	_test_rng_range()
	_test_bus_basic()
	_test_bus_dedup()
	_test_bus_self_off()
	_test_registries()
	_test_contract()
	_test_data_loading()
	_test_data_json_numbers()
	_test_data_missing()
	_test_savegame_codec()
	_test_savegame_roundtrip()


func _test_clock() -> void:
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

	print("=== 时钟：倒计时与时刻 ===")
	clock.progress = 0.3
	check(clock.seconds_until_night() > 0.0, "白天能算出距离入夜的秒数")
	check(is_equal_approx(clock.hour(), 7.2), "hour() 把进度换算成小时")


func _test_clock_boundaries() -> void:
	print("=== 时钟：分界点 ===")
	var clock := Clock.new({"dayLength": 100.0, "duskStart": 0.5, "nightStart": 0.6, "dawnStart": 0.95})
	clock.progress = 0.3
	check(clock.phase() == Clock.PHASE_DAY, "0.3 是白天")
	clock.progress = 0.55
	check(clock.phase() == Clock.PHASE_DUSK, "0.55 是黄昏")
	clock.progress = 0.7
	check(clock.phase() == Clock.PHASE_NIGHT, "0.7 是夜晚")
	clock.progress = 0.98
	check(clock.phase() == Clock.PHASE_DAY, "0.98 黎明后算白天")
	check(clock.is_night() == false, "is_night 与 phase 一致")

	print("=== 时钟：dayLength 为 0 不推进 ===")
	var zero := Clock.new({"dayLength": 0.0})
	check(not zero.advance(10.0), "dayLength 为 0 时不跨天")
	check(is_equal_approx(zero.progress, 0.0), "进度不变")


func _test_rng_determinism() -> void:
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

	print("=== 随机数：重新播种 ===")
	var d := Rng.new(1)
	d.reseed(42)
	var e := Rng.new(42)
	check(is_equal_approx(d.next(), e.next()), "reseed 后与同种子新实例一致")


func _test_rng_range() -> void:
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
	check(r.chance(1.0), "chance(1.0) 必中")
	check(not r.chance(0.0), "chance(0.0) 必不中")


func _test_bus_basic() -> void:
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

	print("=== 事件总线：统计与查询 ===")
	var counts: Dictionary = bus().get("emit_counts")
	check(int(counts.get("test.event", 0)) == 3, "emit_counts 统计发布次数（含取消订阅后的）")
	check(int(bus().call("handler_count", "test.event")) == 0, "取消后订阅者为 0")


func _test_bus_dedup() -> void:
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

	print("=== 事件总线：订阅者列表 ===")
	var events: Array = bus().call("subscribed_events")
	check(events.has("dup"), "subscribed_events 含已订阅的事件")


func _test_bus_self_off() -> void:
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


func _test_registries() -> void:
	print("=== 事件登记表 ===")
	check(Events.is_known(Events.MONSTER_KILLED), "已登记的事件可识别")
	check(not Events.is_known("not.registered"), "未登记的事件被拒绝")
	check(Events.fields_of(Events.MONSTER_KILLED).has("guishi"), "monster.killed 要求 guishi 字段")
	check(Events.fields_of(Events.TRAP_SPRUNG).has("monsterKind"), "trap.sprung 要求 monsterKind 字段")
	check(Events.is_known(Events.MONSTER_REMOVED), "monster.removed 已登记")
	check(Events.fields_of("not.registered").is_empty(), "未登记的事件没有字段要求")

	print("=== 服务登记表 ===")
	check(Services.is_known(Services.FIRE), "fire 服务已登记")
	check(Services.is_known(Services.PLAYER), "player 服务已登记")
	check(not Services.is_known("nonexistent"), "未登记的服务被拒绝")
	check(Services.ALL.has(Services.WAVES), "ALL 含 waves")


func _test_contract() -> void:
	print("=== 契约版本 ===")
	check(Contract.is_compatible("1.2"), "同版本兼容")
	check(Contract.is_compatible("1.0"), "低次版本兼容")
	check(Contract.is_compatible("^1.2"), "带 ^ 前缀也能解析")
	check(Contract.is_compatible("1.2.0"), "三段版本号能解析")
	check(not Contract.is_compatible("2.0"), "主版本不同不兼容")
	var next_minor := "1.%d" % [int(Contract.MINOR) + 1]
	check(not Contract.is_compatible(next_minor), "要求更高次版本（%s）不兼容" % next_minor)
	check(not Contract.is_compatible(""), "空串不兼容")
	check(not Contract.is_compatible("abc"), "非法版本号不兼容")


func _test_data_loading() -> void:
	print("=== 数据加载 ===")
	data().call("load_all")
	check(data().get("errors").is_empty(), "数据校验无错误（%s）" % str(data().get("errors")))
	check(data().get("buildings").has("fire"), "加载到诡火建筑")
	check(data().get("monsters").has("monkey_ghost"), "加载到猴头鬼")
	check(data().get("maps").has("site37"), "加载到地图")
	check(data().get("config").has("economy"), "加载到经济配置")
	check(data().get("config").has("waves"), "加载到波次配置")
	check(data().get("config").has("combat"), "加载到战斗配置")

	print("=== 数据：id 列表 ===")
	var ids: Array = data().call("ids_of", "monsters")
	check(ids.has("monkey_ghost"), "ids_of 返回诡物 id")
	check(data().call("ids_of", "nonexistent").is_empty(), "未知类别返回空")


func _test_data_json_numbers() -> void:
	print("=== 数据：JSON 数字是 float ===")
	data().call("load_all")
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


func _test_data_missing() -> void:
	print("=== 数据：缺失时返回空字典 ===")
	data().call("load_all")
	check(data().call("building", "nonexistent").is_empty(), "缺失建筑返回空")
	check(data().call("monster", "nonexistent").is_empty(), "缺失诡物返回空")
	check(data().call("map", "nonexistent").is_empty(), "缺失地图返回空")
	check(data().call("item", "nonexistent").is_empty(), "缺失物品返回空")
	check(data().call("cfg", "nonexistent").is_empty(), "缺失配置返回空")


func _test_savegame_codec() -> void:
	print("=== 存档：Vector 编解码 ===")
	var v3 := Vector3(1.5, -2.0, 3.25)
	var enc: Variant = SaveGame.encode(v3)
	check(enc is Dictionary, "Vector3 编码成字典")
	var dec: Variant = SaveGame.decode(enc)
	check(dec is Vector3, "解码回 Vector3")
	check((dec as Vector3).is_equal_approx(v3), "Vector3 值不变")
	var v2 := Vector2(0.5, -1.25)
	var dec2: Variant = SaveGame.decode(SaveGame.encode(v2))
	check(dec2 is Vector2 and (dec2 as Vector2).is_equal_approx(v2), "Vector2 值不变")
	var nested: Dictionary = {"a": [v3, v2, 7], "b": {"c": true}}
	var back: Dictionary = SaveGame.decode(SaveGame.encode(nested))
	check(back.size() == 2, "嵌套结构保留")
	check((back["a"] as Array)[0] is Vector3, "嵌套里的 Vector3 保留")


func _test_savegame_roundtrip() -> void:
	print("=== 存档：整局快照往返 ===")
	var eco := EconomyModule.new()
	var player := PlayerModule.new()
	var fire := FakeFire.new()
	fire.add_fire("fire_main", Vector3.ZERO, 6.0)
	var game := make_game([eco, player], {"fire": fire}, 42)
	game.init_runtime(42)

	var eco_svc: Object = game.call("service", Services.ECONOMY)
	eco_svc.call("add", 25.0)
	var player_svc: Object = game.call("service", Services.PLAYER)
	player_svc.call("place", Vector3(3, 0, -2))
	game.call("step", 0.5)
	var progress_before := float(game.clock.progress)
	var rng_before: String = str(game.rng.save_state()["state"])

	var text := str(game.call("save_json"))
	check(not text.is_empty(), "存档 JSON 非空")
	var parsed: Dictionary = JSON.parse_string(text)
	check(parsed.has("version") and parsed.has("state"), "JSON 有版本与状态")

	# 改动运行时状态
	eco_svc.call("spend", 10.0)
	player_svc.call("place", Vector3(-9, 0, 4))
	game.clock.progress = 0.01
	game.rng.reseed(999)

	check(bool(game.call("load_json", text)), "读档成功")
	check(is_equal_approx(float(eco_svc.call("get_guishi")), 35.0), "诡石恢复到存档时数值")
	check((player_svc.call("position") as Vector3).is_equal_approx(Vector3(3, 0, -2)), "角色位置恢复")
	check(is_equal_approx(float(game.clock.progress), progress_before), "时钟进度恢复")
	check(str(game.rng.save_state()["state"]) == rng_before, "随机数状态恢复")

	check(not bool(game.call("load_json", "not json")), "坏档返回 false")
