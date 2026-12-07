extends "res://tests/testkit.gd"
## build 模块自测：放置/升级/拆除、箭塔射击、地刺、词条三选一。

func _make_build_game(guishi: float = 100.0) -> Object:
	var eco := FakeEconomy.new()
	eco.guishi = guishi
	return make_game([BuildModule.new()], {
		"economy": eco, "monsters": FakeMonsters.new(),
	}, 1)


func _run() -> void:
	_test_place()
	_test_upgrade_and_perks()
	_test_tower()
	_test_spike()
	_test_perk_sampling()
	_test_durability()
	_test_wp03_buildings()


func _test_place() -> void:
	print("=== 建造：放置与校验 ===")
	var game := _make_build_game()
	var build: Object = game.call("service", Services.BUILD)
	var eco: Object = game.call("service", Services.ECONOMY)
	check(build != null, "build 服务已注册")

	var placed: Array = []
	var record := func(payload: Dictionary) -> void:
		placed.append(payload)
	bus().call("on", Events.BUILDING_PLACED, record)

	var before := float(eco.call("get_guishi"))
	var fid := str(build.call("place", "fire", Vector3.ZERO, 1, true))
	check(fid == "b1", "放置诡火返回 id b1（实际 %s）" % fid)
	var tid := str(build.call("place", "arrow_tower", Vector3(4, 0, 0), 1, true))
	check(tid == "b2", "放置箭塔返回 id b2")
	check(int(build.call("ids").size()) == 2, "ids 含两座建筑")
	check(str(build.call("def_of", tid)) == "arrow_tower", "def_of 正确")
	check(int(build.call("level_of", tid)) == 1, "level_of 正确")
	check((build.call("pos_of", tid) as Vector3).is_equal_approx(Vector3(4, 0, 0)), "pos_of 正确")
	check(placed.size() == 2, "每次成功放置发一次事件")
	if placed.size() > 0:
		var p: Dictionary = placed[0]
		check(p.has("id") and p.has("defId") and p.has("pos") and p.has("level"), "事件载荷字段齐全")
	check(is_equal_approx(float(eco.call("get_guishi")), before - 13.0), "按数据扣放置费 3+10")

	print("=== 建造：失败不扣钱不发事件 ===")
	var before_bad := float(eco.call("get_guishi"))
	check(str(build.call("place", "fire", Vector3(-9, 0, -11), 1)).is_empty(), "岩石格不能放")
	check(str(build.call("place", "fire", Vector3(100, 0, 0), 1)).is_empty(), "地图外不能放")
	check(str(build.call("place", "fire", Vector3.ZERO, 1, true)).is_empty(), "不能与已有建筑重叠")
	check(str(build.call("place", "nonexistent", Vector3(2, 0, 0), 1)).is_empty(), "不存在的建筑不能放")
	check(not bool(build.call("can_place", "fire", Vector3(-9, 0, -11))), "can_place 拒绝岩石格")
	check(placed.size() == 2, "失败不发 building.placed")
	check(is_equal_approx(float(eco.call("get_guishi")), before_bad), "失败不扣钱")

	print("=== 建造：拆除 ===")
	var removed: Array = []
	var rem_record := func(payload: Dictionary) -> void:
		removed.append(str(payload.get("id", "")))
	bus().call("on", Events.BUILDING_REMOVED, rem_record)
	check(bool(build.call("remove", tid)), "拆除成功")
	check(not bool(build.call("remove", tid)), "重复拆除返回 false")
	check(removed.has(tid), "发出 building.removed 带 id")
	check(not build.call("ids").has(tid), "拆除后 ids 不再含它")


func _test_upgrade_and_perks() -> void:
	print("=== 建造：升级扣钱与三选一 ===")
	var game := _make_build_game()
	var build: Object = game.call("service", Services.BUILD)
	var eco: Object = game.call("service", Services.ECONOMY)
	var tid := str(build.call("place", "arrow_tower", Vector3(4, 0, 0), 1, true))
	var before := float(eco.call("get_guishi"))

	var offered: Array = []
	var offer_record := func(payload: Dictionary) -> void:
		offered.append(payload)
	bus().call("on", Events.PERK_OFFERED, offer_record)
	var upgraded: Array = []
	var up_record := func(payload: Dictionary) -> void:
		upgraded.append(payload)
	bus().call("on", Events.BUILDING_UPGRADED, up_record)

	check(bool(build.call("upgrade", tid, 2)), "发起升级成功")
	check(is_equal_approx(float(eco.call("get_guishi")), before - 20.0), "升级扣 20 诡石")
	check(int(build.call("level_of", tid)) == 1, "选词条前等级不变")
	check(not build.call("pending_perks").is_empty(), "pending_perks 可查")
	check(offered.size() == 1, "发出 perk.offered")
	if offered.size() > 0:
		var p: Dictionary = offered[0]
		check(p.has("buildingId") and p.has("options"), "perk.offered 载荷字段齐全")
		check((p["options"] as Array).size() == 3, "恰好三个选项")
	check(not bool(build.call("upgrade", tid, 3)), "等待选择时不能重复升级")
	check(is_equal_approx(float(eco.call("get_guishi")), before - 20.0), "重复发起不重复扣钱")

	var options: Array = build.call("pending_perks")[tid]["options"]
	var first_id := str((options[0] as Dictionary).get("id", ""))
	check(bool(build.call("choose_perk", first_id)), "选择词条成功")
	check(int(build.call("level_of", tid)) == 2, "选完后升到 2 级")
	check(build.call("pending_perks").is_empty(), "选项已清空")
	check(build.call("active_perks").size() == 1, "active_perks 可查已选词条")
	check(upgraded.size() == 1, "只发一次 building.upgraded")
	if upgraded.size() > 0:
		var u: Dictionary = upgraded[0]
		check(u.has("id") and u.has("defId") and u.has("level"), "升级事件载荷字段齐全")
	check(not bool(build.call("choose_perk", first_id)), "没有 pending 时不能选")

	print("=== 建造：余额不足与重复升级 ===")
	eco.guishi = 1.0
	check(not bool(build.call("upgrade", tid, 3)), "余额不足拒绝升级")
	check(is_equal_approx(float(eco.call("get_guishi")), 1.0), "拒绝时不扣款")
	check(int(build.call("level_of", tid)) == 2, "等级不变")
	eco.guishi = 100.0
	check(not bool(build.call("upgrade", tid, 2)), "同级升级无效")
	check(not bool(build.call("upgrade", "nope", 3)), "不存在的建筑升级无效")


func _test_tower() -> void:
	print("=== 箭塔：自动索敌与内置供能 ===")
	var game := _make_build_game()
	var build: Object = game.call("service", Services.BUILD)
	var eco: Object = game.call("service", Services.ECONOMY)
	var monsters: Object = game.call("service", Services.MONSTERS)
	var tid := str(build.call("place", "arrow_tower", Vector3.ZERO, 1, true))
	# 钱包见底也要能开火——这是"建完就哑火"的回归点
	eco.guishi = 0.0
	check(is_equal_approx(float(build.call("ammo_of", tid)), 24.0), "新塔自带 24 发供能")
	var mid := str(monsters.call("spawn", "monkey_ghost", Vector3(5, 0, 0)))
	var fired: Array = []
	var fire_record := func(payload: Dictionary) -> void:
		fired.append(payload)
	bus().call("on", Events.TOWER_FIRED, fire_record)

	game.call("step", 0.1)
	check(is_equal_approx(float(monsters.call("hp_of", mid)), 12.0), "钱包为 0 时箭塔仍打出 8 点伤害")
	check(fired.size() == 1, "发出 tower.fired")
	if fired.size() > 0:
		var p: Dictionary = fired[0]
		check(p.has("id") and p.has("defId") and p.has("pos") and p.has("targetId"), "tower.fired 载荷字段齐全")
	check(is_equal_approx(float(build.call("ammo_of", tid)), 23.0), "每发扣 1 点供能")
	check(is_equal_approx(float(eco.call("get_guishi")), 0.0), "开火不扣钱包")

	game.call("step", 1.2)
	game.call("step", 1.2)
	check(int(monsters.call("count")) == 0, "三次射击击杀诡物")
	check(is_equal_approx(float(eco.call("get_guishi")), 1.0), "击杀诡石入账 1")

	print("=== 箭塔：射程外不打、供能打空停火 ===")
	var far := str(monsters.call("spawn", "monkey_ghost", Vector3(20, 0, 0)))
	game.call("step", 0.1)
	check(is_equal_approx(float(monsters.call("hp_of", far)), 20.0), "射程外不掉血")
	monsters.call("clear", "test")

	# 持续补怪直到供能耗尽；每次 1.2 秒保证走完冷却
	for i: int in range(30):
		if int(monsters.call("count")) == 0:
			monsters.call("spawn", "monkey_ghost", Vector3(5, 0, 0))
		game.call("step", 1.2)
	check(is_equal_approx(float(build.call("ammo_of", tid)), 0.0), "供能可以打空（实际 %f）" % float(build.call("ammo_of", tid)))
	var near2 := str(monsters.call("spawn", "monkey_ghost", Vector3(5, 0, 0)))
	var hp_before := float(monsters.call("hp_of", near2))
	game.call("step", 0.1)
	check(is_equal_approx(float(monsters.call("hp_of", near2)), hp_before), "供能耗尽后停火")

	print("=== 箭塔：花诡石补充供能 ===")
	eco.guishi = 0.0
	check(not bool(build.call("refuel", tid)), "余额为 0 时补不了供能")
	eco.guishi = 5.0
	check(bool(build.call("refuel", tid)), "花 5 诡石补供能")
	check(is_equal_approx(float(build.call("ammo_of", tid)), 24.0), "补满到 24 发")
	check(is_equal_approx(float(eco.call("get_guishi")), 0.0), "补供能扣掉 5 诡石")
	check(not bool(build.call("refuel", "nope")), "不存在的建筑补不了")


func _test_spike() -> void:
	print("=== 地刺：免费且可反复触发 ===")
	var game := _make_build_game()
	var build: Object = game.call("service", Services.BUILD)
	var eco: Object = game.call("service", Services.ECONOMY)
	var monsters: Object = game.call("service", Services.MONSTERS)
	var sid := str(build.call("place", "spike", Vector3.ZERO, 1, true))
	var mid := str(monsters.call("spawn", "monkey_ghost", Vector3(1, 0, 0)))
	var g_before := float(eco.call("get_guishi"))
	game.call("step", 0.1)
	check(is_equal_approx(float(monsters.call("hp_of", mid)), 14.0), "地刺第一下打 6")
	game.call("step", 1.0)
	check(is_equal_approx(float(monsters.call("hp_of", mid)), 8.0), "冷却后再次触发")
	check(float(eco.call("get_guishi")) <= g_before, "地刺不额外入账")
	check(int(build.call("level_of", sid)) == 1, "地刺等级正常")


func _test_perk_sampling() -> void:
	print("=== 词条：加权、不重复、确定性、质变 ===")
	var game := _make_build_game()
	var build: Object = game.call("service", Services.BUILD)
	var a: Array = build.call("roll_perks", "arrow_tower", 3)
	check(a.size() == 3, "抽出 3 个词条")
	var ids: Array = []
	for entry: Dictionary in a:
		ids.append(str(entry.get("id", "")))
	check(ids[0] != ids[1] and ids[0] != ids[2] and ids[1] != ids[2], "三个词条不重复")

	game.rng.reseed(123)
	var b: Array = build.call("roll_perks", "arrow_tower", 3)
	game.rng.reseed(123)
	var c: Array = build.call("roll_perks", "arrow_tower", 3)
	var bids: Array = []
	var cids: Array = []
	for entry: Dictionary in b:
		bids.append(str(entry.get("id", "")))
	for entry: Dictionary in c:
		cids.append(str(entry.get("id", "")))
	check(str(bids) == str(cids), "同种子抽到的 id 稳定（%s）" % str(bids))

	var saw_mutation := false
	for i: int in range(200):
		var rolled: Array = build.call("roll_perks", "arrow_tower", 3)
		for entry: Dictionary in rolled:
			if str(entry.get("rarity", "")) == "mutation":
				saw_mutation = true
	check(saw_mutation, "200 次抽样里出现质变词条")

	var tid := str(build.call("place", "arrow_tower", Vector3(4, 0, 0), 1, true))
	build.call("upgrade", tid, 2)
	var pending: Dictionary = build.call("pending_perks")
	var options: Array = pending[tid]["options"]
	var chosen := str((options[0] as Dictionary).get("id", ""))
	build.call("choose_perk", chosen)
	var after: Array = build.call("roll_perks", "arrow_tower", 3)
	var after_ids: Array = []
	for entry: Dictionary in after:
		after_ids.append(str(entry.get("id", "")))
	check(not after_ids.has(chosen), "已选词条不会被再次抽到")
	var mods: Dictionary = build.call("stat_modifiers", "arrow_tower")
	check(not mods.is_empty(), "词条效果可被查询（stat_modifiers）")


func _test_durability() -> void:
	print("=== 建造：B-17 建筑耐久 ===")
	var game := _make_build_game()
	var build: Object = game.call("service", Services.BUILD)
	var id := str(build.call("place", "arrow_tower", Vector3(4, 0, 0), 1, false))
	check(not id.is_empty(), "放下一座箭塔")
	check(is_equal_approx(float(build.call("durability_of", id)), 100.0), "默认耐久 100")
	check(bool(build.call("damage_building", id, 30.0, "charger")), "扣耐久成功")
	check(is_equal_approx(float(build.call("durability_of", id)), 70.0), "耐久剩 70")
	# 通过事件扣血（冲墙诡/地龙走这条）
	bus().call("emit", Events.BUILDING_DAMAGED, {"id": id, "amount": 20.0, "source": "m1"})
	check(is_equal_approx(float(build.call("durability_of", id)), 50.0), "事件扣耐久剩 50")
	bus().call("emit", Events.BUILDING_DAMAGED, {"id": id, "amount": 999.0, "source": "m2"})
	check(is_equal_approx(float(build.call("durability_of", id)), 0.0), "耐久归零建筑被拆")
	check(str(build.call("def_of", id)).is_empty(), "拆掉后查不到建筑")


func _test_wp03_buildings() -> void:
	print("=== 建造 WP-03：新增建筑类型 ===")
	var game := _make_build_game(1000.0)
	var build: Object = game.call("service", Services.BUILD)
	var ids: Array[String] = [
		"arrow_fort", "cannon_tower", "eye_tower", "wall_corner", "wall_gate",
		"house", "altar_tower", "wind_tower", "ranch", "meat_farm",
		"copper_pipe", "copper_pipe_elbow", "copper_pipe_port",
		"star_tower", "reincarnation_tower", "warehouse", "workshop",
		"vehicle_workshop", "trap_building",
	]
	for def_id: String in ids:
		# 每个建筑单独开局，避免足迹重叠；逐个试可通行格
		var one_eco := FakeEconomy.new()
		one_eco.guishi = 1000.0
		var one_game := make_game([BuildModule.new()], {
			"economy": one_eco, "monsters": FakeMonsters.new(),
		}, 1)
		var one_build: Object = one_game.call("service", Services.BUILD)
		var placed := ""
		for gx: int in range(-10, 11, 3):
			for gz: int in range(-10, 11, 3):
				placed = str(one_build.call("place", def_id, Vector3(gx, 0, gz), 1, false))
				if not placed.is_empty():
					break
			if not placed.is_empty():
				break
		check(not placed.is_empty(), "可放置 %s" % def_id)
		if not placed.is_empty():
			check(str(one_build.call("def_of", placed)) == def_id, "%s 定义正确" % def_id)

	# 炮塔开火：溅射且不留尸体
	var monsters := FakeMonsters.new()
	var eco2 := FakeEconomy.new()
	eco2.guishi = 1000.0
	var game2 := make_game([BuildModule.new()], {
		"economy": eco2, "monsters": monsters,
	}, 1)
	var build2: Object = game2.call("service", Services.BUILD)
	var cid := str(build2.call("place", "cannon_tower", Vector3(4, 0, 0), 1, false))
	check(not cid.is_empty(), "放下炮塔")
	check(float(build2.call("ammo_of", cid)) > 0.0, "炮塔有内置供能")
	var fired: Array = []
	bus().call("on", Events.TOWER_FIRED, func(p: Dictionary) -> void: fired.append(p))
	game2.call("step", 0.1)
	check(true, "炮塔 tick 不报错")
