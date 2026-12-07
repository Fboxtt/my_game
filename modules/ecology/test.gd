extends "res://tests/testkit.gd"
## ecology 模块自测。

var eco: Object
var game: Object


func _run() -> void:
	game = make_game([EcologyModule.new()])
	eco = game.call("service", Services.ECOLOGY)
	check(eco != null, "ecology 服务已注册")

	# 初始侵染为 0
	var p := Vector3(0, 0, 0)
	check(is_equal_approx(eco.call("corruption_at", p), 0.0), "初始侵染度 0")
	check(str(eco.call("tier_name_at", p)) == "净土", "初始是净土")

	# 五档边界
	check(int(eco.call("tier_index", 0.0)) == 0, "0 -> 净土")
	check(int(eco.call("tier_index", 1.0)) == 1, "1 -> 微侵染")
	check(int(eco.call("tier_index", 25.0)) == 1, "25 -> 微侵染")
	check(int(eco.call("tier_index", 26.0)) == 2, "26 -> 侵染")
	check(int(eco.call("tier_index", 60.0)) == 2, "60 -> 侵染")
	check(int(eco.call("tier_index", 61.0)) == 3, "61 -> 深侵染")
	check(int(eco.call("tier_index", 85.0)) == 3, "85 -> 深侵染")
	check(int(eco.call("tier_index", 86.0)) == 4, "86 -> 诡域")
	check(int(eco.call("tier_index", 100.0)) == 4, "100 -> 诡域")

	# 来源增量
	check(is_equal_approx(eco.call("source_delta", "bloodMist"), 20.0), "血雾 +20")
	check(is_equal_approx(eco.call("source_delta", "corpsePile"), 15.0), "尸堆 +15")
	check(is_equal_approx(eco.call("source_delta", "sacrifice"), 10.0), "献祭 +10")

	# 增减与夹取
	var v := float(eco.call("add_corruption", p, 30.0, "test"))
	check(is_equal_approx(v, 30.0), "加 30 侵染")
	check(str(eco.call("tier_name_at", p)) == "侵染", "30 -> 侵染档")
	v = float(eco.call("add_corruption", p, 200.0, "test"))
	check(is_equal_approx(v, 100.0), "夹取到 100")
	v = float(eco.call("add_corruption", p, -50.0, "test"))
	check(is_equal_approx(v, 50.0), "减少侵染")

	# 诡火净化：范围内归零
	eco.call("purify", p, 8.0)
	check(is_equal_approx(eco.call("corruption_at", p), 0.0), "净化后归零")

	# 物种定义
	check(eco.call("species_ids").size() == 8, "8 个物种")
	var rabbit: Dictionary = eco.call("species_def", "rabbit")
	check(not rabbit.is_empty(), "兔定义存在")
	check(str(rabbit.get("mutantForm", "")) == "animal_mutant_rabbit", "兔变异形态")
	check(str(rabbit.get("ghostForm", "")) == "monster_ghost_rabbit", "兔诡异化形态")
	check(eco.call("mutants").size() == 8, "8 个变异生物")
	check(eco.call("plants").size() == 6, "6 个变异植物")
	check(eco.call("ghostified").size() == 2, "2 个诡异化生物")

	# 超凡食物链：8 种变异生物里 3 种噬诡（鸦/犬/蛇）
	var hunt_count := 0
	var muts: Dictionary = eco.call("mutants")
	for id: String in muts.keys():
		var d: Dictionary = muts[id]
		if str(d.get("diet", "")) == "huntGhost":
			hunt_count += 1
	check(hunt_count == 3, "3 种噬诡变异生物（食物链核心）")
	check(str((muts["animal_mutant_crow"] as Dictionary).get("effect", "")) == "lightning", "噬诡鸦雷亲和")

	# 三条路：净土下存活
	var far := Vector3(200, 0, 200)
	var r: Dictionary = eco.call("resolve_creature", "rabbit", far)
	check(str(r.get("outcome", "")) == "survive", "净土生物存活")

	# 生吃诡物中毒
	var pen: Dictionary = eco.call("raw_ghost_penalty")
	check(int(pen.get("hp", 0)) == -10, "生吃诡物 HP-10")
	check(int(pen.get("sanity", 0)) == -5, "生吃诡物 理智-5")

	# 屠宰理智分级
	var san: Dictionary = eco.call("slaughter_sanity")
	check(int(san.get("normal", 0)) == -3, "正常屠宰 -3")
	check(int(san.get("mutant", 0)) == -5, "变异屠宰 -5")
	check(int(san.get("spirit", 0)) == -8, "灵智屠宰 -8")

	# 格子存储
	check(eco.call("cell_count") > 0, "侵染格子已创建")
