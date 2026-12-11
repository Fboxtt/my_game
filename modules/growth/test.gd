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
	# 稳定升级路线：新增断言（调用追加在文件末尾，既有断言零改动）
	_test_route_cap()
	_test_daily_study()
	_test_skill_points()
	_test_route_view_data()


# ---------- 稳定升级路线：新增断言（既有断言零改动） ----------

func _advance_to(target: int) -> void:
	while int(growth.call("level_of", "player")) < target:
		var lv := int(growth.call("level_of", "player"))
		growth.call("add_exp", "player", float(growth.call("exp_needed", lv)) + 1.0, "route_test")


func _test_route_cap() -> void:
	_fresh()
	var attrs_cfg: Dictionary = data().call("cfg", "attrs")
	check(int(attrs_cfg.get("levelCap", 0)) == 30, "路线配置：等级上限 30")
	check(is_equal_approx(float(attrs_cfg.get("expPower", 0.0)), 1.25), "路线配置：经验曲线 1.25")
	growth.call("add_exp", "player", 100000.0, "cap")
	check(int(growth.call("level_of", "player")) == 30, "A1：合法经验可推到 30 级")
	check(str(growth.call("realm_of", "player")) == "武帝", "A1：满级境界为武帝")
	check(int(growth.call("law_capacity_of", "player")) >= 5, "A1：武帝法则容量至少 5")
	var before := float(growth.call("exp_of", "player"))
	growth.call("add_exp", "player", 10000.0, "cap_overflow")
	check(int(growth.call("level_of", "player")) == 30, "A1：满级后等级不再增长")
	check(float(growth.call("exp_of", "player")) > before, "A1：满级后经验累积不回退")
	_fresh()
	_advance_to(25)
	check(str(growth.call("realm_of", "player")) == "武圣", "A1：25 级武圣")
	_advance_to(29)
	check(str(growth.call("realm_of", "player")) == "武圣", "A1：29 级仍是武圣")
	_advance_to(30)
	check(str(growth.call("realm_of", "player")) == "武帝", "A1：30 级武帝")


func _test_daily_study() -> void:
	_fresh()
	var eco: Object = root.get_node("Game").call("service", Services.ECONOMY)
	var gains: Array = []
	bus().call("on", Events.EXP_GAINED, func(p: Dictionary) -> void: gains.append(p))
	check(str(growth.call("study_status", "player")) == "ready", "A2：新档研习可用")
	var snapshot: Dictionary = growth.call("snapshot")
	check(snapshot.has("_study_day") and snapshot.has("_skill_ranks"), "存档：新字段自动进反射快照")
	var exp_before := float(growth.call("exp_of", "player"))
	var guishi_before := float(eco.call("get_guishi"))
	check(bool(growth.call("daily_study", "player")), "A2：首次研习成功")
	check(is_equal_approx(float(growth.call("exp_of", "player")) - exp_before, 15.0), "A2：研习给 15 经验")
	check(is_equal_approx(guishi_before - float(eco.call("get_guishi")), 3.0), "A2：研习花 3 诡石")
	check(gains.size() > 0 and str((gains.back() as Dictionary).get("source", "")) == "research", "A2：研习发 exp.gained(source=research)")
	check(gains.size() > 0 and is_equal_approx(float((gains.back() as Dictionary).get("amount", 0.0)), 15.0), "A2：研习 exp.gained.amount=15")
	exp_before = float(growth.call("exp_of", "player"))
	guishi_before = float(eco.call("get_guishi"))
	check(not bool(growth.call("daily_study", "player")), "A2：同日二次研习失败")
	check(is_equal_approx(float(growth.call("exp_of", "player")), exp_before), "A2：二次研习不加经验")
	check(is_equal_approx(float(eco.call("get_guishi")), guishi_before), "A2：二次研习不扣费")
	bus().call("emit", Events.DAY_STARTED, {"day": 2})
	check(str(growth.call("study_status", "player")) == "ready", "A2：次日研习标记重置")
	check(bool(growth.call("daily_study", "player")), "A2：次日可再次研习")
	bus().call("emit", Events.DAY_STARTED, {"day": 3})
	eco.call("set", "guishi", 0.0)
	exp_before = float(growth.call("exp_of", "player"))
	check(not bool(growth.call("daily_study", "player")), "A2：诡石不足研习失败")
	check(is_equal_approx(float(growth.call("exp_of", "player")), exp_before), "A2：扣费失败不发经验")
	check(str(growth.call("study_status", "player")) == "poor", "A2：不足时状态为 poor 且未置日标记")
	eco.call("add", 3.0)
	check(bool(growth.call("daily_study", "player")), "A2：补足诡石后同日仍可研习")
	growth.call("add_exp", "player", 100000.0, "cap_for_study")
	bus().call("emit", Events.DAY_STARTED, {"day": 4})
	eco.call("add", 10.0)
	check(str(growth.call("study_status", "player")) == "max", "A2：满级研习状态为 max")
	guishi_before = float(eco.call("get_guishi"))
	check(not bool(growth.call("daily_study", "player")), "A2：诡石充足时满级研习仍失败")
	check(is_equal_approx(float(eco.call("get_guishi")), guishi_before), "A2：满级研习不扣费")


func _test_skill_points() -> void:
	_fresh()
	check(int(growth.call("skill_rank_of", "player", "blueprint_sight")) == 0, "A3：开局技能 rank 为 0")
	check(not bool(growth.call("spend_skill_point", "player", "energy_efficiency")), "A3：Lv1 投 req5 技能失败")
	check(int(growth.call("skill_points_left", "player")) == 0, "A3：失败不扣技能点")
	growth.call("add_exp", "player", 40.0, "seed")
	check(int(growth.call("skill_points_left", "player")) == 1, "A3：升级给 1 技能点")
	var per_before := float(growth.call("attr_of", "player", "per"))
	var vision_before := float(growth.call("derived_of", "player", "vision"))
	check(bool(growth.call("spend_skill_point", "player", "blueprint_sight")), "A3：投主职业技能成功")
	check(int(growth.call("skill_rank_of", "player", "blueprint_sight")) == 1, "A3：技能 rank 升到 1")
	check(int(growth.call("skill_points_left", "player")) == 0, "A3：成功扣 1 技能点")
	check(is_equal_approx(float(growth.call("attr_of", "player", "per")) - per_before, 2.0), "A3：perRank=2 映射到属性")
	check(float(growth.call("derived_of", "player", "vision")) > vision_before, "A3：派生值随技能上升")
	check(is_equal_approx(float(growth.call("derived_of", "player", "vision")), 10.4), "A3：per+2 → vision 10.4")
	check(is_equal_approx(float(growth.call("derived_of", "player", "crit")), 0.058), "A3：per+2 → crit 0.058")
	check(not bool(growth.call("spend_skill_point", "player", "potion_brew")), "A3：非当前职业技能失败")
	growth.call("add_exp", "player", 5000.0, "more_points")
	check(bool(growth.call("spend_skill_point", "player", "blueprint_sight")), "A3：技能升到 rank 2")
	check(bool(growth.call("spend_skill_point", "player", "blueprint_sight")), "A3：技能升到 rank 3")
	check(int(growth.call("skill_rank_of", "player", "blueprint_sight")) == 3, "A3：rank 上限为 3")
	var points_before := int(growth.call("skill_points_left", "player"))
	check(not bool(growth.call("spend_skill_point", "player", "blueprint_sight")), "A3：满 rank 再投失败")
	check(int(growth.call("skill_points_left", "player")) == points_before, "A3：满 rank 失败不扣点")


func _test_route_view_data() -> void:
	_fresh()
	var attrs_cfg: Dictionary = data().call("cfg", "attrs")
	var realms: Array = attrs_cfg.get("realms", [])
	check(realms.size() == 7, "A4：路线表七个境界")
	check(int((realms[6] as Dictionary).get("min", 0)) == 30, "A4：武帝门槛与 levelCap 对齐")
	check(int((realms[6] as Dictionary).get("lawCapacity", 0)) == 5, "A4：武帝法则容量 5")
	var power := float(attrs_cfg.get("expPower", 1.5))
	check(is_equal_approx(float(growth.call("exp_needed", 9)), 40.0 * pow(9.0, power)), "A4：下一境界经验按曲线实时计算")
	_advance_to(9)
	check(str(growth.call("realm_of", "player")) == "武徒", "A4：Lv9 武徒，下一境界武王")
	var need_total := 0.0
	for k: int in range(9, 10):
		need_total += float(growth.call("exp_needed", k))
	need_total -= float(growth.call("exp_of", "player"))
	check(need_total > 0.0 and need_total <= float(growth.call("exp_needed", 9)), "A4：剩余经验可被路线区计算")
	var view: Dictionary = growth.call("route_view_data", "player")
	check(str(view.get("next_text", "")).contains("下一境界：武王（还差 1 级"), "A4：route_view_data Lv9 硬文案")
	check(int(view.get("levels_left", 0)) == 1, "A4：route_view_data 剩余 1 级")
	check(is_equal_approx(float(view.get("exp_left", -1.0)), need_total), "A4：route_view_data 经验与公式一致")
	check((view.get("lines") as Array).has(str(view.get("next_text", ""))), "A4：route_view_data lines 含路线行")
	check(str(view.get("stage", "")) == "前期", "A4：route_view_data 阶段字段")
	check(int(view.get("level_cap", 0)) == 30 and str(view.get("final_realm", "")) == "武帝", "A4：route_view_data 上限与终局字段")
	check(str(view.get("stage_line", "")) == "阶段目标：" + str(view.get("stage_text", "")), "A4：route_view_data stage_line 契约")
	check(int(view.get("attr_points", -1)) == 24 and int(view.get("skill_points", -1)) == 8, "A4：route_view_data 点数契约")
	check((view.get("lines") as Array).has("境界内进度 80%") and (view.get("lines") as Array).has("总路线进度 30%"), "A4：route_view_data 双进度条文案")
	_advance_to(10)
	check(str(growth.call("realm_of", "player")) == "武王", "A4：Lv10 武王，进入中期")
	_advance_to(19)
	check(str(growth.call("realm_of", "player")) == "武皇", "A4：Lv19 武皇")
	_advance_to(20)
	check(str(growth.call("realm_of", "player")) == "武尊", "A4：Lv20 武尊，进入后期")
	_advance_to(30)
	var max_view: Dictionary = growth.call("route_view_data", "player")
	check(str(max_view.get("next_text", "")).contains("已至武帝 · 路线完成"), "A4：route_view_data 满级文案")
	check(not bool(max_view.get("study_visible", true)), "A4：满级研习按钮隐藏")
	check(is_equal_approx(float(max_view.get("route_progress", 0.0)), 1.0), "A4：满级总路线进度 1")
	check(int(max_view.get("level_cap", 0)) == 30 and str(max_view.get("final_realm", "")) == "武帝", "A4：满级终局字段")
	check(str(max_view.get("study_state", "")) == "max" and not bool(max_view.get("study_enabled", true)), "A4：满级研习状态与禁用")
	check(str(max_view.get("study_button_text", "")) == "已满级", "A4：满级按钮文案契约")
	check(int(max_view.get("attr_points", -1)) == 87 and int(max_view.get("skill_points", -1)) == 29, "A4：满级点数契约")
	check((max_view.get("lines") as Array).has("境界内进度 100%") and (max_view.get("lines") as Array).has("总路线进度 100%"), "A4：满级双进度条文案")
