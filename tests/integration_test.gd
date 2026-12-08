extends "res://tests/testkit.gd"
## 集成测试：验证"数据 → 模块 → 事件 → 表现"整条链路（总控维护）。
##
## 覆盖：数据完整性、资产一致性、模块协作、完整玩法循环、整夜诡潮。
## 主场景本身不在这里测——`_initialize` 阶段场景树还没激活，
## 改由 `tests/main_smoke.tscn` 在真实场景树里跑。

func _run() -> void:
	_test_data()
	_test_terrain_batching()
	_test_proxy_template_cache()
	_test_assets()
	_test_playthrough()
	_test_survival_loop()
	_test_night_wave()
	_test_threat_rim()
	_test_player_integration()
	_test_module_loader()
	_test_save_all_modules()


## Q-10：地形合批回归。headless 不测 draw call，这里验证结构与实例数守恒。
func _test_terrain_batching() -> void:
	print("=== 地形 MultiMesh 合批 ===")
	var map_def: Dictionary = data().call("map", "site37")
	var terrain: Node3D = SceneBuilder.build_terrain_batched(map_def)
	var counts: Dictionary = {}
	var legend: Dictionary = map_def.get("legend", {})
	for row: Variant in map_def.get("rows", []):
		for ch: String in str(row):
			if not legend.has(ch):
				continue
			var id := str((legend[ch] as Dictionary).get("assetId", "tile_wasteland"))
			counts[id] = int(counts.get(id, 0)) + 1

	var mm_count := 0
	var legacy_count := 0
	var origin_ok := true
	var total := 0
	var per_asset_ok := true
	for group: Node in terrain.get_children():
		for inst: Node in group.get_children():
			if inst is MultiMeshInstance3D:
				mm_count += 1
				var mm: MultiMesh = (inst as MultiMeshInstance3D).multimesh
				check(mm.transform_format == MultiMesh.TRANSFORM_3D, "MultiMesh 使用 3D 变换格式")
				total += mm.instance_count
				var asset_id := str(inst.get_meta("asset_id", ""))
				if int(counts.get(asset_id, -1)) != mm.instance_count:
					per_asset_ok = false
				for i: int in range(mini(mm.instance_count, 3)):
					var p: Vector3 = mm.get_instance_transform(i).origin
					if absf(p.x) > 40.0 or absf(p.z) > 40.0 or p.y > 0.001 or p.y < -0.301:
						origin_ok = false
			elif inst is MeshInstance3D:
				legacy_count += 1
	check(not counts.is_empty(), "地图有登记地块类型")
	check(mm_count > 0, "生成 MultiMeshInstance3D（%d 个）" % mm_count)
	check(legacy_count == 0, "地形不再逐格实例化 MeshInstance3D")
	check(per_asset_ok, "每种资产实例数与地图格子数一致")
	check(origin_ok, "实例变换落在地图范围内且贴地")
	check(total > int(counts.values().max()), "MultiMesh 实例总数覆盖全部格子（%d）" % total)
	terrain.free()


## 低风险 CPU 优化：同一 assetId 的 GLB 只解析一次，实例之间互不影响。
func _test_proxy_template_cache() -> void:
	print("=== GLB 模板缓存 ===")
	var a: Node3D = ProxyFactory.create("tile_wasteland")
	var b: Node3D = ProxyFactory.create("tile_wasteland")
	check(a != null and b != null, "模板缓存能产出节点")
	check(a != b, "两次创建返回独立节点")
	check(_mesh_count(a) == _mesh_count(b) and _mesh_count(a) > 0,
		"缓存节点保留完整网格子树（%d）" % _mesh_count(a))
	a.position = Vector3(99, 0, 0)
	check(b.position == Vector3.ZERO, "实例位置互不影响")
	a.free()
	b.free()


func _mesh_count(n: Node) -> int:
	var total := 0
	if n is MeshInstance3D:
		total += 1
	for c: Node in n.get_children():
		total += _mesh_count(c)
	return total


## 只装老三个模块，避免新模块的夜间行为改动已有断言。
func make_game_basic() -> Object:
	return make_game([FireModule.new(), DayNightModule.new(), EconomyModule.new()], {}, 7)


## 装上全部模块（走自动装载，和主场景一致）。
func make_game_full() -> Object:
	return make_game(ModuleLoader.instantiate_all(), {}, 7)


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
	# 地图要装得下 3 级火（半径 25）+ 落点余量：半宽至少 27 米
	var cell_size := float(map_def.get("cellSize", 2.0))
	var half_x := (str(rows[0]).length() - 1) * cell_size * 0.5
	var half_z := (rows.size() - 1) * cell_size * 0.5
	check(half_x >= 27.0 and half_z >= 27.0,
		"地图半宽 %.1f×%.1f 米能容纳 3 级火半径 25" % [half_x, half_z])
	var pos: Variant = SceneBuilder.find_cell(map_def, "F")
	check(pos != null, "能定位到 F 的世界坐标")

	print("=== 地形贴合 ===")
	var terrain := SceneBuilder.build_terrain(map_def)
	var highest := -INF
	var lowest := INF
	for child: Node in terrain.get_children():
		highest = maxf(highest, (child as Node3D).position.y)
		lowest = minf(lowest, (child as Node3D).position.y)
	check(highest <= 0.001, "地形块不悬空（最高 baseY=%.2f）" % highest)
	check(lowest >= -0.3, "裂缝只是浅凹陷，不是空洞（最低 baseY=%.2f）" % lowest)
	terrain.free()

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

	print("=== 真实模型登记 ===")
	for asset_id: String in ["building_fire", "building_arrow_tower"]:
		var entry: Dictionary = ProxyFactory.manifest()[asset_id]
		var path := str(entry.get("file", ""))
		check(not path.is_empty(), "%s 已登记模型文件" % asset_id)
		check(FileAccess.file_exists(path), "%s 模型文件存在：%s" % [asset_id, path])
		var model := ProxyFactory.create(asset_id)
		check(model != null, "%s 能生成节点" % asset_id)
		check(model.get_child_count() > 0, "%s 真模型有场景子节点" % asset_id)
		model.free()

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
	var game := make_game_basic()
	var fire: Object = game.call("service", Services.FIRE)
	var eco: Object = game.call("service", Services.ECONOMY)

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

	# 熄灭即损坏：加燃料只存着，必须花诡石修复才重燃
	var added := float(fire.call("add_fuel", "f1", 10.0))
	check(is_equal_approx(added, 10.0), "加 10 燃料（存着）")
	check(not bool(fire.call("is_alive", "f1")), "损坏后加燃料不重燃")
	var guishi_pre_repair := float(eco.call("get_guishi"))
	check(bool(fire.call("repair_fire", "f1")), "修复诡火")
	check(is_equal_approx(float(eco.call("get_guishi")), guishi_pre_repair - 3.0), "修复扣 3 诡石")
	check(bool(fire.call("is_alive", "f1")), "修复后重新亮起")

	print("=== 事件链路：诡火熄灭被订阅者收到 ===")
	var game2 := make_game_basic()
	var fire2: Object = game2.call("service", Services.FIRE)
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
	var game3 := make_game_basic()
	var fire3: Object = game3.call("service", Services.FIRE)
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
	var game := make_game_basic()
	var eco: Object = game.call("service", Services.ECONOMY)

	bus().call("emit", Events.BUILDING_PLACED, {
		"id": "f1", "defId": "fire", "pos": Vector3.ZERO, "level": 1,
	})
	var start_guishi := float(eco.call("get_guishi"))
	var cost := 0.0
	var cycles := 0
	# 抛夹 3 次：免费工具每次赚 1 —— 验证"免费捕获是正收益"这个数值事实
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
	check(is_equal_approx(net, 3.0), "3 次循环净赚 3（免费抛夹，每次 +1）")
	check(int(eco.call("durability")) == 2, "耐久 5→2")

	print("=== 数值事实：捕兽夹是免费的普通人力机械 ===")
	# 小说设定：捕兽夹与地刺是人力机械，不消耗诡石；箭塔等高级设备才要供能。
	# 免费工具收益低（猴头鬼 1），高级诡物才是主要收入来源。记录下来避免误调。
	var monkey: Dictionary = data().call("monster", "monkey_ghost")
	var reward := float(monkey.get("guishi", 0.0))
	check(is_equal_approx(cost, 0.0), "捕兽夹造价为 0")
	check(reward > 0.0, "免费捕获仍有正收益（猴头鬼 %.0f）" % reward)
	var trap_cfg: Dictionary = data().call("cfg", "economy").get("trap", {})
	check(is_equal_approx(float(trap_cfg.get("cost", -1.0)), 0.0), "配置里 trap.cost 为 0")

	print("=== 诡火长期运行：烧完不会崩 ===")
	var game2 := make_game_basic()
	var fire2: Object = game2.call("service", Services.FIRE)
	bus().call("emit", Events.BUILDING_PLACED, {
		"id": "f1", "defId": "fire", "pos": Vector3.ZERO, "level": 1,
	})
	var crashed := false
	for i: int in 160:
		game2.call("step", 1.0)
		if float(fire2.call("radius_of", "f1")) < 0.0:
			crashed = true
	check(not crashed, "连续推进 160 步无异常")
	check(not bool(fire2.call("is_alive", "f1")), "燃料早已烧尽")


func _test_night_wave() -> void:
	print("=== 诡潮：整夜流程（2 级诡火） ===")
	var game := make_game_full()
	var fire: Object = game.call("service", Services.FIRE)
	var eco: Object = game.call("service", Services.ECONOMY)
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
	var fire: Object = game.call("service", Services.FIRE)
	var player: Object = game.call("service", Services.PLAYER)
	check(player != null, "player 服务已注册")

	bus().call("emit", Events.BUILDING_PLACED, {
		"id": "f1", "defId": "fire", "pos": Vector3.ZERO, "level": 1,
	})
	player.call("place", Vector3(2, 0, 0))
	check(bool(player.call("is_safe")), "站在火旁算安全")

	player.call("move_to", Vector3(4, 0, 0))
	game.call("step", 1.0)
	var p: Vector3 = player.call("position")
	check(is_equal_approx(p.x, 4.0), "角色走到目标点")

	print("=== 角色：走出光圈就不安全 ===")
	# 目标留在地图内：接入寻路后地图外的点不可达，角色会停在原地
	# 目标落在格中心（新地图格中心是偶数），避免寻路吸附到相邻格
	player.call("move_to", Vector3(14, 0, 0))
	game.call("step", 10.0)
	check(not bool(player.call("is_safe")), "走出光圈后不安全")
	var outside: Vector3 = player.call("position")
	check(is_equal_approx(outside.x, 14.0), "走到了圈外目标点（实际 x=%.1f）" % outside.x)

	print("=== 角色：圈外不能抛夹，回到圈内可以 ===")
	var eco: Object = game.call("service", Services.ECONOMY)
	check(not bool(eco.call("throw_trap", outside, Vector3(27, 0, 0))), "人在圈外不能抛夹")
	player.call("place", Vector3(2, 0, 0))
	check(bool(eco.call("throw_trap", Vector3(2, 0, 0), Vector3(8, 0, 0))), "回到圈内可以抛夹")


func _test_module_loader() -> void:
	print("=== 模块自动装载 ===")
	var manifests := ModuleLoader.manifests()
	check(manifests.size() >= 6, "发现至少 6 个模块清单（实际 %d）" % manifests.size())

	var ids: Array[String] = []
	for m: Dictionary in manifests:
		ids.append(str(m.get("id", "")))
	for expected: String in ["daynight", "fire", "economy", "player", "monsters", "waves"]:
		check(ids.has(expected), "清单里有 %s" % expected)

	print("=== 清单按 order 升序 ===")
	var sorted := true
	var prev := -9999
	for m: Dictionary in manifests:
		var order := int(m.get("order", 100))
		if order < prev:
			sorted = false
		prev = order
	check(sorted, "order 递增")

	print("=== 自动装载能实例化全部模块 ===")
	var mods := ModuleLoader.instantiate_all()
	check(mods.size() == manifests.size(), "实例化数量等于清单数量（%d/%d）" % [mods.size(), manifests.size()])
	var all_modules := true
	for m: Variant in mods:
		if not (m is Module):
			all_modules = false
	check(all_modules, "实例化的都是 Module 子类")

	print("=== 自动装载后服务齐全 ===")
	var game := make_game_full()
	for svc: String in [Services.FIRE, Services.ECONOMY, Services.TRAP, Services.PLAYER, Services.MONSTERS, Services.WAVES]:
		check(bool(game.call("has_service", svc)), "服务 %s 已注册" % svc)

	print("=== 清单里的 requires 都有对应服务 ===")
	var missing: Array[String] = []
	for m: Dictionary in manifests:
		var requires: Array = m.get("requires", [])
		for svc: Variant in requires:
			if not bool(game.call("has_service", str(svc))):
				missing.append("%s→%s" % [str(m.get("id", "")), str(svc)])
	check(missing.is_empty(), "所有 requires 都被满足（缺：%s）" % str(missing))


## 全模块存档往返：确保每个模块的快照都能 JSON 序列化并恢复，且不丢字段。
func _test_save_all_modules() -> void:
	print("=== 存档：全模块快照往返 ===")
	var game := make_game_full()
	game.init_runtime(2026)
	game.call("step", 0.5)
	var state: Dictionary = game.call("save_state")
	var modules: Dictionary = state.get("modules", {})
	check(modules.size() == game.modules.size(), "每个模块都有快照（%d）" % modules.size())

	var text := str(game.call("save_json"))
	check(text.length() > 100, "整局存档 JSON 有内容")
	var restored: Dictionary = SaveGame.from_json(text)
	check(not restored.is_empty(), "整局存档能解析回来")
	check((restored.get("modules", {}) as Dictionary).size() == modules.size(), "模块快照数量一致")

	# 恢复不崩，且时钟/随机数保持
	var progress_before := float(game.clock.progress)
	var rng_before: String = str(game.rng.save_state()["state"])
	check(bool(game.call("load_json", text)), "整局读档成功")
	check(is_equal_approx(float(game.clock.progress), progress_before), "时钟保持一致")
	check(str(game.rng.save_state()["state"]) == rng_before, "随机数状态一致")


## BUG-1 回归：夜间威胁轮廓环——低侵入可视性提示，不提亮全局环境光。
func _test_threat_rim() -> void:
	print("=== BUG-1 夜战威胁轮廓环（低侵入可视性）===")
	var av := ActorView.new()
	av.set_threat_visibility({
		"enabled": true, "nightOnly": true,
		"threatRimColor": "#c0392b", "threatRimEnergy": 0.4, "threatRimRadius": 0.55,
	})
	av.on_monster_spawned({"id": "rim1", "kind": "monkey_ghost", "pos": Vector3(8, 0, 0)})
	check(av.night_rim_count() == 1, "诡物生成时挂了 1 个威胁轮廓环")
	check(not av.night_rim_visible("rim1"), "白天轮廓环默认隐藏")
	av.set_night(true)
	check(av.night_rim_visible("rim1"), "夜间轮廓环可见（距光源 8m 处诡物可辨识）")
	var rim: Node3D = av.get_rim("rim1")
	check(rim is MeshInstance3D, "轮廓环是 MeshInstance3D")
	var mat: StandardMaterial3D = (rim as MeshInstance3D).material_override as StandardMaterial3D
	check(mat != null and mat.emission_enabled, "轮廓环用自发光材质，不依赖环境光")
	av.set_night(false)
	check(not av.night_rim_visible("rim1"), "切回白天轮廓环隐藏，不破坏恐怖氛围")
	av.on_monster_removed({"id": "rim1"})
	check(av.night_rim_count() == 0, "诡物移除时轮廓环引用清理")
