extends "res://tests/testkit.gd"
## progression 模块自测：修行属性、守夜人向后看、职能学习与事件载荷。
## 依赖服务全部用 tests/fakes 的假实现，不 import 真模块。

const MODULE_PATH := "res://modules/progression/progression.gd"


func _make_game(guishi: float = 10.0) -> Dictionary:
	var eco := FakeEconomy.new()
	eco.guishi = guishi
	var player := FakePlayer.new()
	# 抬高假玩家的 HP 上限，方便断言"每次正好扣 20"
	player.set("_max_hp_val", 100.0)
	player.set("_hp_val", 100.0)
	var waves: Object = load("res://tests/fakes/fake_waves.gd").new()
	var game: Object = make_game(
		[load(MODULE_PATH).new()],
		{"economy": eco, "player": player, "waves": waves}
	)
	return {"game": game, "eco": eco, "player": player, "waves": waves}


func _game_without_waves() -> Dictionary:
	var eco := FakeEconomy.new()
	eco.guishi = 10.0
	var player := FakePlayer.new()
	player.set("_max_hp_val", 100.0)
	player.set("_hp_val", 100.0)
	var game: Object = make_game(
		[load(MODULE_PATH).new()],
		{"economy": eco, "player": player}
	)
	return {"game": game, "eco": eco, "player": player}


func _capture(game: Object, event: String) -> Array:
	var out: Array = []
	var cb := func(payload: Dictionary) -> void:
		out.append(payload)
	game.bus().call("on", event, cb)
	return out


func _entry(list: Array[Dictionary], stat: String) -> Dictionary:
	for entry: Dictionary in list:
		if str(entry.get("stat", "")) == stat:
			return entry
	return {}


const OVERRIDE_CFG := {
	"cultivation": {
		"attackDamage": {"gain": 2, "baseCost": 6, "costStep": 4, "maxLevel": 5},
		"moveSpeed": {"gain": 0.5, "baseCost": 5, "costStep": 3, "maxLevel": 4},
		"maxHp": {"gain": 5, "baseCost": 8, "costStep": 5, "maxLevel": 5},
	},
	"lookBackUses": 3,
	"lookBackHpCost": 20,
	"lookBackWaves": 2,
	"roles": {
		"nightwalker": {"cost": 5, "bonusKey": "visibilityMul", "bonus": 0.3},
		"seer": {"cost": 5, "bonusKey": "visibilityMul", "bonus": 0.2},
	},
}


func _run() -> void:
	print("=== 修行：配置查询与默认值 ===")
	var ctx := _make_game()
	var game: Object = ctx["game"]
	var prog: Object = game.call("service", Services.PROGRESSION)
	var eco: Object = ctx["eco"]
	var player: Object = ctx["player"]
	check(prog != null, "progression 服务已注册")

	var list: Array[Dictionary] = prog.call("cultivation")
	check(list.size() == 3, "cultivation 列出 3 项属性")
	var atk := _entry(list, "attackDamage")
	check(not atk.is_empty(), "列表含 attackDamage")
	check(is_equal_approx(float(atk.get("gain", -1.0)), 2.0), "attackDamage gain=2")
	check(int(atk.get("level", -1)) == 0, "attackDamage 初始等级 0")
	check(is_equal_approx(float(atk.get("cost", -1.0)), 6.0), "attackDamage 初始 cost=6")
	check(int(atk.get("maxLevel", -1)) == 5, "attackDamage maxLevel=5")
	var spd := _entry(list, "moveSpeed")
	check(is_equal_approx(float(spd.get("gain", -1.0)), 0.5), "moveSpeed gain=0.5")
	check(is_equal_approx(float(spd.get("cost", -1.0)), 5.0), "moveSpeed 初始 cost=5")
	check(int(spd.get("maxLevel", -1)) == 4, "moveSpeed maxLevel=4")
	var hp := _entry(list, "maxHp")
	check(is_equal_approx(float(hp.get("gain", -1.0)), 5.0), "maxHp gain=5")
	check(is_equal_approx(float(hp.get("cost", -1.0)), 8.0), "maxHp 初始 cost=8")
	check(int(hp.get("maxLevel", -1)) == 5, "maxHp maxLevel=5")
	check(int(prog.call("level_of", "bogus")) == 0, "未知属性等级 0")
	check(is_equal_approx(float(prog.call("cost_of", "bogus")), 0.0), "未知属性 cost=0")
	check(int(prog.call("max_level_of", "bogus")) == 0, "未知属性上限 0")
	check(int(prog.call("uses_left")) == 3, "初始向后看 3 次")
	check(is_equal_approx(float(prog.call("hp_cost")), 20.0), "向后看代价 20 HP")
	check((prog.call("roles") as Array).is_empty(), "初始无职能")
	check(is_equal_approx(float(prog.call("role_bonus", "buildCostMul")), 1.0), "乘性键默认 1.0")
	check(is_equal_approx(float(prog.call("role_bonus", "visibilityMul")), 0.0), "加性键默认 0.0")

	print("=== 修行：失败不扣钱、不加属性、不发事件 ===")
	var cultivated := _capture(game, Events.PROGRESSION_CULTIVATED)
	var before := float(eco.call("get_guishi"))
	check(not bool(prog.call("cultivate", "bogus")), "未知属性修行失败")
	check(is_equal_approx(float(eco.call("get_guishi")), before), "未知属性不扣钱")
	check(cultivated.is_empty(), "未知属性不发事件")
	eco.guishi = 0.0
	check(not bool(prog.call("cultivate", "attackDamage")), "钱不够修行失败")
	check(int(prog.call("level_of", "attackDamage")) == 0, "钱不够等级不变")
	check(is_equal_approx(float(player.call("bonus_of", "attackDamage")), 0.0), "钱不够不加属性")
	check(cultivated.is_empty(), "钱不够不发事件")

	print("=== 修行：成功、扣钱、加属性、事件载荷 ===")
	eco.guishi = 10.0
	check(bool(prog.call("cultivate", "attackDamage")), "修行 attackDamage 成功")
	check(is_equal_approx(float(eco.call("get_guishi")), 4.0), "修行扣 6 诡石")
	check(is_equal_approx(float(player.call("bonus_of", "attackDamage")), 2.0), "永久属性 +2")
	check(int(prog.call("level_of", "attackDamage")) == 1, "等级变为 1")
	check(is_equal_approx(float(prog.call("cost_of", "attackDamage")), 10.0), "下一级 cost 递增到 10")
	check(cultivated.size() == 1, "发出一次 cultivation 事件")
	var payload: Dictionary = cultivated[0]
	check(str(payload.get("stat", "")) == "attackDamage", "事件载荷 stat=attackDamage")
	check(is_equal_approx(float(payload.get("value", -1.0)), 2.0), "事件载荷 value=2")
	check(is_equal_approx(float(payload.get("cost", -1.0)), 6.0), "事件载荷 cost=6")

	print("=== 修行：价格递增与满级 ===")
	eco.add(1000.0)
	var expected_costs := [10.0, 14.0, 18.0, 22.0]
	for i: int in range(expected_costs.size()):
		check(is_equal_approx(float(prog.call("cost_of", "attackDamage")), float(expected_costs[i])), "第 %d 次升级前 cost 正确" % (i + 2))
		check(bool(prog.call("cultivate", "attackDamage")), "第 %d 次升级成功" % (i + 2))
	check(int(prog.call("level_of", "attackDamage")) == 5, "达到 maxLevel 5")
	var before_max := float(eco.call("get_guishi"))
	check(not bool(prog.call("cultivate", "attackDamage")), "满级后修行失败")
	check(is_equal_approx(float(eco.call("get_guishi")), before_max), "满级不扣钱")
	check(is_equal_approx(float(player.call("bonus_of", "attackDamage")), 10.0), "累计永久属性 +10")
	check(cultivated.size() == 5, "满级时共发 5 次 cultivation 事件")

	print("=== 守夜人：向后看返回预告、扣 HP 上限、事件载荷 ===")
	var ctx2 := _make_game()
	var g2: Object = ctx2["game"]
	var p2: Object = g2.call("service", Services.PROGRESSION)
	var player2: Object = ctx2["player"]
	var waves2: Object = ctx2["waves"]
	# FakeWaves 的 previews 必须在 make_game 之后注入
	waves2.set("previews", [
		{"wave": 1, "count": 10, "kinds": ["ghost"]},
		{"wave": 2, "count": 12, "kinds": ["monkey_ghost"]},
		{"wave": 3, "count": 14, "kinds": ["ghost"]},
	])
	var looked := _capture(g2, Events.PROGRESSION_LOOKED_BACK)
	var max_before := float(player2.call("max_hp"))
	var previews: Array[Dictionary] = p2.call("look_back")
	check(previews.size() == 2, "向后看返回 lookBackWaves=2 波预告")
	check(int((previews[0] as Dictionary).get("wave", -1)) == 1, "预告第一波是 wave=1")
	check(int((previews[1] as Dictionary).get("wave", -1)) == 2, "预告第二波是 wave=2")
	check(int(p2.call("uses_left")) == 2, "次数减为 2")
	check(is_equal_approx(float(player2.call("max_hp")), max_before - 20.0), "HP 上限永久扣 20")
	check(looked.size() == 1, "发出一次 lookedBack 事件")
	var lp: Dictionary = looked[0]
	check(int(lp.get("usesLeft", -1)) == 2, "事件载荷 usesLeft=2")
	check(is_equal_approx(float(lp.get("hpCost", -1.0)), 20.0), "事件载荷 hpCost=20")

	print("=== 守夜人：拿不到服务 / 死亡时不扣次数 ===")
	var ctx3 := _game_without_waves()
	var g3: Object = ctx3["game"]
	var p3: Object = g3.call("service", Services.PROGRESSION)
	var player3: Object = ctx3["player"]
	var looked3 := _capture(g3, Events.PROGRESSION_LOOKED_BACK)
	var max3 := float(player3.call("max_hp"))
	var r3: Array[Dictionary] = p3.call("look_back")
	check(r3.is_empty(), "拿不到 waves 服务返回空数组")
	check(int(p3.call("uses_left")) == 3, "拿不到 waves 服务不扣次数")
	check(is_equal_approx(float(player3.call("max_hp")), max3), "拿不到 waves 服务不扣 HP")
	check(looked3.is_empty(), "拿不到 waves 服务不发事件")

	var ctx5 := _make_game()
	var p5: Object = ctx5["game"].call("service", Services.PROGRESSION)
	var player5: Object = ctx5["player"]
	player5.set("dead", true)
	check((p5.call("look_back") as Array).is_empty(), "玩家死亡时向后看失败")
	check(int(p5.call("uses_left")) == 3, "死亡时不扣次数")

	print("=== 守夜人：每局最多 3 次 ===")
	var ctx4 := _make_game()
	var p4: Object = ctx4["game"].call("service", Services.PROGRESSION)
	var waves4: Object = ctx4["waves"]
	waves4.set("previews", [{"wave": 1}, {"wave": 2}])
	var looked4 := _capture(ctx4["game"], Events.PROGRESSION_LOOKED_BACK)
	for i: int in range(3):
		check(not (p4.call("look_back") as Array).is_empty(), "第 %d 次向后看成功" % (i + 1))
	check((p4.call("look_back") as Array).is_empty(), "第 4 次向后看失败")
	check(int(p4.call("uses_left")) == 0, "次数归零")
	check(looked4.size() == 3, "只发 3 次 lookedBack 事件")
	check(int((looked4[2] as Dictionary).get("usesLeft", -1)) == 0, "最后一次事件 usesLeft=0")

	print("=== 职能：学习、重复、未知、钱不够 ===")
	var ctx6 := _make_game(10.0)
	var g6: Object = ctx6["game"]
	var p6: Object = g6.call("service", Services.PROGRESSION)
	var eco6: Object = ctx6["eco"]
	var learned := _capture(g6, Events.PROGRESSION_ROLE_LEARNED)
	check(bool(p6.call("learn_role", "nightwalker")), "学 nightwalker 成功")
	check(is_equal_approx(float(eco6.call("get_guishi")), 0.0), "学职能扣 10 诡石")
	check(bool(p6.call("has_role", "nightwalker")), "has_role 命中")
	check((p6.call("roles") as Array).size() == 1, "roles 列表有 1 项")
	check(str((p6.call("roles") as Array)[0]) == "nightwalker", "roles 列表内容正确")
	check(is_equal_approx(float(p6.call("role_bonus", "visibilityMul")), 0.3), "visibilityMul 加成 0.3")
	check(learned.size() == 1, "发出一次 roleLearned 事件")
	check(str((learned[0] as Dictionary).get("role", "")) == "nightwalker", "事件载荷 role=nightwalker")
	check(not bool(p6.call("learn_role", "nightwalker")), "重复学职能失败")
	check(is_equal_approx(float(eco6.call("get_guishi")), 0.0), "重复学不扣钱")
	check(learned.size() == 1, "重复学不发事件")
	check(not bool(p6.call("learn_role", "bogus")), "未知职能失败")
	check(not bool(p6.call("has_role", "bogus")), "未知职能未记录")
	eco6.add(14.0)
	check(bool(p6.call("learn_role", "artificer")), "学 artificer 成功")
	check(is_equal_approx(float(p6.call("role_bonus", "buildCostMul")), 0.9), "buildCostMul 加成 0.9")
	check((p6.call("roles") as Array).size() == 2, "已学 2 个职能")
	eco6.add(12.0)
	check(bool(p6.call("learn_role", "alchemist")), "学 alchemist 成功")
	check(is_equal_approx(float(p6.call("role_bonus", "cropMul")), 0.25), "cropMul 加成 0.25")
	check(is_equal_approx(float(p6.call("role_bonus", "buildCostMul")), 0.9), "其他加成键不受影响")
	check((p6.call("roles") as Array).size() == 3, "已学 3 个职能")

	var ctx7 := _make_game(0.0)
	var p7: Object = ctx7["game"].call("service", Services.PROGRESSION)
	check(not bool(p7.call("learn_role", "alchemist")), "钱不够学职能失败")
	check((p7.call("roles") as Array).is_empty(), "钱不够未记录职能")

	print("=== 职能：同键加成累加（配置覆盖） ===")
	var eco8 := FakeEconomy.new()
	eco8.guishi = 10.0
	var game8: Object = make_game(
		[load(MODULE_PATH).new()],
		{"economy": eco8},
		1,
		{"progression": OVERRIDE_CFG}
	)
	var p8: Object = game8.call("service", Services.PROGRESSION)
	check(bool(p8.call("learn_role", "nightwalker")), "覆盖配置：学 nightwalker")
	check(bool(p8.call("learn_role", "seer")), "覆盖配置：学 seer")
	check(is_equal_approx(float(p8.call("role_bonus", "visibilityMul")), 0.5), "同 bonusKey 的职能加成累加为 0.5")
