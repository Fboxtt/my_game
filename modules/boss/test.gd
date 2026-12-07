extends "res://tests/testkit.gd"
## Boss 模块自测：登场夜数、能量弹、死亡分裂、天亮清场。

const TEST_CFG := {
	"firstNight": 2,
	"intervalNights": 2,
	"kind": "ghost_king",
	"boltInterval": 3.0,
	"boltDamage": 4.0,
	"boltRange": 30.0,
	"splitCount": 2,
	"splitKind": "monkey_ghost",
	"rainFireRateMul": 2.0,
	"spawnDistance": 10.0,
}


func _make_game(cfg: Dictionary = TEST_CFG) -> Object:
	var monsters := FakeMonsters.new()
	var player := FakePlayer.new()
	var fire := FakeFire.new()
	fire.add_fire("fire_main", Vector3.ZERO, 6.0)
	return make_game(
		[BossModule.new()],
		{"monsters": monsters, "player": player, "fire": fire},
		7, {"boss": cfg}
	)


func _night(game: Object, day: int) -> void:
	game.bus().call("emit", Events.NIGHT_STARTED, {"day": day})


func _run() -> void:
	_test_spawn_nights()
	_test_bolt()
	_test_split()
	_test_day_clear()
	_test_bolt_fire()
	_test_charm()


func _test_spawn_nights() -> void:
	print("=== 诡王：按夜数登场 ===")
	var game := _make_game()
	var boss: Object = game.call("service", Services.BOSS)
	check(boss != null, "boss 服务已注册")

	var spawned: Array = []
	bus().call("on", Events.BOSS_SPAWNED, func(p: Dictionary) -> void: spawned.append(p))

	_night(game, 1)
	check(int(boss.call("alive_count")) == 0, "第一夜不出诡王")
	_night(game, 2)
	check(int(boss.call("alive_count")) == 1, "第二夜出一只诡王")
	check(spawned.size() == 1, "发出一次 boss.spawned")
	if spawned.size() > 0:
		var p: Dictionary = spawned[0]
		check(str(p.get("kind", "")) == "ghost_king", "事件带诡王种类")
		check(int(p.get("night", 0)) == 2, "事件带夜数")
	_night(game, 2)
	check(int(boss.call("alive_count")) == 1, "同一夜不重复生成")
	_night(game, 3)
	check(int(boss.call("alive_count")) == 1, "间隔夜不出诡王")
	_night(game, 4)
	check(int(boss.call("alive_count")) == 2, "第四夜再出一只")


func _test_bolt() -> void:
	print("=== 诡王：能量弹远程打玩家 ===")
	var game := _make_game()
	var boss: Object = game.call("service", Services.BOSS)
	var player: Object = game.call("service", Services.PLAYER)
	var bolts: Array = []
	bus().call("on", Events.BOSS_BOLT, func(p: Dictionary) -> void: bolts.append(p))

	_night(game, 2)
	check(int(player.get("damage_calls")) == 0, "刚登场不放弹")
	game.call("step", 3.1)
	check(int(player.get("damage_calls")) == 1, "3 秒后放出一发能量弹")
	check(bolts.size() == 1, "发出一次 boss.bolt")
	if bolts.size() > 0:
		check(is_equal_approx(float((bolts[0] as Dictionary).get("damage", 0.0)), 4.0), "事件带伤害值")
	game.call("step", 3.1)
	check(int(player.get("damage_calls")) == 2, "间隔到了再放一发")
	check(int(boss.call("alive_count")) == 1, "放弹不影响存活数")


func _test_split() -> void:
	print("=== 诡王：死亡分裂小怪 ===")
	var game := _make_game()
	var boss: Object = game.call("service", Services.BOSS)
	var monsters: Object = game.call("service", Services.MONSTERS)
	var splits: Array = []
	bus().call("on", Events.BOSS_SPLIT, func(p: Dictionary) -> void: splits.append(p))

	_night(game, 2)
	var boss_id := str((boss.call("boss_ids") as Array)[0])
	check(bool(boss.call("is_boss", boss_id)), "能查到诡王 id")
	game.bus().call("emit", Events.MONSTER_KILLED, {
		"id": boss_id, "kind": "ghost_king", "pos": Vector3(5, 0, 0), "guishi": 30.0,
	})
	check(int(boss.call("alive_count")) == 0, "诡王死后从存活列表移除")
	check(splits.size() == 1, "发出一次 boss.split")
	if splits.size() > 0:
		check((splits[0] as Dictionary)["childIds"].size() == 2, "分裂出两只小怪")
	# 假诡物服务里本来还有 1 只诡王，分裂后共 3 只
	check(int(monsters.call("count")) == 3, "假诡物服务里多出两只小怪")
	check((monsters.get("spawned_kinds") as Array).has("monkey_ghost"), "分裂的是猴头鬼")


func _test_day_clear() -> void:
	print("=== 诡王：天亮清场 ===")
	var game := _make_game()
	var boss: Object = game.call("service", Services.BOSS)
	_night(game, 2)
	check(int(boss.call("alive_count")) == 1, "夜里诡王在场")
	game.bus().call("emit", Events.PHASE_CHANGED, {"phase": "day", "day": 2})
	check(int(boss.call("alive_count")) == 0, "天亮后诡王列表清空")


func _test_bolt_fire() -> void:
	print("=== 诡王：能量弹熄火（P1） ===")
	var cfg: Dictionary = TEST_CFG.duplicate()
	cfg["boltFireChance"] = 1.0  # 必然打火
	var monsters := FakeMonsters.new()
	var player := FakePlayer.new()
	var fire := FakeFire.new()
	fire.add_fire("fire_main", Vector3.ZERO, 6.0)
	var game := make_game(
		[BossModule.new()],
		{"monsters": monsters, "player": player, "fire": fire},
		7, {"boss": cfg}
	)
	_night(game, 2)
	check(bool(fire.call("is_alive", "fire_main")), "登场时主火亮着")
	# 推进到能量弹周期（boltInterval=3 秒）
	for i: int in range(40):
		game.call("step", 0.1)
	var bolted := false
	for rec: Array in fire.extinguished:
		if str(rec[0]) == "fire_main" and str(rec[1]) == "bolted":
			bolted = true
	check(bolted, "诡王能量弹熄灭主火，原因 bolted")
	check(not bool(fire.call("is_alive", "fire_main")), "主火已熄灭")

	print("=== 诡王：命中火台时玩家不掉血 ===")
	check(int(player.get("damage_calls")) == 0, "能量弹打了火台，没打玩家")


func _test_charm() -> void:
	print("=== 诡王：魅惑弹 ===")
	var cfg: Dictionary = TEST_CFG.duplicate()
	cfg["charmChance"] = 1.0
	cfg["charmDuration"] = 3.0
	cfg["boltFireChance"] = 0.0
	var monsters := FakeMonsters.new()
	var player := FakePlayer.new()
	var fire := FakeFire.new()
	fire.add_fire("fire_main", Vector3.ZERO, 6.0)
	var game := make_game(
		[BossModule.new()],
		{"monsters": monsters, "player": player, "fire": fire},
		7, {"boss": cfg}
	)
	var charmed: Array = []
	bus().call("on", Events.PLAYER_CHARMED, func(p: Dictionary) -> void: charmed.append(p))
	_night(game, 2)
	for i: int in range(40):
		game.call("step", 0.1)
	check(charmed.size() >= 1, "魅惑弹发出 player.charmed")
	if charmed.size() > 0:
		var p: Dictionary = charmed[0]
		check(is_equal_approx(float(p.get("duration", 0.0)), 3.0), "事件带持续时间")
		check(str(p.get("source", "")) == "boss_charm", "事件带来源")
	check((player.get("charm_sources") as Array).has("boss_charm"), "对玩家施加了魅惑")
	check(int(player.get("damage_calls")) == 0, "魅惑弹不扣血")

