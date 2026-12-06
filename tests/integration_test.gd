extends SceneTree
## 集成测试：验证"数据 → 模块 → 事件 → 表现"整条链路。
## 运行：godot --headless --path . --script res://tests/integration_test.gd
##
## 覆盖：数据完整性、模块协作、完整玩法循环（烧完 → 赚诡石 → 续命）、
## 资产清单与数据的一致性。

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


func make_game() -> Object:
	bus().call("reset")
	data().call("load_all")
	var game: Node = root.get_node("Game")
	game.call("shutdown")
	game.call("bind", bus(), data())
	game.call("init_runtime", 7)
	game.call("install", [FireModule.new(), DayNightModule.new(), EconomyModule.new()])
	return game


## 装上全部模块（含角色、诡物、诡潮）。老用例用 make_game()，
## 避免新模块的夜间行为改动已有断言。
func make_game_full() -> Object:
	bus().call("reset")
	data().call("load_all")
	var game: Node = root.get_node("Game")
	game.call("shutdown")
	game.call("bind", bus(), data())
	game.call("init_runtime", 7)
	game.call("install", [
		FireModule.new(),
		DayNightModule.new(),
		EconomyModule.new(),
		PlayerModule.new(),
		MonstersModule.new(),
		WavesModule.new(),
	])
	return game


func _initialize() -> void:
	_test_data()
	_test_assets()
	_test_playthrough()
	_test_survival_loop()
	_test_night_wave()
	_test_player_integration()

	print("")
	print("通过 %d 项，失败 %d 项" % [passes, fails])
	quit(1 if fails > 0 else 0)


func _test_data() -> void:
	print("=== 数据完整性 ===")
	data().call("load_all")
	var errors: Array = data().get("errors")
	check(errors.is_empty(), "数据校验无错误（%s）" % str(errors))

	var buildings: Dictionary = data().get("buildings")
	var monsters: Dictionary = data().get("monsters")
	var maps: Dictionary = data().get("maps")
	check(buildings.has("fire"), "有诡火")
	check(buildings.has("arrow_tower"), "有箭塔")
	check(monsters.has("monkey_ghost"), "有猴头鬼")
	check(monsters.has("flesh_worm"), "有肉虫诡")
	check(maps.has("site37"), "有地图 site37")

	print("=== 诡火等级曲线 ===")
	var fire_def: Dictionary = data().call("building", "fire")
	var levels: Array = fire_def.get("levels", [])
	check(levels.size() >= 2, "至少 2 级")
	var prev_radius := 0.0
	var prev_capacity := 0.0
	var monotonic := true
	for entry: Dictionary in levels:
		var stats: Dictionary = entry.get("stats", {})
		var r := float(stats.get("radius", 0.0))
		var c := float(stats.get("capacity", 0.0))
		if r <= prev_radius or c <= prev_capacity:
			monotonic = false
		prev_radius = r
		prev_capacity = c
	check(monotonic, "等级越高半径与容量越大")

	print("=== 地图 ===")
	var map_def: Dictionary = data().call("map", "site37")
	var rows: Array = map_def.get("rows", [])
	check(rows.size() > 0, "地图有行")
	var has_fire := false
	for row: Variant in rows:
		if str(row).contains("F"):
			has_fire = true
	check(has_fire, "地图里有诡火位置 F")
	var pos: Variant = SceneBuilder.find_cell(map_def, "F")
	check(pos != null, "能定位到 F 的世界坐标")

	print("=== 捕兽夹配置 ===")
	var eco: Dictionary = data().call("cfg", "economy")
	var trappable: Array = eco.get("trappable", [])
	check(trappable.has("monkey_ghost"), "猴头鬼可捕获")
	var monkey: Dictionary = data().call("monster", "monkey_ghost")
	check(float(monkey.get("guishi", 0.0)) > 0.0, "猴头鬼有诡石收益")


func _test_assets() -> void:
	print("=== 资产清单 ===")
	var manifest := ProxyFactory.manifest()
	check(not manifest.is_empty(), "清单非空")

	print("=== 数据引用的资产 ID 都在清单里 ===")
	var buildings: Dictionary = data().get("buildings")
	var missing: Array[String] = []
	for id: String in buildings.keys():
		var def: Dictionary = buildings[id]
		var asset_id := str(def.get("assetId", ""))
		if not asset_id.is_empty() and not ProxyFactory.has_asset(asset_id):
			missing.append(asset_id)
	var monsters: Dictionary = data().get("monsters")
	for id: String in monsters.keys():
		var def: Dictionary = monsters[id]
		var asset_id := str(def.get("assetId", ""))
		if not asset_id.is_empty() and not ProxyFactory.has_asset(asset_id):
			missing.append(asset_id)
	check(missing.is_empty(), "建筑与诡物的资产 ID 都存在（缺失：%s）" % str(missing))

	print("=== 地图图例的资产 ID 都在清单里 ===")
	var map_def: Dictionary = data().call("map", "site37")
	var legend: Dictionary = map_def.get("legend", {})
	var missing2: Array[String] = []
	for ch: String in legend.keys():
		var entry: Dictionary = legend[ch]
		var asset_id := str(entry.get("assetId", ""))
		if not asset_id.is_empty() and not ProxyFactory.has_asset(asset_id):
			missing2.append(asset_id)
	check(missing2.is_empty(), "图例资产 ID 都存在（缺失：%s）" % str(missing2))

	print("=== 规格字段齐全 ===")
	var bad: Array[String] = []
	for asset_id: String in manifest.keys():
		var spec := ProxyFactory.spec_of(asset_id)
		if not spec.has("size") or not spec.has("proxy") or not spec.has("color"):
			bad.append(asset_id)
	check(bad.is_empty(), "每个资产都有 size/proxy/color（缺：%s）" % str(bad))

	print("=== 占位体能生成 ===")
	var node := ProxyFactory.create("building_fire")
	check(node != null, "能生成诡火占位体")
	check(node.get_child_count() > 0, "占位体有网格子节点")
	var fallback := ProxyFactory.create("nonexistent_asset")
	check(fallback != null, "未知资产回退到灰方块")
	node.free()
	fallback.free()


func _test_playthrough() -> void:
	print("=== 完整流程：放置 → 消耗 → 熄灭 → 续命 ===")
	var game := make_game()
	var fire: Object = game.call("service", "fire")
	var eco: Object = game.call("service", "economy")

	bus().call("emit", Events.BUILDING_PLACED, {
		"id": "f1", "defId": "fire", "pos": Vector3.ZERO, "level": 1,
	})
	check(bool(fire.call("is_alive", "f1")), "放置后亮起")
	check(is_equal_approx(float(fire.call("radius_of", "f1")), 5.0), "半径 5")

	# 烧到熄灭：1 级容量 30，每秒烧 0.2 -> 需要 150 秒
	game.call("step", 160.0)
	check(not bool(fire.call("is_alive", "f1")), "燃料耗尽后熄灭")
	check(is_equal_approx(float(fire.call("radius_of", "f1")), 0.0), "熄灭后半径 0")

	# 赚诡石（模拟击杀）
	var before := float(eco.call("get_guishi"))
	bus().call("emit", Events.MONSTER_KILLED, {
		"id": "m1", "kind": "monkey_ghost", "pos": Vector3(10, 0, 0), "guishi": 1.0,
	})
	check(is_equal_approx(float(eco.call("get_guishi")), before + 1.0), "击杀得诡石")

	# 花诡石续命
	var spent := bool(eco.call("spend", 1.0))
	check(spent, "花 1 诡石成功")
	var added := float(fire.call("add_fuel", "f1", 10.0))
	check(is_equal_approx(added, 10.0), "加 10 燃料")
	check(bool(fire.call("is_alive", "f1")), "重新亮起")

	print("=== 事件链路：诡火熄灭被订阅者收到 ===")
	var game2 := make_game()
	var fire2: Object = game2.call("service", "fire")
	var extinguished: Array = []
	var record := func(payload: Dictionary) -> void:
		extinguished.append(str(payload.get("fireId", "")))
	bus().call("on", Events.FIRE_EXTINGUISHED, record)
	bus().call("emit", Events.BUILDING_PLACED, {
		"id": "f1", "defId": "fire", "pos": Vector3.ZERO, "level": 1,
	})
	game2.call("step", 160.0)
	check(extinguished.has("f1"), "订阅者收到 fire.extinguished")

	print("=== 昼夜驱动：夜晚不改变安全圈判定 ===")
	var game3 := make_game()
	var fire3: Object = game3.call("service", "fire")
	var clock: Clock = game3.get("clock")
	bus().call("emit", Events.BUILDING_PLACED, {
		"id": "f1", "defId": "fire", "pos": Vector3.ZERO, "level": 1,
	})
	clock.progress = 0.7
	check(clock.is_night(), "时钟处于夜晚")
	check(bool(fire3.call("is_safe", Vector3(2, 0, 0))), "夜里光圈内仍安全")
	check(not bool(fire3.call("is_safe", Vector3(20, 0, 0))), "夜里圈外不安全")


func _test_survival_loop() -> void:
	print("=== 生存闭环：抛夹赚诡石续命 ===")
	var game := make_game()
	var fire: Object = game.call("service", "fire")
	var eco: Object = game.call("service", "economy")

	bus().call("emit", Events.BUILDING_PLACED, {
		"id": "f1", "defId": "fire", "pos": Vector3.ZERO, "level": 1,
	})
	var start_guishi := float(eco.call("get_guishi"))
	var cost := 3.0
	var cycles := 0
	# 抛夹 3 次：每次花 3 赚 1，净亏 2 —— 验证"单靠捕兽夹入不敷出"这个数值事实
	for i: int in 3:
		var thrown := bool(eco.call("throw_trap", Vector3.ZERO, Vector3(7, 0, 0)))
		if not thrown:
			break
		game.call("step", 20.0)
		if str(eco.call("state")) != "sprung":
			break
		eco.call("reel")
		game.call("step", 2.0)
		if not bool(eco.call("finish")):
			break
		cycles += 1

	check(cycles == 3, "完成 3 次捕兽夹循环（实际 %d）" % cycles)
	var end_guishi := float(eco.call("get_guishi"))
	var net := end_guishi - start_guishi
	print("    起始 %.0f 诡石，结束 %.0f，净变化 %.0f" % [start_guishi, end_guishi, net])
	check(is_equal_approx(net, -6.0), "3 次循环净亏 6（每次 -3 +1）")
	check(int(eco.call("durability")) == 2, "耐久 5→2")

	print("=== 数值事实：捕兽夹单靠自身入不敷出 ===")
	# 猴头鬼 1 诡石，夹子造价 3 —— 捕兽夹不是赚钱手段，只是"以小博大"的机会。
	# 真正的收入要靠箭塔击杀和更高阶诡物。这条记录下来避免以后误调数值。
	var monkey: Dictionary = data().call("monster", "monkey_ghost")
	var reward := float(monkey.get("guishi", 0.0))
	check(reward < cost, "猴头鬼收益（%.0f）低于夹子造价（%.0f）" % [reward, cost])

	print("=== 诡火长期运行：烧完不会崩 ===")
	var game2 := make_game()
	var fire2: Object = game2.call("service", "fire")
	bus().call("emit", Events.BUILDING_PLACED, {
		"id": "f1", "defId": "fire", "pos": Vector3.ZERO, "level": 1,
	})
	var crashed := false
	for i: int in 160:
		game2.call("step", 1.0)
		if float(fire2.call("radius_of", "f1")) < 0.0:
			crashed = true
	check(not crashed, "连续推进 100 步无异常")
	check(not bool(fire2.call("is_alive", "f1")), "燃料早已烧尽")


func _test_night_wave() -> void:
	print("=== 诡潮：整夜流程（2 级诡火） ===")
	var game := make_game_full()
	var fire: Object = game.call("service", "fire")
	var eco: Object = game.call("service", "economy")
	var monsters: Object = game.call("service", Services.MONSTERS)
	var waves: Object = game.call("service", Services.WAVES)
	var clock: Clock = game.get("clock")

	bus().call("emit", Events.BUILDING_PLACED, {
		"id": "f1", "defId": "fire", "pos": Vector3.ZERO, "level": 2,
	})

	var killed: Array = []
	var kill_record := func(payload: Dictionary) -> void:
		killed.append(payload)
	bus().call("on", Events.MONSTER_KILLED, kill_record)
	var started: Array = []
	var start_record := func(payload: Dictionary) -> void:
		started.append(payload)
	bus().call("on", Events.WAVE_STARTED, start_record)
	var ended: Array = []
	var end_record := func(payload: Dictionary) -> void:
		ended.append(payload)
	bus().call("on", Events.WAVE_ENDED, end_record)

	var start_guishi := float(eco.call("get_guishi"))
	var saw_night := false
	var max_alive := 0
	# 推进 200 秒（跨过整夜），按 0.1 秒的固定步长
	for i: int in 2000:
		game.call("step", 0.1)
		if clock.is_night():
			saw_night = true
		max_alive = maxi(max_alive, int(monsters.call("count")))

	check(saw_night, "进入了永夜")
	check(started.size() >= 1, "入夜开了波")
	check(int(started[0]["wave"]) == 1, "第 1 夜")
	check(max_alive >= 1, "场上出现过诡物（最多 %d 只）" % max_alive)
	check(killed.size() >= 1, "有诡物被光圈烧死（%d 只）" % killed.size())
	var gained := float(eco.call("get_guishi")) - start_guishi
	check(gained > 0.0, "击杀带来诡石收入（+%.0f）" % gained)
	check(ended.size() >= 1, "波次结束")
	check(bool(ended[0]["survived"]), "诡火撑过了这一夜")
	check(int(monsters.call("count")) == 0, "天亮后场上无诡物")
	check(not bool(waves.call("is_active")), "波次已收")
	check(bool(fire.call("is_alive", "f1")), "2 级诡火整夜没烧完")

	print("=== 数值事实：诡潮是真正的收入来源 ===")
	# 捕兽夹入不敷出（造价 3 / 收益 1），诡潮击杀才是正收入。
	# 这条和"捕兽夹净亏"一起锁定经济结构，避免以后误调数值。
	var net := float(eco.call("get_guishi")) - start_guishi
	check(net > 0.0, "一夜诡潮净赚 %.0f 诡石" % net)


func _test_player_integration() -> void:
	print("=== 角色：移动与安全判定接入真实诡火 ===")
	var game := make_game_full()
	var fire: Object = game.call("service", "fire")
	var player: Object = game.call("service", Services.PLAYER)
	check(player != null, "player 服务已注册")

	bus().call("emit", Events.BUILDING_PLACED, {
		"id": "f1", "defId": "fire", "pos": Vector3.ZERO, "level": 1,
	})
	player.call("place", Vector3(2, 0, 0))
	check(bool(player.call("is_safe")), "站在火旁算安全")

	player.call("move_to", Vector3(3, 0, 0))
	game.call("step", 1.0)
	var p: Vector3 = player.call("position")
	check(is_equal_approx(p.x, 3.0), "角色走到目标点")

	print("=== 角色：走出光圈就不安全 ===")
	player.call("move_to", Vector3(20, 0, 0))
	game.call("step", 10.0)
	check(not bool(player.call("is_safe")), "走出光圈后不安全")
	var outside: Vector3 = player.call("position")
	check(is_equal_approx(outside.x, 20.0), "走到了圈外目标点")

	print("=== 角色：圈外不能抛夹，回到圈内可以 ===")
	var eco: Object = game.call("service", "economy")
	check(not bool(eco.call("throw_trap", outside, Vector3(27, 0, 0))), "人在圈外不能抛夹")
	player.call("place", Vector3(2, 0, 0))
	check(bool(eco.call("throw_trap", Vector3(2, 0, 0), Vector3(8, 0, 0))), "回到圈内可以抛夹")

# 主场景本身不在这里测：`_initialize` 阶段场景树还没激活，
# 主场景的 `_ready` 拿不到 `/root/Bus`。改由 `tests/main_smoke.tscn` 在真实场景树里跑。
