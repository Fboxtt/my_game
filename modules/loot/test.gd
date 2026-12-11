extends "res://tests/testkit.gd"
## loot 模块自测：掉落概率、品级、背包、出售、确定性。

const FIXED_CFG := {
	"grades": [{"id": "white", "name": "白", "weight": 1.0, "value": 2.0}],
	"dropChance": {"monkey_ghost": 1.0},
	"defaultChance": 0.0,
	"items": [{"id": "test_item", "name": "测试异宝", "grade": "white", "kinds": []}],
}


func _make_loot_game(cfg: Dictionary = FIXED_CFG, seed_value: int = 7) -> Object:
	var eco := FakeEconomy.new()
	return make_game([LootModule.new()], {"economy": eco}, seed_value, {"loot": cfg})


func _kill(game: Object, kind: String, id: String) -> void:
	game.bus().call("emit", Events.MONSTER_KILLED, {
		"id": id, "kind": kind, "pos": Vector3(3, 0, 3), "guishi": 1.0,
	})


func _run() -> void:
	print("=== 异宝：掉落与事件 ===")
	var game := _make_loot_game()
	var loot: Object = game.call("service", Services.LOOT)
	var eco: Object = game.call("service", Services.ECONOMY)
	check(loot != null, "loot 服务已注册")

	var dropped: Array = []
	var record := func(payload: Dictionary) -> void:
		dropped.append(payload)
	bus().call("on", Events.LOOT_DROPPED, record)

	_kill(game, "monkey_ghost", "m1")
	check(int(loot.call("count")) == 1, "必掉配置下击杀掉一件")
	check(dropped.size() == 1, "发出一次 loot.dropped")
	if dropped.size() > 0:
		var p: Dictionary = dropped[0]
		var fields_ok := (
			p.has("id") and p.has("itemId") and p.has("name") and p.has("grade")
			and p.has("monsterKind") and p.has("pos")
		)
		check(fields_ok, "事件载荷字段齐全")
		check(str(p.get("name", "")) == "测试异宝", "事件带物品名")
	check(str(loot.call("best_grade")) == "white", "best_grade 返回最高品级")
	check(int(loot.call("count_by_grade", "white")) == 1, "按品级计数正确")

	_kill(game, "unknown", "m2")
	check(int(loot.call("count")) == 1, "未配置掉率的诡物不掉（默认 0）")

	print("=== 异宝：出售入账 ===")
	var before := float(eco.call("get_guishi"))
	var item_id := str((loot.call("items") as Array)[0]["id"])
	check(bool(loot.call("sell", item_id)), "出售成功")
	check(is_equal_approx(float(eco.call("get_guishi")), before + 2.0), "按品级基础价入账 2")
	check(int(loot.call("count")) == 0, "出售后背包清空")
	check(str(loot.call("best_grade")).is_empty(), "空背包 best_grade 为空")
	check(not bool(loot.call("sell", item_id)), "重复出售失败")

	print("=== 异宝：品级顺序与确定性 ===")
	var raw := FileAccess.get_file_as_string("res://data/config/loot.json")
	var real_cfg: Dictionary = JSON.parse_string(raw)
	var real_game := _make_loot_game(real_cfg, 9)
	var loot2: Object = real_game.call("service", Services.LOOT)
	loot2._items["fake_rainbow"] = {"id": "fake_rainbow", "grade": "rainbow", "name": "七彩"}
	loot2._items["fake_green"] = {"id": "fake_green", "grade": "green", "name": "绿"}
	check(str(loot2.call("best_grade")) == "rainbow", "七彩高于绿")

	var a: Array[String] = _roll_sequence(42)
	var b: Array[String] = _roll_sequence(42)
	check(a == b, "同种子掉落序列一致")
	check(a.size() > 0 and a[0] != "", "真实数据下能抽出物品")

	print("=== 异宝：真实掉率非零（LOOT-VIZ） ===")
	var chances: Dictionary = real_cfg.get("dropChance", {})
	check(not chances.is_empty(), "dropChance 有条目")
	var any_nonzero := false
	for k: Variant in chances.keys():
		if float(chances[k]) > 0.0:
			any_nonzero = true
		check(float(chances[k]) > 0.0, "dropChance[%s] 非零（%.2f）" % [str(k), float(chances[k])])
	check(any_nonzero, "至少一条 dropChance > 0")
	check(float(real_cfg.get("defaultChance", 0.0)) > 0.0,
		"defaultChance 非零（%.2f）" % float(real_cfg.get("defaultChance", 0.0)))
	# 品级权重不能全 0，否则永远抽不出掉落
	var grades: Array = real_cfg.get("grades", [])
	var weight_sum := 0.0
	for g: Dictionary in grades:
		weight_sum += float(g.get("weight", 0.0))
	check(weight_sum > 0.0, "品级权重总和 > 0（%.2f）" % weight_sum)


func _roll_sequence(seed_value: int) -> Array[String]:
	var game := _make_loot_game(data().call("cfg", "loot"), seed_value)
	var loot: Object = game.call("service", Services.LOOT)
	for i: int in range(20):
		_kill(game, "monkey_ghost", "m%d" % i)
	var result: Array[String] = []
	for entry: Dictionary in loot.call("items"):
		result.append(str(entry.get("itemId", "")))
	return result
