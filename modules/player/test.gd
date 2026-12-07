extends "res://tests/testkit.gd"
## 玩家角色模块自测。

func _run() -> void:
	_test_register_and_initial()
	_test_charm()
	_test_move()
	_test_no_overshoot()
	_test_horizontal_only()
	_test_stop_and_place()
	_test_safe()
	_test_health()
	_test_attack()
	_test_slime_slow()


func _player_game() -> Object:
	var fire := FakeFire.new()
	fire.add_fire("f1", Vector3.ZERO, 5.0)
	return make_game([PlayerModule.new()], {"fire": fire})


func _test_register_and_initial() -> void:
	print("=== 玩家：注册与初始状态 ===")
	var game := _player_game()
	var player: Object = game.call("service", Services.PLAYER)
	check(player != null, "player 服务已注册")
	var p0: Vector3 = player.call("position")
	check(p0.is_equal_approx(Vector3.ZERO), "初始在原点")
	check(not bool(player.call("is_moving")), "初始没在走")
	check(is_equal_approx(float(player.call("move_speed")), 4.0), "速度取自配置（4 米/秒）")
	check(str(player.call("get_asset_id")) == "player_survivor", "资产 ID 取自配置")


func _test_move() -> void:
	print("=== 玩家：移动 ===")
	var game := _player_game()
	var player: Object = game.call("service", Services.PLAYER)
	check(bool(player.call("move_to", Vector3(4, 0, 0))), "设目标后开始走")
	check(bool(player.call("is_moving")), "is_moving 为真")
	var t: Vector3 = player.call("target_pos")
	check(t.is_equal_approx(Vector3(4, 0, 0)), "target_pos 是设的目标")
	game.call("step", 0.1)
	var p1: Vector3 = player.call("position")
	check(is_equal_approx(p1.x, 0.4), "0.1 秒走 0.4 米")
	check(is_equal_approx(p1.z, 0.0), "不偏离直线")
	game.call("step", 1.0)
	var p2: Vector3 = player.call("position")
	check(is_equal_approx(p2.x, 4.0), "走到目标点")
	check(not bool(player.call("is_moving")), "到达后停下")


func _test_no_overshoot() -> void:
	print("=== 玩家：不会走过头 ===")
	var game := _player_game()
	var player: Object = game.call("service", Services.PLAYER)
	player.call("move_to", Vector3(0, 0, 0.2))
	game.call("step", 1.0)
	var p3: Vector3 = player.call("position")
	check(is_equal_approx(p3.z, 0.2), "一步比目标远时正好停在目标上")
	check(not bool(player.call("is_moving")), "没有来回抖")


func _test_horizontal_only() -> void:
	print("=== 玩家：只动水平面 ===")
	var game := _player_game()
	var player: Object = game.call("service", Services.PLAYER)
	player.call("place", Vector3(0, 5, 0))
	player.call("move_to", Vector3(2, 99, 0))
	game.call("step", 0.1)
	var p4: Vector3 = player.call("position")
	check(is_equal_approx(p4.y, 5.0), "高度不变")
	check(is_equal_approx(p4.x, 0.4), "水平方向照常移动")


func _test_stop_and_place() -> void:
	print("=== 玩家：停与摆位 ===")
	var game := _player_game()
	var player: Object = game.call("service", Services.PLAYER)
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


func _test_health() -> void:
	print("=== 玩家：生命与受伤 ===")
	var game := _player_game()
	var player: Object = game.call("service", Services.PLAYER)
	check(is_equal_approx(float(player.call("hp")), 20.0), "初始生命 20")
	check(is_equal_approx(float(player.call("max_hp")), 20.0), "最大生命 20")
	check(not bool(player.call("is_dead")), "初始没死")

	var hurt: Array = []
	var died: Array = []
	var hurt_record := func(payload: Dictionary) -> void:
		hurt.append(payload)
	var die_record := func(payload: Dictionary) -> void:
		died.append(str(payload.get("reason", "")))
	bus().call("on", Events.PLAYER_HURT, hurt_record)
	bus().call("on", Events.PLAYER_DIED, die_record)

	check(bool(player.call("damage", 5.0, "monster")), "受伤成功")
	check(is_equal_approx(float(player.call("hp")), 15.0), "掉血 5")
	check(hurt.size() == 1, "发出 player.hurt")
	if hurt.size() > 0:
		var p: Dictionary = hurt[0]
		check(p.has("hp") and p.has("maxHp") and p.has("amount") and p.has("source"), "hurt 载荷字段齐全")
	check(not bool(player.call("damage", 0.0, "monster")), "0 伤害无效")

	check(bool(player.call("damage", 20.0, "monster")), "致命伤害成功")
	check(is_equal_approx(float(player.call("hp")), 0.0), "生命归零")
	check(bool(player.call("is_dead")), "死亡状态正确")
	check(died.size() == 1 and died[0] == "monster", "死亡事件带 reason")
	check(not bool(player.call("damage", 5.0, "monster")), "死后不再受伤")
	check(died.size() == 1, "死亡事件只发一次")


func _test_safe() -> void:
	print("=== 玩家：安全判定 ===")
	var game := _player_game()
	var player: Object = game.call("service", Services.PLAYER)
	player.call("place", Vector3.ZERO)
	check(bool(player.call("is_safe")), "在光圈内算安全")
	player.call("place", Vector3(20, 0, 0))
	check(not bool(player.call("is_safe")), "在圈外不安全")

	print("=== 玩家：没有诡火服务时不算安全 ===")
	var game2 := make_game([PlayerModule.new()])
	var player2: Object = game2.call("service", Services.PLAYER)
	check(not bool(player2.call("is_safe")), "fire 服务缺失时返回 false")


func _test_attack() -> void:
	print("=== 玩家：近战自卫（人物互动） ===")
	var fire := FakeFire.new()
	fire.add_fire("f1", Vector3.ZERO, 5.0)
	var monsters := FakeMonsters.new()
	monsters.call("spawn", "monkey_ghost", Vector3(1.5, 0, 0))
	var game := make_game([PlayerModule.new()], {"fire": fire, "monsters": monsters})
	var player: Object = game.call("service", Services.PLAYER)
	check(bool(player.call("attack")), "贴身怪命中")
	check(is_equal_approx(float(monsters.call("hp_of", "fm1")), 12.0), "造成 8 点伤害（20→12）")
	check(not bool(player.call("attack")), "冷却中不能再攻击")
	game.call("step", 0.9)
	monsters.call("clear")
	var m2 := str(monsters.call("spawn", "monkey_ghost", Vector3(20, 0, 0)))
	check(not bool(player.call("attack")), "远处的怪打不到")
	check(is_equal_approx(float(monsters.call("hp_of", m2)), 20.0), "远处怪没掉血")


func _test_slime_slow() -> void:
	print("=== 玩家：踩绿粘液减速（地形互动） ===")
	var fire := FakeFire.new()
	fire.add_fire("f1", Vector3.ZERO, 5.0)
	var monsters := FakeMonsters.new()
	# 假诡物服务统一返回 0.5 倍减速
	monsters.set("slime_mul", 0.5)
	var game := make_game([PlayerModule.new()], {"fire": fire, "monsters": monsters})
	var player: Object = game.call("service", Services.PLAYER)
	check(bool(player.call("move_to", Vector3(4, 0, 0))), "设目标后开始走")
	game.call("step", 1.0)
	var p: Vector3 = player.call("position")
	check(is_equal_approx(p.x, 2.0), "粘液里速度减半：1 秒走 2 米（%.2f）" % p.x)


func _test_charm() -> void:
	print("=== 玩家：诡王魅惑反向移动 ===")
	var game := _player_game()
	var player: Object = game.call("service", Services.PLAYER)
	check(not bool(player.call("is_charmed")), "初始未被魅惑")
	check(not bool(player.call("charm", 0.0, "boss_charm")), "零时长魅惑无效")
	player.call("move_to", Vector3(4, 0, 0))
	check(bool(player.call("charm", 2.0, "boss_charm")), "施加魅惑成功")
	check(bool(player.call("is_charmed")), "魅惑状态生效")
	game.call("step", 0.1)
	var p: Vector3 = player.call("position")
	check(p.x < 0.0, "魅惑期间朝目标反方向走（%.2f）" % p.x)
	check(bool(player.call("is_charmed")), "魅惑期间仍在状态里")
	game.call("step", 2.1)
	check(not bool(player.call("is_charmed")), "魅惑到期自动解除")
	check(is_equal_approx(float(player.call("charm_left")), 0.0), "剩余时间为 0")

