extends "res://tests/testkit.gd"
## growth 模块自测：属性叠加层硬门槛、经验等级、境界与职业。

const GrowthModule = preload("res://modules/growth/growth.gd")

var growth: Object
var player: FakePlayer


func _run() -> void:
	_test_baseline()
	_test_derived_and_events()
	_test_exp_and_level()
	_test_events()
	_test_realm_and_class()
	_test_tier_attrs()


func _fresh() -> void:
	player = FakePlayer.new()
	growth = GrowthModule.new()
	make_game([growth], {"player": player, "economy": FakeEconomy.new()})


func _test_baseline() -> void:
	_fresh()
	check(growth.call("attr_ids").size() == 5, "五项成长属性")
	check(is_equal_approx(growth.call("attr_of", "player", "vit"), 0.0), "开局属性全 0")
	check(is_equal_approx(growth.call("derived_of", "player", "maxHp"), 20.0), "硬门槛：HP 上限仍是基础 20")
	check(is_equal_approx(growth.call("derived_of", "player", "attackDamage"), 8.0), "硬门槛：近战伤害仍是 8")
	check(is_equal_approx(growth.call("derived_of", "player", "moveSpeed"), 4.0), "硬门槛：移速仍是 4")
	check(is_equal_approx(growth.call("derived_of", "player", "attackCooldown"), 0.8), "硬门槛：攻击间隔 0.8")
	check(is_equal_approx(growth.call("derived_of", "player", "maxSanity"), 100.0), "理智上限基础 100")
	check(is_equal_approx(growth.call("derived_of", "player", "crit"), 0.05), "暴击基础 5%")
	check(is_equal_approx(growth.call("derived_of", "player", "vision"), 10.0), "视野基础 10")
	check(is_equal_approx(float(player.bonuses.get("maxHp", 0.0)), 0.0), "属性全 0 时没有偷偷改玩家加成")
	check(growth.call("level_of", "player") == 1, "开局 1 级")
	check(is_equal_approx(growth.call("exp_needed", 1), 40.0), "1 级升级需要 40 经验")


func _test_derived_and_events() -> void:
	_fresh()
	var changes: Array = []
	bus().call("on", Events.ATTR_CHANGED, func(p: Dictionary) -> void: changes.append(p))
	check(not bool(growth.call("add_attr", "player", "vit", 0.0)), "0 变化不触发")
	check(bool(growth.call("add_attr", "player", "vit", 10.0)), "体质 +10 成功")
	check(changes.size() == 1, "发出 attr.changed")
	check(str(changes[0].get("attr", "")) == "vit" and is_equal_approx(float(changes[0].get("new", 0.0)), 10.0), "事件载荷 old/new 齐全")
	check(is_equal_approx(growth.call("derived_of", "player", "maxHp"), 40.0), "体质 10 → HP 40")
	check(is_equal_approx(float(player.bonuses.get("maxHp", 0.0)), 20.0), "派生加成同步到玩家")
	check(is_equal_approx(growth.call("derived_of", "player", "ailmentResist"), 0.1), "体质 10 → 异常抗性 10%")
	growth.call("add_attr", "player", "str", 10.0)
	check(is_equal_approx(growth.call("derived_of", "player", "attackDamage"), 10.4), "力量 10 → 伤害 10.4")
	growth.call("add_attr", "player", "agi", 10.0)
	check(is_equal_approx(growth.call("derived_of", "player", "moveSpeed"), 4.6), "敏捷 10 → 移速 4.6")
	check(absf(float(growth.call("derived_of", "player", "attackCooldown")) - 0.6666667) < 0.001, "敏捷 10 → 攻击间隔缩短")
	growth.call("add_attr", "player", "spi", 10.0)
	check(is_equal_approx(growth.call("derived_of", "player", "maxSanity"), 120.0), "精神 10 → 理智上限 120")
	check(is_equal_approx(growth.call("derived_of", "player", "sanityResist"), 0.1), "精神 10 → 精神抗性 10%")
	check(bool(growth.call("add_attr", "player", "spi", -5.0, "madness")), "疯狂扣精神允许负数")
	check(is_equal_approx(growth.call("attr_of", "player", "spi"), 5.0), "负向变更生效")


func _test_exp_and_level() -> void:
	_fresh()
	var ups: Array = []
	bus().call("on", Events.LEVEL_UP, func(p: Dictionary) -> void: ups.append(p))
	check(not bool(growth.call("add_exp", "player", 0.0)), "0 经验不触发")
	check(bool(growth.call("add_exp", "player", 40.0, "test")), "加经验成功")
	check(growth.call("level_of", "player") == 2, "满 40 升到 2 级")
	check(ups.size() == 1 and int(ups[0].get("level", 0)) == 2, "level.up 载荷带等级")
	check(int(ups[0].get("points", 0)) == 3, "每级 3 点属性点")
	check(growth.call("points_left", "player") == 3, "可分配点数累计")
	check(growth.call("skill_points_left", "player") == 1, "每级 1 技能点")
	check(not bool(growth.call("allocate", "player", "not_an_attr")), "未知属性不能加点")
	check(bool(growth.call("allocate", "player", "vit")), "分配属性点")
	check(growth.call("points_left", "player") == 2, "点数扣 1")
	var gain: float = float(growth.call("attr_of", "player", "vit"))
	check(gain >= 1.0, "建筑师加点至少 +1")
	check(growth.call("points_left", "player") == 2, "剩余点数正确")
	# 连升多级：40 + 40^1.5 + 80^1.5 ≈ 40+253+716
	growth.call("add_exp", "player", 1010.0, "bulk")
	check(growth.call("level_of", "player") >= 4, "大批量经验连升多级")
	check(growth.call("exp_of", "player") >= 0.0, "经验不会变成负数")


func _test_events() -> void:
	_fresh()
	growth.call("add_exp", "player", 40.0, "seed")
	var before := float(growth.call("exp_of", "player"))
	bus().call("emit", Events.MONSTER_KILLED, {"id": "m1", "kind": "monkey_ghost", "pos": Vector3.ZERO, "guishi": 1.0})
	check(is_equal_approx(float(growth.call("exp_of", "player")) - before, 5.0), "击杀 tier1 诡物给 5 经验")
	before = float(growth.call("exp_of", "player"))
	bus().call("emit", Events.CROP_HARVESTED, {"buildingId": "b1", "cropId": "mushroom", "yield": 2.0})
	check(is_equal_approx(float(growth.call("exp_of", "player")) - before, 3.0), "收获作物给 3 经验")
	before = float(growth.call("exp_of", "player"))
	bus().call("emit", Events.DAY_STARTED, {"day": 2})
	check(is_equal_approx(float(growth.call("exp_of", "player")) - before, 30.0), "撑过第 2 天给 30 经验")
	before = float(growth.call("exp_of", "player"))
	bus().call("emit", Events.ITEM_APPRAISED, {"itemId": "x", "grade": "blue"})
	check(is_equal_approx(float(growth.call("exp_of", "player")) - before, 12.0), "鉴定蓝色异宝给 12 经验")
	before = float(growth.call("exp_of", "player"))
	bus().call("emit", Events.QUEST_COMPLETED, {"questId": "q1", "reward": 5.0})
	check(float(growth.call("exp_of", "player")) - before > 0.0, "完成任务给经验")


func _test_realm_and_class() -> void:
	_fresh()
	check(str(growth.call("main_class", "player")) == "architect", "主职业固定建筑师")
	check(str(growth.call("sub_class", "player")).is_empty(), "开局无副职业")
	check(growth.call("class_ids").size() == 8, "八种职业")
	check(not bool(growth.call("set_sub_class", "player", "nightwalker")), "5 级前不能选副职业")
	check(is_equal_approx(growth.call("class_bonus_of", "player", "buildCostMul"), 0.9), "建筑师建造成本 0.9 倍")
	check(is_equal_approx(growth.call("class_bonus_of", "player", "cropMul"), 1.0), "乘性键无来源默认 1.0")
	check(is_equal_approx(growth.call("class_bonus_of", "player", "unknown"), 0.0), "加性键无来源默认 0")
	check(growth.call("law_capacity_of", "player") == 0, "凡躯无法则容量")
	growth.call("add_exp", "player", 5000.0, "grind")
	check(growth.call("level_of", "player") >= 10, "经验足够升到武王")
	check(str(growth.call("realm_of", "player")) == "武王" or str(growth.call("realm_of", "player")) == "武皇" or str(growth.call("realm_of", "player")) == "武尊", "境界随等级切换")
	check(growth.call("law_capacity_of", "player") >= 1, "武王起有法则容量")
	var changes: Array = []
	bus().call("on", Events.CLASS_CHANGED, func(p: Dictionary) -> void: changes.append(p))
	check(bool(growth.call("set_sub_class", "player", "nightwalker")), "5 级后可兼修副职业")
	check(changes.size() == 1 and str(changes[0].get("slot", "")) == "sub", "class.changed 载荷带槽位")
	var before := float(growth.call("exp_of", "player"))
	growth.call("add_exp", "player", 10.0, "sub_mul")
	check(is_equal_approx(float(growth.call("exp_of", "player")) - before, 15.0), "副职业经验需求 ×1.5")
	check(growth.call("class_growth_of", "player", "agi") > 1.0, "主副职业成长倍率叠加")


func _test_tier_attrs() -> void:
	_fresh()
	var t1: Dictionary = growth.call("tier_attrs", 1)
	var t5: Dictionary = growth.call("tier_attrs", 5)
	check(is_equal_approx(float(t1.get("vit", 1.0)), 0.0), "tier1 属性全 0，不改变现有怪物")
	check(is_equal_approx(float(t5.get("vit", 0.0)), 30.0), "tier5 体质 30")
	check(is_equal_approx(float(t5.get("spi", 0.0)), 14.0), "tier5 精神 14")
