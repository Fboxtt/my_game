extends "res://tests/testkit.gd"
## 农田模块自测：种植、生长、尸体施肥、收获、升级保留作物。

func _run() -> void:
	_test_place_and_plant()
	_test_grow_and_harvest()
	_test_fertilize()
	_test_upgrade_and_remove()
	_test_invalid_input()


func _farm_game() -> Object:
	var eco := FakeEconomy.new()
	return make_game([FarmModule.new()], {"economy": eco})


func _add_farm(game: Object, id: String = "f1", level: int = 1) -> void:
	bus().call("emit", Events.BUILDING_PLACED, {
		"id": id, "defId": "farm", "pos": Vector3(8, 0, 8), "level": level,
	})


func _test_place_and_plant() -> void:
	print("=== 农田：放置与种植 ===")
	var game := _farm_game()
	var eco: Object = game.call("service", Services.ECONOMY)
	_add_farm(game)
	var farm: Object = game.call("service", Services.FARM)
	check(farm != null, "farm 服务已注册")
	check((farm.call("plots", "f1") as Array).size() == 4, "1 级农田 4 块地")
	check(is_equal_approx(float(eco.call("get_guishi")), 10.0), "放置农田不在这里扣钱")

	var before := float(eco.call("get_guishi"))
	check(bool(farm.call("plant", "f1")), "种下默认作物")
	check(is_equal_approx(float(eco.call("get_guishi")), before - 2.0), "猴头菇种子扣 2 诡石")
	var states: Array = farm.call("plots", "f1")
	check(str((states[0] as Dictionary).get("cropId", "")) == "mushroom", "第一块种上猴头菇")
	check(is_equal_approx(float((states[0] as Dictionary).get("progress", 0.0)), 0.0), "刚开始进度 0")


func _test_grow_and_harvest() -> void:
	print("=== 农田：生长与收获 ===")
	var game := _farm_game()
	var eco: Object = game.call("service", Services.ECONOMY)
	_add_farm(game)
	var farm: Object = game.call("service", Services.FARM)
	var ready: Array = []
	bus().call("on", Events.CROP_READY, func(p: Dictionary) -> void: ready.append(p))
	var harvested: Array = []
	bus().call("on", Events.CROP_HARVESTED, func(p: Dictionary) -> void: harvested.append(p))

	farm.call("plant", "f1")
	game.call("step", 10.0)
	var states: Array = farm.call("plots", "f1")
	check(is_equal_approx(float((states[0] as Dictionary).get("progress", 0.0)), 1.0 / 3.0),
		"10 秒长 1/3（30 秒成熟）")
	check(int(farm.call("ready_count", "f1")) == 0, "还没熟")

	game.call("step", 20.0)
	check(int(farm.call("ready_count", "f1")) == 1, "30 秒后成熟")
	check(ready.size() == 1, "发出一次 crop.ready")
	if ready.size() > 0:
		var p: Dictionary = ready[0]
		check(p.has("buildingId") and p.has("cropId"), "crop.ready 载荷字段齐全")

	game.call("step", 5.0)
	check(ready.size() == 1, "成熟后不重复发 crop.ready")
	var before := float(eco.call("get_guishi"))
	var result: Dictionary = farm.call("harvest", "f1")
	check(str(result.get("cropId", "")) == "mushroom", "收获猴头菇")
	check(is_equal_approx(float(result.get("yield", 0.0)), 5.0), "产量 5 诡石")
	check(is_equal_approx(float(eco.call("get_guishi")), before + 5.0), "收获入账")
	check(harvested.size() == 1, "发出 crop.harvested")
	check(int(farm.call("ready_count", "f1")) == 0, "收获后地块空了")
	check(farm.call("harvest", "f1").is_empty(), "没有成熟的作物可收")


func _test_fertilize() -> void:
	print("=== 农田：尸体施肥 ===")
	var game := _farm_game()
	_add_farm(game)
	var farm: Object = game.call("service", Services.FARM)
	farm.call("plant", "f1")
	check(not bool(farm.call("fertilize", "f1")), "没有尸体时施肥失败")

	bus().call("emit", Events.MONSTER_KILLED, {
		"id": "m1", "kind": "monkey_ghost", "pos": Vector3.ZERO, "guishi": 1.0,
	})
	check(int(farm.call("corpse_count")) == 1, "击杀得到 1 具尸体")
	game.call("step", 10.0)
	check(bool(farm.call("fertilize", "f1")), "施肥成功")
	check(int(farm.call("corpse_count")) == 0, "尸体被消耗")
	var states: Array = farm.call("plots", "f1")
	check(is_equal_approx(float((states[0] as Dictionary).get("progress", 0.0)), 1.0 / 3.0 + 0.4),
		"进度加 40%")
	game.call("step", 8.0)
	check(int(farm.call("ready_count", "f1")) == 1, "施肥后提前成熟")


func _test_upgrade_and_remove() -> void:
	print("=== 农田：升级保留作物、拆除清理 ===")
	var game := _farm_game()
	_add_farm(game)
	var farm: Object = game.call("service", Services.FARM)
	farm.call("plant", "f1")
	game.call("step", 5.0)

	bus().call("emit", Events.BUILDING_UPGRADED, {"id": "f1", "defId": "farm", "level": 2})
	check((farm.call("plots", "f1") as Array).size() == 9, "2 级农田 9 块地")
	var states: Array = farm.call("plots", "f1")
	check(str((states[0] as Dictionary).get("cropId", "")) == "mushroom", "升级保留已有作物")
	check(float((states[0] as Dictionary).get("progress", 0.0)) > 0.0, "升级保留生长进度")

	print("=== 农田：拆除 ===")
	bus().call("emit", Events.BUILDING_REMOVED, {"id": "f1"})
	check((farm.call("plots", "f1") as Array).is_empty(), "拆除后地块清空")


func _test_invalid_input() -> void:
	print("=== 农田：异常输入 ===")
	var game := _farm_game()
	_add_farm(game)
	var farm: Object = game.call("service", Services.FARM)
	check(not bool(farm.call("plant", "nonexistent")), "不存在的农田种不了")
	check(not bool(farm.call("plant", "f1", "no_such_crop")), "不存在的作物种不了")
	check(farm.call("harvest", "nonexistent").is_empty(), "不存在的农田收不了")
	check((farm.call("plots", "nonexistent") as Array).is_empty(), "不存在的农田没有地块")

	# 用光诡石后种不了
	var eco: Object = game.call("service", Services.ECONOMY)
	eco.call("spend", 10.0)
	check(not bool(farm.call("plant", "f1")), "余额不足种不了")
