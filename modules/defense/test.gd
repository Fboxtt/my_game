extends "res://tests/testkit.gd"
## 立体防线模块自测：城墙阻挡、绞肉机范围伤害与冷却、贴墙加成、事件载荷。
## 测试不 import 别的模块：nav/build 用本文件里的局部假类，诡物用 tests/fakes/fake_monsters.gd。

## 局部假类：同时充当 nav 与 build 服务。
class FakeNavBuild extends RefCounted:
	var blocked: Dictionary = {}
	var buildings: Dictionary = {}

	func set_blocked(pos: Vector3, value: bool) -> void:
		var key := str(pos)
		if value:
			blocked[key] = true
		else:
			blocked.erase(key)

	func is_blocked(pos: Vector3) -> bool:
		return blocked.has(str(pos))

	func add(id: String, def_id: String, pos: Vector3, level: int) -> void:
		buildings[id] = {"defId": def_id, "pos": pos, "level": level}

	func ids() -> Array[String]:
		var result: Array[String] = []
		for id: String in buildings.keys():
			result.append(id)
		return result

	func def_of(id: String) -> String:
		if not buildings.has(id):
			return ""
		return str((buildings[id] as Dictionary).get("defId", ""))

	func pos_of(id: String) -> Vector3:
		if not buildings.has(id):
			return Vector3.ZERO
		return (buildings[id] as Dictionary).get("pos", Vector3.ZERO)

	func level_of(id: String) -> int:
		if not buildings.has(id):
			return 0
		return int((buildings[id] as Dictionary).get("level", 1))


const FIXED_CFG := {
	"wallDefId": "wall",
	"grinderDefId": "grinder",
	"wallAdjacentRadius": 3.0,
	"towerBonusPerWall": 0.15,
	"towerBonusCap": 1.6,
	"grinderCooldownByLevel": [0.8, 0.6],
	"grinderTriggerRadius": 2.0,
	"grinderDamage": 10.0,
}


func _make_game(cfg: Dictionary = FIXED_CFG) -> Object:
	var nb := FakeNavBuild.new()
	var monsters := FakeMonsters.new()
	return make_game(
		[load("res://modules/defense/defense.gd").new()],
		{"nav": nb, "build": nb, "monsters": monsters},
		1,
		{"defense": cfg}
	)


func _defense(game: Object) -> Object:
	return game.call("service", Services.DEFENSE)


func _nav(game: Object) -> Object:
	return game.call("service", Services.NAV)


func _monsters(game: Object) -> FakeMonsters:
	return game.call("service", Services.MONSTERS) as FakeMonsters


func _place(game: Object, id: String, def_id: String, pos: Vector3, level: int = 1) -> void:
	game.bus().call("emit", Events.BUILDING_PLACED, {
		"id": id, "defId": def_id, "pos": pos, "level": level,
	})


func _remove(game: Object, id: String) -> void:
	game.bus().call("emit", Events.BUILDING_REMOVED, {"id": id})


func _capture(game: Object, event: String) -> Array:
	var out: Array = []
	var cb := func(payload: Dictionary) -> void:
		out.append(payload)
	game.bus().call("on", event, cb)
	return out


func _run() -> void:
	_test_init_and_wall()
	_test_grinder_count_and_snapshot()
	_test_remove()
	_test_tower_bonus()
	_test_grinder_damage_and_event()
	_test_cooldown()
	_test_no_monster()
	_test_level2_stats()
	_test_stats_fallback()


func _test_init_and_wall() -> void:
	print("=== 立体防线：服务与城墙阻挡 ===")
	var game := _make_game()
	var d := _defense(game)
	check(d != null, "defense 服务已注册")
	check(int(d.call("wall_count")) == 0, "初始城墙数为 0")
	check(int(d.call("grinder_count")) == 0, "初始绞肉机数为 0")
	check(is_equal_approx(float(d.call("tower_bonus_at", Vector3.ZERO)), 1.0), "无墙时塔加成为 1.0")

	_place(game, "w1", "wall", Vector3(2, 0, 2), 2)
	check(int(d.call("wall_count")) == 1, "放置城墙后计数为 1")
	check(bool(_nav(game).call("is_blocked", Vector3(2, 0, 2))), "城墙放置后 nav 阻挡该格")
	var ws: Array = d.call("walls")
	check(ws.size() == 1, "walls 快照有 1 项")
	var w: Dictionary = ws[0]
	check(w.has("id") and w.has("pos") and w.has("level"), "walls 快照含 id/pos/level")
	check(str(w.get("id", "")) == "w1" and int(w.get("level", 0)) == 2, "walls 快照 id/level 正确")
	check((w.get("pos") as Vector3).is_equal_approx(Vector3(2, 0, 2)), "walls 快照 pos 正确")

	_place(game, "w1", "wall", Vector3(6, 0, 6), 1)
	check(int(d.call("wall_count")) == 1, "重复放置同 id 不重复计数")
	check(not bool(_nav(game).call("is_blocked", Vector3(6, 0, 6))), "重复 id 的新位置不阻挡")
	check(bool(_nav(game).call("is_blocked", Vector3(2, 0, 2))), "重复 id 的原位置仍阻挡")


func _test_grinder_count_and_snapshot() -> void:
	print("=== 立体防线：绞肉机计数 ===")
	var game := _make_game()
	var d := _defense(game)
	_place(game, "w1", "wall", Vector3(0, 0, 0))
	_place(game, "g1", "grinder", Vector3(10, 0, 0))
	check(int(d.call("grinder_count")) == 1, "放置绞肉机后计数为 1")
	check(int(d.call("wall_count")) == 1, "放置绞肉机不影响城墙计数")
	check(not bool(_nav(game).call("is_blocked", Vector3(10, 0, 0))), "绞肉机不改 nav 阻挡")
	var gs: Array = d.call("grinders")
	check(gs.size() == 1, "grinders 快照有 1 项")
	var g: Dictionary = gs[0]
	check(g.has("id") and g.has("pos") and g.has("level"), "grinders 快照含 id/pos/level")
	check(str(g.get("id", "")) == "g1" and (g.get("pos") as Vector3).is_equal_approx(Vector3(10, 0, 0)), "grinders 快照 id/pos 正确")
	_place(game, "b1", "fire", Vector3(20, 0, 0))
	check(int(d.call("grinder_count")) == 1, "放置非绞肉机不影响计数")
	check(int(d.call("wall_count")) == 1, "放置非城墙不影响计数")


func _test_remove() -> void:
	print("=== 立体防线：拆除解阻挡 ===")
	var game := _make_game()
	var d := _defense(game)
	_place(game, "w1", "wall", Vector3(2, 0, 2))
	_place(game, "g1", "grinder", Vector3(4, 0, 4))
	_remove(game, "w1")
	check(int(d.call("wall_count")) == 0, "拆除城墙后计数为 0")
	check(not bool(_nav(game).call("is_blocked", Vector3(2, 0, 2))), "拆除城墙后 nav 解阻挡")
	_remove(game, "w1")
	check(int(d.call("wall_count")) == 0, "重复拆除城墙不产生负计数")
	_remove(game, "g1")
	check(int(d.call("grinder_count")) == 0, "拆除绞肉机后计数为 0")
	check((d.call("grinders") as Array).is_empty(), "拆除后 grinders 快照为空")
	_remove(game, "missing")
	check(int(d.call("wall_count")) == 0 and int(d.call("grinder_count")) == 0, "拆除不存在的建筑无影响")


func _test_tower_bonus() -> void:
	print("=== 立体防线：贴墙加成与封顶 ===")
	var game := _make_game()
	var d := _defense(game)
	_place(game, "w1", "wall", Vector3(0, 0, 0))
	_place(game, "w2", "wall", Vector3(2, 0, 0))
	check(is_equal_approx(float(d.call("tower_bonus_at", Vector3.ZERO)), 1.3), "半径内 2 面墙加成 1+0.15*2")
	check(is_equal_approx(float(d.call("tower_bonus_at", Vector3(20, 0, 0))), 1.0), "远离城墙时加成 1.0")
	check(is_equal_approx(float(d.call("tower_bonus_at", Vector3(6, 0, 0))), 1.0), "恰好半径外不加成")

	for i: int in range(12):
		var angle := TAU * float(i) / 12.0
		_place(game, "c%d" % i, "wall", Vector3(100.0 + cos(angle) * 2.5, 0.0, 100.0 + sin(angle) * 2.5))
	check(int(d.call("wall_count")) == 14, "12 面新墙全部登记")
	check(is_equal_approx(float(d.call("tower_bonus_at", Vector3(100, 0, 100))), 1.6), "加成封顶 towerBonusCap")


func _test_grinder_damage_and_event() -> void:
	print("=== 立体防线：范围伤害与事件载荷 ===")
	var game := _make_game()
	var d := _defense(game)
	var m := _monsters(game)
	_place(game, "g1", "grinder", Vector3.ZERO)
	var events := _capture(game, Events.DEFENSE_GRINDER)
	var inside := m.spawn("flesh_worm", Vector3(0.5, 0, 0))
	var edge := m.spawn("flesh_worm", Vector3(1.5, 0, 0))
	var outside := m.spawn("flesh_worm", Vector3(5, 0, 0))
	d.call("tick", 0.1)
	check(is_equal_approx(m.hp_of(inside), 10.0), "范围内诡物受到 10 点伤害")
	check(is_equal_approx(m.hp_of(edge), 10.0), "半径边缘诡物受到伤害")
	check(is_equal_approx(m.hp_of(outside), 20.0), "范围外诡物不受伤害")
	check(events.size() == 1, "命中后发出一次 defense.grinder")
	var p: Dictionary = events[0]
	check(p.has("id") and p.has("pos") and p.has("count"), "事件载荷含 id/pos/count")
	check(str(p.get("id", "")) == "g1", "事件 id 是绞肉机 id")
	check((p.get("pos") as Vector3).is_equal_approx(Vector3.ZERO), "事件 pos 是绞肉机位置")
	check(int(p.get("count", 0)) == 2, "事件 count 是本次命中数")


func _test_cooldown() -> void:
	print("=== 立体防线：冷却与独立计时 ===")
	var game := _make_game()
	var d := _defense(game)
	var m := _monsters(game)
	_place(game, "ga", "grinder", Vector3(0, 0, 0))
	_place(game, "gb", "grinder", Vector3(30, 0, 0))
	var events := _capture(game, Events.DEFENSE_GRINDER)
	var ma := m.spawn("flesh_worm", Vector3(0, 0, 0))
	var mb := m.spawn("flesh_worm", Vector3(30, 0, 0))
	d.call("tick", 0.1)
	check(events.size() == 2, "两台绞肉机各发一次事件")
	d.call("tick", 0.1)
	check(events.size() == 2, "冷却内不重复发事件")
	check(is_equal_approx(m.hp_of(ma), 10.0), "冷却内同一台不重复伤害")
	check(is_equal_approx(m.hp_of(mb), 10.0), "另一台同样按自己的冷却计时")
	d.call("tick", 0.8)
	check(events.size() == 4, "冷却结束后两台再次命中")
	check(int((events[3] as Dictionary).get("count", 0)) == 1, "第二次事件 count 仍按本次命中数")


func _test_no_monster() -> void:
	print("=== 立体防线：无诡物不触发 ===")
	var game := _make_game()
	var d := _defense(game)
	_place(game, "g1", "grinder", Vector3.ZERO)
	var events := _capture(game, Events.DEFENSE_GRINDER)
	d.call("tick", 1.0)
	check(events.is_empty(), "无诡物时不发 defense.grinder")
	check(int(d.call("grinder_count")) == 1, "无诡物时绞肉机仍在场")


func _test_level2_stats() -> void:
	print("=== 立体防线：等级 2 建筑属性 ===")
	var game := _make_game()
	var d := _defense(game)
	var m := _monsters(game)
	_place(game, "g2", "grinder", Vector3(50, 0, 50), 2)
	var events := _capture(game, Events.DEFENSE_GRINDER)
	var target := m.spawn("flesh_worm", Vector3(52.5, 0, 50))
	d.call("tick", 0.1)
	check(is_equal_approx(m.hp_of(target), 4.0), "等级 2 用 building_stats 的伤害 16")
	check(events.size() == 1, "等级 2 命中发一次事件")
	d.call("tick", 0.5)
	check(events.size() == 1, "等级 2 冷却 0.6，0.5 秒后仍不触发")
	d.call("tick", 0.2)
	check(events.size() == 2, "等级 2 冷却结束后再次触发")


func _test_stats_fallback() -> void:
	print("=== 立体防线：building_stats 兜底 ===")
	var game := _make_game()
	var d := _defense(game)
	var m := _monsters(game)
	_place(game, "g3", "grinder", Vector3(80, 0, 80), 99)
	var events := _capture(game, Events.DEFENSE_GRINDER)
	var target := m.spawn("flesh_worm", Vector3(81, 0, 80))
	d.call("tick", 0.1)
	check(is_equal_approx(m.hp_of(target), 10.0), "读不到 stats 时用配置兜底伤害 10")
	check(events.size() == 1, "兜底参数命中发事件")
	d.call("tick", 0.5)
	check(events.size() == 1, "兜底冷却按等级 clamp 到 0.6")
	d.call("tick", 0.2)
	check(events.size() == 2, "兜底冷却结束后再次触发")
