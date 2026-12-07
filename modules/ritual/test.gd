extends "res://tests/testkit.gd"
## ritual 模块自测：尸体、三种献祭奖励、事件载荷、铜管计数与自动修复。
## 随机分支用 ScriptedRng 注入确定的 next() 序列，避免依赖真实随机导致偶发失败。

## 可控随机：只替换 next()，由用例给出精确的抽样序列。
class ScriptedRng extends Rng:
	var values: Array[float] = []
	var index: int = 0

	func _init(seq: Array[float] = []) -> void:
		super._init(1)
		values = seq

	func next() -> float:
		if index < values.size():
			var v: float = values[index]
			index += 1
			return v
		return 0.99


const FIXED_CFG := {
	"corpseChance": 1.0,
	"rewards": {"guishi": 60.0, "item": 25.0, "blueprint": 15.0},
	"guishiMin": 2,
	"guishiMax": 6,
	"itemPool": ["ghost_skin", "guishi_shard", "mushroom_seed"],
	"blueprintPool": ["heaven_stone"],
	"copperPipeRepairInterval": 15.0,
	"copperPipeDefId": "copper_pipe",
}

const ITEM_IDS := ["ghost_skin", "guishi_shard", "mushroom_seed"]
const BLUEPRINT_IDS := ["heaven_stone"]


func _make_game(cfg: Dictionary = FIXED_CFG, seed_value: int = 1) -> Object:
	var eco := FakeEconomy.new()
	var items := FakeItems.new()
	for id in ITEM_IDS:
		items.add_def(str(id))
	for id in BLUEPRINT_IDS:
		items.add_def(str(id))
	var fire := FakeFire.new()
	return make_game(
		[load("res://modules/ritual/ritual.gd").new()],
		{"economy": eco, "items": items, "fire": fire},
		seed_value,
		{"ritual": cfg}
	)


func _inject_rng(game: Object, seq: Array[float]) -> void:
	game.set("rng", ScriptedRng.new(seq))


func _kill(game: Object, id: String) -> void:
	game.bus().call("emit", Events.MONSTER_KILLED, {
		"id": id, "kind": "monkey_ghost", "pos": Vector3.ZERO, "guishi": 0.0,
	})


func _place(game: Object, id: String, def_id: String) -> void:
	game.bus().call("emit", Events.BUILDING_PLACED, {
		"id": id, "defId": def_id, "pos": Vector3.ZERO, "level": 1,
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
	print("=== 祭塔：服务与尸体 ===")
	var game := _make_game()
	var ritual: Object = game.call("service", Services.RITUAL)
	check(ritual != null, "ritual 服务已注册")
	check(int(ritual.call("corpses")) == 0, "初始尸体为 0")

	_kill(game, "m1")
	check(int(ritual.call("corpses")) == 1, "corpseChance=1 时击杀留下 1 具尸体")
	_kill(game, "m2")
	_kill(game, "m3")
	check(int(ritual.call("corpses")) == 3, "连续击杀累计尸体为 3")

	var no_corpse_cfg := FIXED_CFG.duplicate()
	no_corpse_cfg["corpseChance"] = 0.0
	var g0 := _make_game(no_corpse_cfg)
	var r0: Object = g0.call("service", Services.RITUAL)
	_kill(g0, "m0")
	check(int(r0.call("corpses")) == 0, "corpseChance=0 时击杀不留尸体")

	print("=== 祭塔：献祭诡石 ===")
	var g1 := _make_game()
	var r1: Object = g1.call("service", Services.RITUAL)
	var e1: Object = g1.call("service", Services.ECONOMY)
	var sac1: Array = _capture(g1, Events.RITUAL_SACRIFICED)
	_kill(g1, "m1")
	_inject_rng(g1, [0.1, 0.0])
	var before1 := float(e1.call("get_guishi"))
	var res1 := r1.call("sacrifice") as Dictionary
	check(str(res1.get("kind", "")) == "guishi", "权重 0.1 抽中 guishi")
	check(str(res1.get("reward", "")) == "guishi", "guishi 奖励是字符串 guishi")
	check(is_equal_approx(float(res1.get("amount", -1.0)), 2.0), "guishi 数量取 guishiMin=2")
	check(is_equal_approx(float(e1.call("get_guishi")), before1 + 2.0), "economy.add 入账 2")
	check(int(r1.call("corpses")) == 0, "献祭消耗 1 具尸体")
	check(sac1.size() == 1, "发出一次 ritual.sacrificed")
	var p1 := sac1[0] as Dictionary
	check(p1.has("kind") and p1.has("reward") and p1.has("amount"), "事件载荷字段齐全")
	check(str(p1.get("kind", "")) == "guishi", "事件 kind 正确")
	check(str(p1.get("reward", "")) == "guishi", "事件 reward 正确")
	check(is_equal_approx(float(p1.get("amount", -1.0)), 2.0), "事件 amount 正确")

	print("=== 祭塔：献祭物品 ===")
	var g2 := _make_game()
	var r2: Object = g2.call("service", Services.RITUAL)
	var it2: Object = g2.call("service", Services.ITEMS)
	var e2: Object = g2.call("service", Services.ECONOMY)
	var sac2: Array = _capture(g2, Events.RITUAL_SACRIFICED)
	_kill(g2, "m1")
	_inject_rng(g2, [0.7, 0.0])
	var before2 := float(e2.call("get_guishi"))
	var res2 := r2.call("sacrifice") as Dictionary
	check(str(res2.get("kind", "")) == "item", "权重 0.7 抽中 item")
	check(str(res2.get("reward", "")) == "ghost_skin", "物品奖励取 itemPool 首项")
	check(is_equal_approx(float(res2.get("amount", -1.0)), 1.0), "物品奖励 amount=1")
	check(int(it2.call("count_of", "ghost_skin")) == 1, "items.grant 发放 ghost_skin")
	check(is_equal_approx(float(e2.call("get_guishi")), before2), "物品献祭不改诡石")
	check(sac2.size() == 1 and str((sac2[0] as Dictionary).get("reward", "")) == "ghost_skin", "物品事件带 itemId")

	print("=== 祭塔：献祭蓝图 ===")
	var g3 := _make_game()
	var r3: Object = g3.call("service", Services.RITUAL)
	var it3: Object = g3.call("service", Services.ITEMS)
	var sac3: Array = _capture(g3, Events.RITUAL_SACRIFICED)
	_kill(g3, "m1")
	_inject_rng(g3, [0.9, 0.0])
	var res3 := r3.call("sacrifice") as Dictionary
	check(str(res3.get("kind", "")) == "blueprint", "权重 0.9 抽中 blueprint")
	check(str(res3.get("reward", "")) == "heaven_stone", "蓝图奖励取 blueprintPool 首项")
	check(is_equal_approx(float(res3.get("amount", -1.0)), 1.0), "蓝图奖励 amount=1")
	check(int(it3.call("count_of", "heaven_stone")) == 1, "items.grant 发放 heaven_stone")
	check(sac3.size() == 1 and str((sac3[0] as Dictionary).get("kind", "")) == "blueprint", "蓝图事件 kind 正确")

	print("=== 祭塔：尸体不足 ===")
	var g4 := _make_game()
	var r4: Object = g4.call("service", Services.RITUAL)
	var sac4: Array = _capture(g4, Events.RITUAL_SACRIFICED)
	var res4 := r4.call("sacrifice") as Dictionary
	check(res4.is_empty(), "无尸体时 sacrifice 返回空字典")
	check(sac4.is_empty(), "无尸体时不发事件")
	check(int(r4.call("corpses")) == 0, "无尸体时尸体数不变")

	print("=== 祭塔：铜管计数 ===")
	var g5 := _make_game()
	var r5: Object = g5.call("service", Services.RITUAL)
	check(int(r5.call("copper_pipe_count")) == 0, "初始铜管数为 0")
	_place(g5, "p1", "copper_pipe")
	check(int(r5.call("copper_pipe_count")) == 1, "放置铜管后计数为 1")
	_place(g5, "p2", "copper_pipe")
	check(int(r5.call("copper_pipe_count")) == 2, "再放一根铜管计数为 2")
	_place(g5, "b1", "fire")
	check(int(r5.call("copper_pipe_count")) == 2, "放置非铜管不影响计数")
	_remove(g5, "p1")
	check(int(r5.call("copper_pipe_count")) == 1, "拆除铜管后计数为 1")
	_remove(g5, "b1")
	check(int(r5.call("copper_pipe_count")) == 1, "拆除非铜管不影响铜管计数")
	_remove(g5, "missing")
	check(int(r5.call("copper_pipe_count")) == 1, "拆除不存在的建筑不影响计数")

	print("=== 祭塔：无铜管不修 ===")
	var g6 := _make_game()
	var r6: Object = g6.call("service", Services.RITUAL)
	var f6: Object = g6.call("service", Services.FIRE)
	var rep6: Array = _capture(g6, Events.RITUAL_REPAIRED)
	f6.call("add_fire", "f1")
	f6.set("damaged", {"f1": true})
	r6.call("tick", 20.0)
	check((f6.get("auto_repaired") as Array).is_empty(), "无铜管时 tick 不自动修复")
	check(rep6.is_empty(), "无铜管时不发 ritual.repaired")

	print("=== 祭塔：有铜管定期修复 ===")
	var g7 := _make_game()
	var r7: Object = g7.call("service", Services.RITUAL)
	var f7: Object = g7.call("service", Services.FIRE)
	var rep7: Array = _capture(g7, Events.RITUAL_REPAIRED)
	f7.call("add_fire", "f1")
	f7.call("add_fire", "f2")
	f7.set("damaged", {"f1": true})
	_place(g7, "p1", "copper_pipe")
	r7.call("tick", 15.0)
	check((f7.get("auto_repaired") as Array).size() == 1, "到期只修复损坏的火")
	check((f7.get("auto_repaired") as Array)[0] == "f1", "修复的是损坏的 f1")
	check(not bool(f7.call("is_damaged", "f1")), "修复后 f1 不再损坏")
	check(not bool(f7.call("is_damaged", "f2")), "未损坏的 f2 保持原样")
	check(rep7.size() == 1, "发出一次 ritual.repaired")
	check(str((rep7[0] as Dictionary).get("fireId", "")) == "f1", "修复事件带 fireId")
	r7.call("tick", 15.0)
	check((f7.get("auto_repaired") as Array).size() == 1, "重复 tick 不重复修复")
	check(rep7.size() == 1, "重复 tick 不重复发事件")

	var dmg := f7.get("damaged") as Dictionary
	dmg["f2"] = true
	r7.call("tick", 15.0)
	check((f7.get("auto_repaired") as Array).size() == 2, "新损坏的火在下个周期被修复")
	check(rep7.size() == 2, "第二次修复再发一次事件")
	check(str((rep7[1] as Dictionary).get("fireId", "")) == "f2", "第二次事件 fireId=f2")

	dmg["f1"] = true
	_remove(g7, "p1")
	r7.call("tick", 15.0)
	check((f7.get("auto_repaired") as Array).size() == 2, "拆除铜管后不再修复")
