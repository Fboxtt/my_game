extends "res://tests/testkit.gd"
## livestock 模块自测。

var ls: Object
var game: Object


func _run() -> void:
	game = make_game([LivestockModule.new()])
	ls = game.call("service", Services.LIVESTOCK)
	check(ls != null, "livestock 服务已注册")

	# 建养殖场
	check(bool(ls.call("create_pen", "pen1", "chicken")), "建鸡舍")
	check(not bool(ls.call("create_pen", "pen1", "chicken")), "重复 id 拒绝")
	check(int(ls.call("pen_count")) == 1, "1 个养殖场")
	var p: Dictionary = ls.call("pen", "pen1")
	check(str(p.get("species", "")) == "chicken", "养殖场物种鸡")
	check(int(p.get("count", 0)) == 1, "初始 1 只")

	# 投喂
	check(bool(ls.call("feed", "pen1", 2.0)), "投喂成功")
	check(is_equal_approx(float((ls.call("pen", "pen1") as Dictionary).get("feed", 0)), 3.0), "饱食提升到 3")
	check(not bool(ls.call("feed", "nope", 1.0)), "不存在的养殖场拒绝")

	# 收取产出（需先推进一天，age=1，鸡每日产蛋）
	game.call("service", Services.LIVESTOCK).call("_on_day_started", {"day": 2})
	var prod: Dictionary = ls.call("collect", "pen1")
	check(str(prod.get("item", "")) == "egg", "鸡产蛋")
	check(int(prod.get("amount", 0)) >= 1, "产出数量≥1")

	# 繁殖：喂饱并推进到 age>=2
	ls.call("feed", "pen1", 6.0)
	for d in range(3, 6):
		game.call("service", Services.LIVESTOCK).call("_on_day_started", {"day": d})
	var p2: Dictionary = ls.call("pen", "pen1")
	check(int(p2.get("count", 0)) >= 2, "繁殖后数量增加")

	# 屠宰
	var sl: Dictionary = ls.call("slaughter", "pen1", 1, "normal")
	check(int(sl.get("meat", 0)) == 2, "屠宰得 2 肉")
	check(int(sl.get("bone", 0)) == 1, "屠宰得 1 骨")
	check(int(sl.get("sanityCost", 0)) < 0, "屠宰扣理智")
	var invalid: Dictionary = ls.call("slaughter", "nope", 1)
	check(invalid.is_empty(), "不存在的养殖场屠宰返回空")

	# 命名提高代价
	ls.call("create_pen", "pen2", "wolf")
	ls.call("name_pen", "pen2")
	var sl2: Dictionary = ls.call("slaughter", "pen2", 1, "spirit")
	check(int(sl2.get("sanityCost", 0)) <= -10, "灵智+命名屠宰代价更大")

	# 超凡食物链
	var eat: Dictionary = ls.call("eat_meat", "mutant", "fire", 5)
	check(str(eat.get("effect", "")) == "fire", "吃变异肉得火亲和")
	check(int(ls.call("affinity_of", "fire")) == 5, "火亲和累计 5")
	check(int(ls.call("affinity_today", "fire")) == 1, "今日火亲和 1 次")

	# 每日限次
	ls.call("eat_meat", "mutant", "fire", 5)
	ls.call("eat_meat", "mutant", "fire", 5)
	ls.call("eat_meat", "mutant", "fire", 5)
	check(int(ls.call("affinity_today", "fire")) == 3, "火亲和限次 3")
	var limited: Dictionary = ls.call("eat_meat", "mutant", "fire", 5)
	check(str(limited.get("effect", "")) == "limit", "超过日限返回 limit")

	# 噬诡亲和
	ls.call("eat_meat", "ghostEater")
	check(int(ls.call("affinity_of", "law")) >= 2, "噬诡肉得法则亲和")

	# 生吃诡物中毒
	var raw: Dictionary = ls.call("eat_meat", "rawGhost")
	check(int(raw.get("hp", 0)) == -10, "生吃诡物 HP-10")
	check(int(raw.get("sanity", 0)) == -5, "生吃诡物 理智-5")

	# 新的一天重置今日亲和
	game.call("service", Services.LIVESTOCK).call("_on_day_started", {"day": 10})
	check(int(ls.call("affinity_today", "fire")) == 0, "新的一天亲和次数清零")
