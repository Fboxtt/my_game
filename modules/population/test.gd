extends "res://tests/testkit.gd"
## 人口社交自测：人口容量、分组、饱食度、领主等级、标签、士气、叛离。


func _run() -> void:
	_test_population()
	_test_satiety()
	_test_lord_and_groups()
	_test_tags_and_morale()
	_test_defection()
	_test_social_attrs()


func _game() -> Object:
	return make_game([PopulationModule.new()], {}, 1)


func _p(game: Object) -> Object:
	return game.call("service", Services.POPULATION)


func _test_population() -> void:
	print("=== 人口：容量与成员 ===")
	var game := _game()
	var p := _p(game)
	check(p != null, "population 服务已注册")
	check(int(p.call("population")) == 0, "初始人口 0")
	check(int(p.call("capacity")) >= 2, "有基础容量")
	check(bool(p.call("add_member", "n1")), "加入成员 n1 成功")
	check(int(p.call("population")) == 1, "人口 1")
	check(not bool(p.call("add_member", "n1")), "重复加入失败")
	p.call("set_capacity_bonus", 3)
	check(int(p.call("capacity")) >= 5, "容量加成生效")
	check(bool(p.call("add_member", "n2", "warrior")), "等级 1 不能进战士组，回退平民")
	check(str(p.call("group_of", "n2")) == "civilian", "未解锁组回退平民")
	p.call("remove_member", "n1", "test")
	check(int(p.call("population")) == 1, "移除成员成功")


func _test_satiety() -> void:
	print("=== 人口：饱食度与属性倍率 ===")
	var game := _game()
	var p := _p(game)
	p.call("add_member", "w1")
	check(is_equal_approx(float(p.call("satiety", "w1")), 100.0), "初始饱食度 100")
	var full_mul := float(p.call("attr_mul", "w1"))
	check(full_mul > 1.0, "满饱食度属性倍率 >1")
	check(int(p.call("satiety_tier", "w1").get("threshold", 0)) == 1 or float(p.call("satiety_tier", "w1").get("mul", 0)) > 1.0, "满饱食度是饱足档")
	var grain_before := float(p.call("daily_grain"))
	check(grain_before > 0.0, "日耗粮 >0")
	p.call("drain_day")
	check(float(p.call("satiety", "w1")) < 100.0, "一天后饱食度下降")
	check(bool(p.call("feed", "w1", 20.0)), "喂食成功")
	var low_mul := float(p.call("attr_mul", "w1"))
	check(low_mul <= full_mul, "喂食未超限")
	# 低饱食度倍率下降
	p.set("_members", {"w1": {"group": "civilian", "satiety": 20.0, "lowDays": 0}})
	check(float(p.call("attr_mul", "w1")) < full_mul, "低饱食度属性倍率下降")


func _test_lord_and_groups() -> void:
	print("=== 人口：领主等级与分组解锁 ===")
	var game := _game()
	var p := _p(game)
	check(int(p.call("lord_level")) == 1, "初始领主 1 级")
	var g1: Array = p.call("unlocked_groups")
	check(g1.size() == 1 and str(g1[0]) == "civilian", "1 级只解锁平民组")
	check(bool(p.call("set_lord_level", 3)), "升到 3 级成功")
	var g3: Array = p.call("unlocked_groups")
	check(g3.size() >= 3, "3 级解锁多个分组")
	check(not bool(p.call("set_lord_level", 9)), "超出范围失败")
	p.call("add_member", "a1", "warrior")
	check(str(p.call("group_of", "a1")) == "warrior", "3 级可加入战士组")
	check(bool(p.call("set_group", "a1", "medic")), "切换到医疗组成功")
	check(float(p.call("group_cap", "civilian")) < float(p.call("group_cap", "warrior")), "平民饱食度上限低于战士")


func _test_tags_and_morale() -> void:
	print("=== 人口：印象标签与士气 ===")
	var game := _game()
	var p := _p(game)
	check(bool(p.call("add_tag", "仁慈")), "添加仁慈标签成功")
	check(bool(p.call("has_tag", "仁慈")), "标签生效")
	check(not bool(p.call("add_tag", "仁慈")), "重复标签失败")
	check(not bool(p.call("add_tag", "nonexistent")), "未知标签失败")
	# 勇敢标签涨士气
	var before := float(p.call("morale"))
	p.call("set_social_attrs", 0.0, 10.0)  # 士气上限 70
	p.call("add_tag", "勇敢")
	check(float(p.call("morale")) > before, "勇敢标签涨士气")
	p.call("add_morale", -100.0)
	check(float(p.call("morale")) < 40.0, "士气可降到低位")
	check(float(p.call("morale_mul")) < 1.0, "低士气降低属性倍率")


func _test_defection() -> void:
	print("=== 人口：低饱食度叛离 ===")
	var game := _game()
	var p := _p(game)
	p.call("add_member", "d1")
	# 连续 2 天饱食度低于阈值 → 叛离
	p.call("drain_day")
	var s1 := float(p.call("satiety", "d1"))
	check(s1 < 100.0, "第一天饱食度下降")
	# 强制拉低到阈值以下
	p.set("_members", {"d1": {"group": "civilian", "satiety": 10.0, "lowDays": 1}})
	bus().call("emit", Events.DAY_STARTED, {"day": 3})
	check(int(p.call("population")) == 0, "连续低饱食度后叛离")


func _test_social_attrs() -> void:
	print("=== 人口：魅力与领导力 ===")
	var game := _game()
	var p := _p(game)
	check(is_equal_approx(float(p.call("affinity_gain", 10.0)), 10.0), "魅力 0 时好感无加成")
	p.call("set_social_attrs", 20.0, 10.0)
	check(float(p.call("affinity_gain", 10.0)) > 10.0, "魅力提升好感获取")
	check(float(p.call("recruit_success", 0.5)) > 0.5, "魅力提升招募成功率")
	check(float(p.call("morale_cap")) > 50.0, "领导力提升士气上限")
	var low_base := float(p.call("defect_threshold"))
	p.call("set_social_attrs", 40.0, 10.0)
	check(float(p.call("defect_threshold")) > low_base, "魅力提高叛离阈值（更忠诚）")
