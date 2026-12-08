extends "res://tests/testkit.gd"
## 诡物模块自测。
##
## 需要诡火 / 经济能力时用 FakeFire / FakeEconomy，不 import 别的模块。

func _run() -> void:
	_test_spawn()
	_test_queries()
	_test_seek_fire()
	_test_burn_and_settle()
	_test_clear_and_dawn()
	_test_no_target()
	_test_fire_choice()
	_test_damage()
	_test_attack_player()
	_test_light_repel()
	_test_pounce()
	_test_explode_and_slime()
	_test_explode_safe()
	_test_breed()
	_test_lure()
	_test_light_suppression()
	_test_no_suppression_attack()
	_test_suppressed_fire_drain()
	_test_suppressed_move_speed()
	_test_wp02_catalog()
	_test_wp02_tags_and_attrs()
	_test_wp02_element_damage()
	_test_wp02_dual_form_and_activity()
	_test_wp19_attrs_and_elements()


## 造一个带假诡火（半径 5、中心在原点）和假经济的 Game。
func _monsters_game() -> Object:
	var fire := FakeFire.new()
	fire.add_fire("f1", Vector3.ZERO, 5.0)
	var eco := FakeEconomy.new()
	return make_game([MonstersModule.new()], {"fire": fire, "economy": eco})


func _test_spawn() -> void:
	print("=== 诡物：生成 ===")
	var game := _monsters_game()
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
	var ids: Array = monsters.call("ids")
	check(ids.has(id), "ids 含新生成的 id")

	print("=== 诡物：飞行高度 ===")
	var worm_id := str(monsters.call("spawn", "flesh_worm", Vector3(0, 0, 12)))
	var wpos: Vector3 = monsters.call("pos_of", worm_id)
	check(is_equal_approx(wpos.y, 6.0), "肉虫诡按 altitude 浮在 6 米")


func _test_queries() -> void:
	print("=== 诡物：查询不存在的 id ===")
	var game := _monsters_game()
	var monsters: Object = game.call("service", Services.MONSTERS)
	check(str(monsters.call("kind_of", "nope")).is_empty(), "kind_of 返回空")
	check(str(monsters.call("state_of", "nope")).is_empty(), "state_of 返回空")
	check(is_equal_approx(float(monsters.call("hp_of", "nope")), 0.0), "hp_of 返回 0")
	var npos: Vector3 = monsters.call("pos_of", "nope")
	check(npos.is_equal_approx(Vector3.ZERO), "pos_of 返回原点")


func _test_seek_fire() -> void:
	print("=== 诡物：趋光移动 ===")
	var game := _monsters_game()
	var monsters: Object = game.call("service", Services.MONSTERS)
	var fake: FakeFire = game.call("service", Services.FIRE)
	var id := str(monsters.call("spawn", "monkey_ghost", Vector3(10, 0, 0)))
	game.call("step", 1.0)
	var p: Vector3 = monsters.call("pos_of", id)
	check(is_equal_approx(p.x, 10.0 - 2.2), "1 秒走 2.2 米（朝诡火）")
	check(is_equal_approx(p.y, 0.0), "地面诡物高度不变")

	print("=== 诡物：贴上诡火就抽燃料 ===")
	game.call("step", 5.0)
	game.call("step", 0.1)
	check(str(monsters.call("state_of", id)) == "attack", "贴上后状态 attack")
	check(fake.drained.size() > 0, "调用了 drain_fuel")


func _test_burn_and_settle() -> void:
	print("=== 诡物：光圈灼烧致死并结算 ===")
	var game := _monsters_game()
	var monsters: Object = game.call("service", Services.MONSTERS)
	var eco: Object = game.call("service", Services.ECONOMY)
	var killed: Array = []
	var kill_record := func(payload: Dictionary) -> void:
		killed.append(payload)
	bus().call("on", Events.MONSTER_KILLED, kill_record)

	var id := str(monsters.call("spawn", "monkey_ghost", Vector3(10, 0, 0)))
	var g_before := float(eco.call("get_guishi"))
	# 必须按固定步长推进：一次 step(10) 只是一个逻辑步，
	# 诡物还没走进光圈就被搬到火中心，灼烧判定根本没机会发生。
	# 从 10 米外走进半径 5 米的光圈要 2.3 秒，20 点血每秒烧 6 点。
	for i: int in 100:
		game.call("step", 0.1)
	check(int(monsters.call("count")) == 0, "烧死后移除")
	check(str(monsters.call("kind_of", id)).is_empty(), "烧死后查不到这只")
	check(killed.size() == 1, "发出 monster.killed")
	if killed.size() > 0:
		check(str(killed[0]["kind"]) == "monkey_ghost", "事件带种类")
		check(is_equal_approx(float(killed[0]["guishi"]), 1.0), "事件带诡石收益")
	check(is_equal_approx(float(eco.call("get_guishi")), g_before + 1.0), "击杀入账 1 诡石")


func _test_clear_and_dawn() -> void:
	print("=== 诡物：清场不算击杀 ===")
	var game := _monsters_game()
	var monsters: Object = game.call("service", Services.MONSTERS)
	var eco: Object = game.call("service", Services.ECONOMY)
	var removed: Array = []
	var remove_record := func(payload: Dictionary) -> void:
		removed.append(str(payload.get("reason", "")))
	bus().call("on", Events.MONSTER_REMOVED, remove_record)

	monsters.call("spawn", "monkey_ghost", Vector3(20, 0, 0))
	monsters.call("spawn", "flesh_worm", Vector3(-20, 0, 0))
	check(int(monsters.call("count")) == 2, "生成 2 只")
	var g := float(eco.call("get_guishi"))
	monsters.call("clear", "test")
	check(int(monsters.call("count")) == 0, "清场后数量 0")
	check(removed.size() == 2, "每只都发出 monster.removed")
	check(removed.has("test"), "事件带原因")
	check(is_equal_approx(float(eco.call("get_guishi")), g), "清场不给诡石")

	print("=== 诡物：天亮撤退 ===")
	monsters.call("spawn", "monkey_ghost", Vector3(20, 0, 0))
	monsters.call("spawn", "flesh_worm", Vector3(-20, 0, 0))
	bus().call("emit", Events.PHASE_CHANGED, {"phase": Clock.PHASE_DAY, "day": 2})
	check(int(monsters.call("count")) == 0, "天亮后全部撤退")
	check(removed.has("dawn"), "撤退原因是 dawn")

	print("=== 诡物：入夜不触发撤退 ===")
	monsters.call("spawn", "monkey_ghost", Vector3(20, 0, 0))
	bus().call("emit", Events.PHASE_CHANGED, {"phase": Clock.PHASE_NIGHT, "day": 2})
	check(int(monsters.call("count")) == 1, "入夜时诡物留着")


func _test_no_target() -> void:
	print("=== 诡物：没有亮着的诡火时原地不动 ===")
	var game := _monsters_game()
	var monsters: Object = game.call("service", Services.MONSTERS)
	var fake: FakeFire = game.call("service", Services.FIRE)
	fake.set_alive("f1", false)
	var id := str(monsters.call("spawn", "monkey_ghost", Vector3(20, 0, 0)))
	game.call("step", 1.0)
	var p: Vector3 = monsters.call("pos_of", id)
	check(is_equal_approx(p.x, 20.0), "无目标时不动")
	check(str(monsters.call("state_of", id)) == "walk", "状态保持 walk")


func _test_damage() -> void:
	print("=== 诡物：受伤接口 ===")
	var game := _monsters_game()
	var monsters: Object = game.call("service", Services.MONSTERS)
	var eco: Object = game.call("service", Services.ECONOMY)
	var killed: Array = []
	var record := func(payload: Dictionary) -> void:
		killed.append(str(payload.get("id", "")))
	bus().call("on", Events.MONSTER_KILLED, record)
	var id := str(monsters.call("spawn", "monkey_ghost", Vector3(10, 0, 0)))

	check(bool(monsters.call("damage", id, 5.0)), "damage 成功")
	check(is_equal_approx(float(monsters.call("hp_of", id)), 15.0), "掉血 5")
	check(killed.is_empty(), "没死不发击杀事件")
	check(bool(monsters.call("damage", id, 20.0)), "致命伤害成功")
	check(killed.size() == 1, "只发一次 monster.killed")
	check(not bool(monsters.call("damage", id, 5.0)), "已死亡的对象再伤害返回 false")
	check(killed.size() == 1, "重复伤害不重复发事件")
	check(is_equal_approx(float(eco.call("get_guishi")), 11.0), "击杀诡石入账")


func _test_attack_player() -> void:
	print("=== 诡物：追击圈外玩家 ===")
	var fire := FakeFire.new()
	# 真实 1 级诡火亮度 1，刚好挡住 1 阶猴头鬼
	fire.add_fire("f1", Vector3.ZERO, 5.0, true, 1.0)
	var player := FakePlayer.new()
	player.place(Vector3(10, 0, 0))
	player.set_safe(false)
	var game := make_game([MonstersModule.new()], {
		"fire": fire, "economy": FakeEconomy.new(), "player": player,
	})
	var monsters: Object = game.call("service", Services.MONSTERS)
	var id := str(monsters.call("spawn", "monkey_ghost", Vector3(14, 0, 0)))
	game.call("step", 0.1)
	check(str(monsters.call("state_of", id)) == "chase", "附近玩家在圈外 → chase")
	check((monsters.call("pos_of", id) as Vector3).x < 14.0, "朝玩家移动")
	for i: int in range(20):
		game.call("step", 0.1)
	check(str(monsters.call("state_of", id)) == "hit", "贴上玩家 → hit")
	check(player.damage_calls > 0, "调用了 player.damage")
	check(player.hp() < 20.0, "玩家掉血")

	print("=== 诡物：玩家躲进光圈后改回趋光 ===")
	var hp_before: float = player.hp()
	player.place(Vector3(4, 0, 0))
	player.set_safe(true)
	game.call("step", 0.1)
	check(str(monsters.call("state_of", id)) != "chase", "玩家在圈内不追")
	check(str(monsters.call("state_of", id)) != "hit", "玩家在圈内不打")
	check(is_equal_approx(player.hp(), hp_before), "圈内玩家不掉血")
	var pos_now: Vector3 = monsters.call("pos_of", id)
	check(pos_now.x > 1.0, "诡物仍在趋光路上，没停在圈外发呆")

	print("=== 诡物：玩家死亡后不再攻击 ===")
	player.set_safe(false)
	# 贴到诡物身边（圈外）：这里没有亮光护着，诡物才打得到
	player.place((monsters.call("pos_of", id) as Vector3) + Vector3(0.5, 0, 0))
	player.set_hp(0.1)
	game.call("step", 0.1)
	check(player.is_dead(), "玩家死亡")
	var calls := player.damage_calls
	game.call("step", 0.1)
	check(player.damage_calls == calls, "死后不再被攻击")
	var st := str(monsters.call("state_of", id))
	check(st != "hit" and st != "chase", "玩家死后不再追击/攻击（%s）" % st)


func _test_light_repel() -> void:
	print("=== 诡物：亮度挡住低级诡物 ===")
	var fire := FakeFire.new()
	fire.add_fire("f1", Vector3.ZERO, 5.0, true, 1.0)
	var game := make_game([MonstersModule.new()], {
		"fire": fire, "economy": FakeEconomy.new(),
	})
	var monsters: Object = game.call("service", Services.MONSTERS)
	var id := str(monsters.call("spawn", "monkey_ghost", Vector3(10, 0, 0)))
	check(is_equal_approx(float(monsters.call("tier_of", id)), 1.0), "猴头鬼是 1 阶")
	for i: int in range(30):
		game.call("step", 0.1)
	var p: Vector3 = monsters.call("pos_of", id)
	check(str(monsters.call("state_of", id)) == "repelled", "亮度 1 挡住 1 阶，状态 repelled")
	check(p.x >= 5.3 and p.x < 6.0, "停在光圈外（x=%.2f）" % p.x)
	check(is_equal_approx(float(monsters.call("hp_of", id)), 20.0), "圈外不掉血")
	check(fire.drained.is_empty(), "进不去就抽不到燃料")
	check(int(monsters.call("repelled_count")) == 1, "repelled_count 统计被挡的诡物")

	print("=== 诡物：亮度不足才能进圈灼烧 ===")
	fire.set_brightness("f1", 0.0)
	game.call("step", 0.1)
	check(str(monsters.call("state_of", id)) != "repelled", "亮度降为 0 后不再被挡")
	for i: int in range(3):
		game.call("step", 0.1)
	check(float(monsters.call("hp_of", id)) < 20.0, "进圈开始灼烧")

	print("=== 诡物：高级诡物要高级诡火才挡得住 ===")
	var fire2 := FakeFire.new()
	fire2.add_fire("f1", Vector3.ZERO, 5.0, true, 1.0)
	var game2 := make_game([MonstersModule.new()], {"fire": fire2, "economy": FakeEconomy.new()})
	var m2: Object = game2.call("service", Services.MONSTERS)
	var high := str(m2.call("spawn", "fake_person_ghost", Vector3(8, 0, 0)))
	check(is_equal_approx(float(m2.call("tier_of", high)), 3.0), "伪人鬼是 3 阶")
	for i: int in range(10):
		game2.call("step", 0.1)
	check(str(m2.call("state_of", high)) != "repelled", "1 级亮度挡不住 3 阶")
	check((m2.call("pos_of", high) as Vector3).x < 8.0, "3 阶诡物照常趋光")
	fire2.set_brightness("f1", 3.0)
	for i: int in range(20):
		game2.call("step", 0.1)
	check(str(m2.call("state_of", high)) == "repelled", "亮度升到 3 才挡住 3 阶")
	check((m2.call("pos_of", high) as Vector3).x >= 5.3, "高阶也被挡在圈外")

	print("=== 诡物：玩家靠够亮的火免疫对应品级 ===")
	var fire3 := FakeFire.new()
	fire3.add_fire("f1", Vector3.ZERO, 5.0, true, 1.0)
	var player := FakePlayer.new()
	player.place(Vector3(4, 0, 0))
	player.set_safe(true)
	var game3 := make_game([MonstersModule.new()], {
		"fire": fire3, "economy": FakeEconomy.new(), "player": player,
	})
	var m3: Object = game3.call("service", Services.MONSTERS)
	var low := str(m3.call("spawn", "monkey_ghost", Vector3(6, 0, 0)))
	game3.call("step", 0.1)
	check(str(m3.call("state_of", low)) != "chase", "玩家有够亮的火护着，不追")
	fire3.set_brightness("f1", 0.0)
	game3.call("step", 0.1)
	check(str(m3.call("state_of", low)) == "chase", "亮度不足后玩家不再免疫")


func _test_fire_choice() -> void:
	print("=== 诡物：选最近的亮着的诡火 ===")
	var fire := FakeFire.new()
	fire.add_fire("near", Vector3.ZERO, 5.0)
	fire.add_fire("far", Vector3(40, 0, 0), 5.0)
	var mm := MonstersModule.new()
	var game := make_game([mm], {"fire": fire, "economy": FakeEconomy.new()})
	var m: Object = game.call("service", Services.MONSTERS)
	var id := str(m.call("spawn", "monkey_ghost", Vector3(30, 0, 0)))
	game.call("step", 0.1)
	var entry: Dictionary = mm.monsters[id]
	check(str(entry["targetFire"]) == "far", "选更近的诡火")

	fire.set_alive("far", false)
	game.call("step", 0.1)
	entry = mm.monsters[id]
	check(str(entry["targetFire"]) == "near", "近的灭了改选另一座")


func _test_pounce() -> void:
	print("=== 诡物：高阶怪扑火（P1） ===")
	var fire := FakeFire.new()
	fire.add_fire("f1", Vector3.ZERO, 5.0, true, 0.0)  # 亮度 0，怪能进圈贴火
	# 假火燃料给足，确保是"扑灭"而不是先被抽干
	(fire.fires["f1"] as Dictionary)["fuel"] = 100.0
	var game := make_game([MonstersModule.new()], {
		"fire": fire, "economy": FakeEconomy.new(),
	})
	var monsters: Object = game.call("service", Services.MONSTERS)
	# 1 阶猴头鬼贴火不会扑灭
	var low := str(monsters.call("spawn", "monkey_ghost", Vector3(2, 0, 0)))
	for i: int in range(80):
		game.call("step", 0.1)
	check(bool(fire.call("is_alive", "f1")), "1 阶怪贴火不会扑灭诡火")
	check(fire.extinguished.is_empty(), "没有扑火记录")

	# 3 阶伪人鬼贴火，累积扑火值到阈值后扑灭
	var high := str(monsters.call("spawn", "fake_person_ghost", Vector3(2, 0, 0)))
	for i: int in range(120):  # 12 秒：净累积 0.25/s × 12 ≈ 3.0 > 2.0 阈值
		game.call("step", 0.1)
	check(not bool(fire.call("is_alive", "f1")), "3 阶怪贴火把诡火扑灭")
	var pounced := false
	for rec: Array in fire.extinguished:
		if str(rec[0]) == "f1" and str(rec[1]) == "pounced":
			pounced = true
	check(pounced, "熄灭原因是 pounced")

	print("=== 诡物：扑火进度衰减 ===")
	var fire2 := FakeFire.new()
	fire2.add_fire("f2", Vector3.ZERO, 5.0, true, 0.0)
	var game2 := make_game([MonstersModule.new()], {
		"fire": fire2, "economy": FakeEconomy.new(),
	})
	var m2: Object = game2.call("service", Services.MONSTERS)
	m2.call("spawn", "fake_person_ghost", Vector3(2, 0, 0))
	for i: int in range(20):
		game2.call("step", 0.1)  # 2 秒累积约 1.2 < 2.0 阈值
	check(bool(fire2.call("is_alive", "f2")), "2 秒还没扑灭")
	var progress_before := float((m2.get("pounce_progress") as Dictionary).get("f2", 0.0))
	check(progress_before > 0.0, "扑火进度已累积（%.2f）" % progress_before)
	m2.call("clear")
	for i: int in range(40):
		game2.call("step", 0.1)  # 4 秒衰减，进度归零
	var progress_after := float((m2.get("pounce_progress") as Dictionary).get("f2", 0.0))
	check(progress_after == 0.0, "怪清场后扑火进度衰减归零")
	check(bool(fire2.call("is_alive", "f2")), "进度衰减后火仍亮着")


func _test_explode_and_slime() -> void:
	print("=== 诡物：肉虫诡自爆与绿粘液（地形互动） ===")
	var fire := FakeFire.new()
	fire.add_fire("f1", Vector3.ZERO, 5.0)
	var player := FakePlayer.new()
	player.place(Vector3(2, 0, 0))
	player.set_safe(false)  # 圈外：会被自爆伤到
	var game := make_game([MonstersModule.new()], {
		"fire": fire, "economy": FakeEconomy.new(), "player": player,
	})
	var monsters: Object = game.call("service", Services.MONSTERS)
	var id := str(monsters.call("spawn", "flesh_worm", Vector3(2, 0, 0)))
	check((monsters.call("slime_zones") as Array).is_empty(), "开局没有粘液区")
	monsters.call("damage", id, 999.0)
	check(not str(monsters.call("ids")).contains(id), "肉虫被击杀")
	check(player.hp() < 20.0, "自爆伤到圈外玩家（HP %.1f）" % player.hp())
	var zones: Array = monsters.call("slime_zones")
	check(zones.size() == 1, "留下 1 片绿粘液")
	var mul := float(monsters.call("slow_mul_at", Vector3(2, 0, 0)))
	check(is_equal_approx(mul, 0.6), "粘液区减速倍率 0.6")
	check(is_equal_approx(float(monsters.call("slow_mul_at", Vector3(20, 0, 0))), 1.0), "粘液区外正常速度")

	print("=== 诡物：粘液区会过期 ===")
	game.call("step", 9.0)  # slimeDuration 8 秒
	check((monsters.call("slime_zones") as Array).is_empty(), "8 秒后粘液消失")


func _test_breed() -> void:
	print("=== 诡物：伪人鬼繁殖（原著设定） ===")
	var game := _monsters_game()
	var monsters: Object = game.call("service", Services.MONSTERS)
	var parent := str(monsters.call("spawn", "fake_person_ghost", Vector3(20, 0, 20)))
	check(int(monsters.call("count")) == 1, "初始只有 1 只伪人鬼")
	for i: int in range(150):  # 15 秒，未到 breedTime 20
		game.call("step", 0.1)
	check(int(monsters.call("count")) == 1, "15 秒还没繁殖")
	for i: int in range(70):  # 再 7 秒，超过 20 秒
		game.call("step", 0.1)
	check(int(monsters.call("count")) >= 2, "超过 20 秒后繁殖出小怪")
	var has_child := false
	for k: String in monsters.call("ids"):
		if str(monsters.call("kind_of", k)) == "monkey_ghost":
			has_child = true
	check(has_child, "繁殖出的是猴头鬼（breedKind）")
	# 子代猴头鬼没有 breedTime，不会无限繁殖
	for i: int in range(250):
		game.call("step", 0.1)
	check(int(monsters.call("count")) < 5, "子代不再繁殖，数量受控（%d）" % int(monsters.call("count")))


func _test_explode_safe() -> void:
	print("=== 诡物：光圈内免疫自爆 ===")
	var fire := FakeFire.new()
	fire.add_fire("f1", Vector3.ZERO, 5.0)
	var player := FakePlayer.new()
	player.place(Vector3(2, 0, 0))
	player.set_safe(true)
	var game := make_game([MonstersModule.new()], {
		"fire": fire, "economy": FakeEconomy.new(), "player": player,
	})
	var monsters: Object = game.call("service", Services.MONSTERS)
	var worm := str(monsters.call("spawn", "flesh_worm", Vector3(2, 0, 0)))
	monsters.call("damage", worm, 999.0)
	check(is_equal_approx(player.hp(), 20.0), "光圈内玩家免疫自爆")


func _test_lure() -> void:
	print("=== 诡物：P2 主动熄火诱敌 ===")
	var game := _monsters_game()
	var monsters: Object = game.call("service", Services.MONSTERS)
	var fake: FakeFire = game.call("service", Services.FIRE)
	fake.set_alive("f1", false)  # 模拟火已手动熄灭
	bus().call("emit", Events.FIRE_EXTINGUISHED, {"fireId": "f1", "reason": "manual"})
	check(is_equal_approx(float(monsters.call("lure_left")), 12.0), "手动熄火生成 12 秒诱敌点")
	var lure: Vector3 = monsters.call("lure_pos")
	check(lure.is_equal_approx(Vector3.ZERO), "诱敌点在旧火位置")

	var id := str(monsters.call("spawn", "monkey_ghost", Vector3(10, 0, 0)))
	game.call("step", 0.1)
	check(str(monsters.call("state_of", id)) == "lured", "诡物进入 lured 状态")
	check((monsters.call("pos_of", id) as Vector3).x < 10.0, "诡物朝旧火点走")
	for i: int in 60:
		game.call("step", 0.1)
	var pos: Vector3 = monsters.call("pos_of", id)
	check(Vector2(pos.x, pos.z).length() <= 2.6, "诡物聚到旧火点附近（%.2f 米）" % Vector2(pos.x, pos.z).length())
	check(str(monsters.call("state_of", id)) == "lured", "到达后停在诱敌点等待")

	for i: int in 70:
		game.call("step", 0.1)
	check(is_equal_approx(float(monsters.call("lure_left")), 0.0), "诱敌时间到期")
	check(str(monsters.call("state_of", id)) == "walk", "诱敌结束后恢复趋光")

	print("=== 诡物：敌对熄火不制造诱敌点 ===")
	bus().call("emit", Events.FIRE_EXTINGUISHED, {"fireId": "f1", "reason": "pounced"})
	check(is_equal_approx(float(monsters.call("lure_left")), 0.0), "敌对熄灭不诱敌")


func _test_light_suppression() -> void:
	print("=== 诡物：诡火压制攻击/移速/攻频 ===")
	var fire := FakeFire.new()
	fire.add_fire("f1", Vector3.ZERO, 5.0, true, 0.5)
	var player := FakePlayer.new()
	player.place(Vector3(3, 0, 0))
	player.set_safe(false)
	var game := make_game([MonstersModule.new()], {
		"fire": fire, "economy": FakeEconomy.new(), "player": player,
	})
	var monsters: Object = game.call("service", Services.MONSTERS)
	var id := str(monsters.call("spawn", "monkey_ghost", Vector3(3, 0, 0)))
	game.call("step", 0.1)
	check(is_equal_approx(float(monsters.call("light_suppress_of", id)), 0.5),
		"亮度 0.5 对 1 阶怪压制 0.5")
	check(is_equal_approx(float(monsters.call("attack_mul_of", id)), 0.75),
		"单次攻击伤害 ×0.75")
	check(is_equal_approx(float(monsters.call("move_mul_of", id)), 0.8),
		"移动速度 ×0.8")
	check(is_equal_approx(float(monsters.call("attack_interval_of", id)), 1.5),
		"攻击间隔 1.5 秒（频率下降）")

	# 压制下 1.4 秒只打 1 次，伤害 1.5
	for i: int in range(13):
		game.call("step", 0.1)
	check(player.damage_calls == 1, "被压制时 1.4 秒只攻击 1 次（实际 %d）" % player.damage_calls)
	check(is_equal_approx(player.hp(), 18.5), "被压制的单次伤害是 1.5")

	print("=== 诡物：熄火只解除压制，不秒杀 ===")
	fire.set_alive("f1", false)
	fire.set_brightness("f1", 0.0)
	game.call("step", 0.1)
	check(int(monsters.call("count")) == 1, "火灭后怪仍然活着")
	check(float(monsters.call("hp_of", id)) > 0.0, "怪不是被熄火直接杀死")
	check(is_equal_approx(float(monsters.call("light_suppress_of", id)), 0.0),
		"火灭后压制归零")


## make_game 复用同一个 Game 节点，后一次装配会把前一次的服务换掉；
## 所以无压制对照必须单独一个测试函数，不能在上面继续 make_game。
func _test_no_suppression_attack() -> void:
	print("=== 诡物：无压制时攻频与伤害恢复 ===")
	var fire := FakeFire.new()
	fire.add_fire("f1", Vector3.ZERO, 5.0, true, 0.0)
	var player := FakePlayer.new()
	player.place(Vector3(3, 0, 0))
	player.set_safe(false)
	var game := make_game([MonstersModule.new()], {
		"fire": fire, "economy": FakeEconomy.new(), "player": player,
	})
	var monsters: Object = game.call("service", Services.MONSTERS)
	monsters.call("spawn", "monkey_ghost", Vector3(3, 0, 0))
	for i: int in range(14):
		game.call("step", 0.1)
	check(player.damage_calls == 2, "无压制时 1.4 秒攻击 2 次（实际 %d）" % player.damage_calls)
	check(is_equal_approx(player.hp(), 16.0), "无压制时单次伤害 2")


func _test_suppressed_fire_drain() -> void:
	print("=== 诡物：压制也降低抽燃料速率 ===")
	var fire := FakeFire.new()
	fire.add_fire("f1", Vector3.ZERO, 5.0, true, 0.5)
	var game := make_game([MonstersModule.new()], {
		"fire": fire, "economy": FakeEconomy.new(),
	})
	var monsters: Object = game.call("service", Services.MONSTERS)
	monsters.call("spawn", "monkey_ghost", Vector3(1, 0, 0))
	game.call("step", 0.1)
	check(not fire.drained.is_empty(), "贴上诡火后抽燃料")
	if not fire.drained.is_empty():
		var amount := float((fire.drained.back() as Array)[1])
		check(is_equal_approx(amount, 0.025), "压制后抽燃料速率降到 0.025/步（实际 %.3f）" % amount)


func _test_suppressed_move_speed() -> void:
	print("=== 诡物：压制降低移动速度 ===")
	var fire := FakeFire.new()
	fire.add_fire("f1", Vector3.ZERO, 5.0, true, 0.5)
	var game := make_game([MonstersModule.new()], {
		"fire": fire, "economy": FakeEconomy.new(),
	})
	var monsters: Object = game.call("service", Services.MONSTERS)
	var id := str(monsters.call("spawn", "monkey_ghost", Vector3(4.5, 0, 0)))
	game.call("step", 0.1)
	var p: Vector3 = monsters.call("pos_of", id)
	check(is_equal_approx(p.x, 4.5 - 2.2 * 0.8 * 0.1),
		"被光压制时移速 ×0.8（实际 x=%.3f）" % p.x)


func _test_wp02_catalog() -> void:
	print("=== 诡物 WP-02：17 种怪全部可生成 ===")
	var game := _monsters_game()
	var monsters: Object = game.call("service", Services.MONSTERS)
	var kinds: Array[String] = [
		"monkey_ghost", "flesh_worm", "fake_person_ghost", "ghost_king",
		"back_ghost", "day_ghost", "wall_charger", "mourner", "lantern_wisp",
		"spit", "thorn", "yin_yang", "giant_turtle", "octopus_king",
		"one_eye_king", "sky_cover", "earth_dragon",
	]
	for k: String in kinds:
		var id := str(monsters.call("spawn", k, Vector3(20, 0, 20)))
		check(not id.is_empty(), "生成 %s" % k)
	check(int(monsters.call("count")) == kinds.size(), "共 %d 种怪" % kinds.size())
	var hp := float(monsters.call("hp_of", (monsters.call("ids") as Array)[14]))
	check(hp > 0.0, "独眼诡王有生命值")


func _test_wp02_tags_and_attrs() -> void:
	print("=== 诡物 WP-02：标签与 tierBase 属性 ===")
	var game := _monsters_game()
	var monsters: Object = game.call("service", Services.MONSTERS)
	# 旧怪没有 tags，行为不变
	var old_id := str(monsters.call("spawn", "monkey_ghost", Vector3(20, 0, 20)))
	check(not bool(monsters.call("has_tag", old_id, "charger")), "旧怪没有行为标签")
	check(is_equal_approx(float(monsters.call("hp_of", old_id)), 20.0), "旧怪 HP 仍为 20")
	# 新怪标签生效
	var charger := str(monsters.call("spawn", "wall_charger", Vector3(20, 0, 20)))
	check(bool(monsters.call("has_tag", charger, "charger")), "冲墙诡有 charger 标签")
	check(not bool(monsters.call("has_tag", charger, "ranged")), "冲墙诡没有 ranged 标签")
	check(str(monsters.call("element_of", charger)) == "earth", "冲墙诡是土元素")
	check(is_equal_approx(float(monsters.call("hp_of", charger)), 90.0), "冲墙诡 HP 90")


func _test_wp02_element_damage() -> void:
	print("=== 诡物 WP-02：元素伤害与护甲 ===")
	var game := _monsters_game()
	var monsters: Object = game.call("service", Services.MONSTERS)
	# 巨鳖 armored：灼烧伤害减半
	var turtle := str(monsters.call("spawn", "giant_turtle", Vector3(20, 0, 20)))
	var before := float(monsters.call("hp_of", turtle))
	monsters.call("damage_with", turtle, 20.0, "fire")
	check(is_equal_approx(float(monsters.call("hp_of", turtle)), before - 10.0),
		"巨鳖灼烧伤害减半（%.1f）" % float(monsters.call("hp_of", turtle)))
	# 普通物理伤害不减
	monsters.call("damage_with", turtle, 20.0, "physical")
	check(is_equal_approx(float(monsters.call("hp_of", turtle)), before - 30.0),
		"巨鳖物理伤害不减半")


func _test_wp02_dual_form_and_activity() -> void:
	print("=== 诡物 WP-02：双形态与活动周期 ===")
	var game := _monsters_game()
	var monsters: Object = game.call("service", Services.MONSTERS)
	var yy := str(monsters.call("spawn", "yin_yang", Vector3(20, 0, 20)))
	check(str(monsters.call("phase_of", yy)) == "black", "阴阳诡起始黑形态")
	# 黑形态只吃物理，不吃灼烧
	var hp0 := float(monsters.call("hp_of", yy))
	monsters.call("damage_with", yy, 10.0, "fire")
	check(is_equal_approx(float(monsters.call("hp_of", yy)), hp0), "黑形态免疫灼烧")
	monsters.call("damage_with", yy, 10.0, "physical")
	check(is_equal_approx(float(monsters.call("hp_of", yy)), hp0 - 10.0), "黑形态吃物理")
	# 6 秒后切白形态
	for i: int in range(61):
		game.call("step", 0.1)
	check(str(monsters.call("phase_of", yy)) == "white", "6 秒后切白形态")
	# 白日鬼只在白天活动
	var day := str(monsters.call("spawn", "day_ghost", Vector3(20, 0, 20)))
	check(bool(monsters.call("activity_ok", day, "day")), "白日鬼白天可活动")
	check(not bool(monsters.call("activity_ok", day, "night")), "白日鬼夜里不活动")


## WP-19：属性字段接线、弱点加伤、元素字段补齐、怪物理智。
func _test_wp19_attrs_and_elements() -> void:
	print("=== 诡物 WP-19：属性接线 ===")
	var game := _monsters_game()
	var data_node: Node = data()
	var ids: Array = data_node.call("ids_of", "monsters")
	check(ids.size() == 18, "18 种怪都有定义")
	var all_have_fields := true
	var all_have_attrs := true
	for id: Variant in ids:
		var def: Dictionary = data_node.call("monster", str(id))
		if str(def.get("element", "")).is_empty():
			all_have_fields = false
		if not def.has("resist") or not def.has("weakness"):
			all_have_fields = false
		if not def.has("attrs"):
			all_have_attrs = false
	check(all_have_fields, "每种怪都有 element/resist/weakness")
	check(all_have_attrs, "每种怪都有 attrs 字段")

	var monsters: Object = game.call("service", Services.MONSTERS)
	# TA-03：诡王 attrs 全 0，HP 锁定 300 不因 tierBase 膨胀
	var king := str(monsters.call("spawn", "ghost_king", Vector3(20, 0, 20)))
	check(is_equal_approx(float(monsters.call("hp_of", king)), 300.0), "诡王 HP 锁定 300（TA-03）")
	var king_attrs: Dictionary = monsters.call("attrs_of", king)
	check(float(king_attrs.get("vit", 1.0)) == 0.0, "诡王 attrs.vit=0（显式锁定）")

	# TA-04：弱点加伤——背人鬼弱火 0.2，物理 10 → 火 12
	var ghost := str(monsters.call("spawn", "back_ghost", Vector3(20, 0, 20)))
	var hp0 := float(monsters.call("hp_of", ghost))
	monsters.call("damage_with", ghost, 10.0, "physical")
	check(is_equal_approx(float(monsters.call("hp_of", ghost)), hp0 - 10.0), "物理伤害 10")
	monsters.call("damage_with", ghost, 10.0, "fire")
	check(is_equal_approx(float(monsters.call("hp_of", ghost)), hp0 - 22.0), "弱火加伤 20%（10→12）")

	# TA-06/07：普通怪理智 0、伪人鬼模拟理智
	var worm := str(monsters.call("spawn", "flesh_worm", Vector3(20, 0, 20)))
	check(float(monsters.call("sanity_of", worm)) == 0.0, "普通怪物理智固定 0")
	var fake := str(monsters.call("spawn", "fake_person_ghost", Vector3(20, 0, 20)))
	check(float(monsters.call("sanity_of", fake)) == 100.0, "伪人鬼模拟理智 100")
