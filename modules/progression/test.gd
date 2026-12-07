extends "res://tests/testkit.gd"
## progression 兼容层自测：旧 API 保留，能力委托给 growth / mind。

const MODULE_PATH := "res://modules/progression/progression.gd"


class FakeGrowth extends RefCounted:
	var attrs: Dictionary = {}
	var sub: String = ""
	var calls: Array = []

	func attr_of(who: String, attr: String) -> float:
		if not attrs.has(who):
			return 0.0
		return float((attrs[who] as Dictionary).get(attr, 0.0))

	func add_attr(who: String, attr: String, delta: float, reason: String) -> bool:
		if not attrs.has(who):
			attrs[who] = {}
		(attrs[who] as Dictionary)[attr] = attr_of(who, attr) + delta
		calls.append([who, attr, delta, reason])
		return true

	func set_sub_class(_who: String, class_id: String) -> bool:
		if not sub.is_empty():
			return false
		sub = class_id
		return true

	func sub_class(_who: String) -> String:
		return sub

	func class_bonus_of(_who: String, key: String) -> float:
		if sub.is_empty():
			return 1.0 if ["buildCostMul","cropMul"].has(key) else 0.0
		var values := {"visibilityMul": 0.3, "cropMul": 1.2, "buildCostMul": 0.9}
		return float(values.get(key, 0.0))


class FakeMind extends RefCounted:
	var drains: Array = []

	func drain(who: String, amount: float, reason: String) -> bool:
		drains.append([who, amount, reason])
		return true


func _make(guishi: float = 20.0, with_waves: bool = true) -> Dictionary:
	var eco := FakeEconomy.new()
	eco.guishi = guishi
	var player := FakePlayer.new()
	player.set("_max_hp_val", 100.0)
	player.set("_hp_val", 100.0)
	var growth := FakeGrowth.new()
	var mind := FakeMind.new()
	var fakes := {
		"economy": eco, "player": player, "growth": growth, "mind": mind,
	}
	if with_waves:
		var waves = load("res://tests/fakes/fake_waves.gd").new()
		waves.previews = [{"wave": 1}, {"wave": 2}]
		fakes["waves"] = waves
	var game: Object = make_game([load(MODULE_PATH).new()], fakes)
	return {
		"game": game, "eco": eco, "player": player,
		"growth": growth, "mind": mind,
	}


func _capture(game: Object, event: String) -> Array:
	var out: Array = []
	game.bus().call("on", event, func(p: Dictionary) -> void: out.append(p))
	return out


func _entry(list: Array[Dictionary], stat: String) -> Dictionary:
	for entry: Dictionary in list:
		if str(entry.get("stat", "")) == stat:
			return entry
	return {}


func _run() -> void:
	_test_config()
	_test_cultivate()
	_test_look_back()
	_test_roles()


func _test_config() -> void:
	var ctx := _make()
	var prog: Object = ctx["game"].call("service", Services.PROGRESSION)
	check(prog != null, "progression 兼容服务仍注册")
	var list: Array[Dictionary] = prog.call("cultivation")
	check(list.size() == 3, "旧修行列表仍为 3 项")
	check(_entry(list, "bogus").is_empty(), "未知属性不在列表里")
	var atk := _entry(list, "attackDamage")
	check(is_equal_approx(float(atk.get("gain", 0.0)), 2.0), "attackDamage gain=2")
	check(is_equal_approx(float(atk.get("cost", 0.0)), 6.0), "attackDamage 初始 cost=6")
	check(int(atk.get("maxLevel", 0)) == 5, "attackDamage 上限 5")
	check(int(prog.call("level_of", "bogus")) == 0, "未知属性等级 0")
	check(is_equal_approx(float(prog.call("cost_of", "bogus")), 0.0), "未知属性 cost=0")
	check(int(prog.call("max_level_of", "bogus")) == 0, "未知属性上限 0")
	check(int(prog.call("uses_left")) == 3, "向后看初始 3 次")
	check(is_equal_approx(float(prog.call("hp_cost")), 20.0), "向后看代价 20 HP")
	check((prog.call("roles") as Array).is_empty(), "初始无副职业")
	check(is_equal_approx(float(prog.call("role_bonus", "buildCostMul")), 1.0), "乘性键默认 1.0")
	check(is_equal_approx(float(prog.call("role_bonus", "visibilityMul")), 0.0), "加性键默认 0.0")


func _test_cultivate() -> void:
	var ctx := _make(3.0)
	var game: Object = ctx["game"]
	var prog: Object = game.call("service", Services.PROGRESSION)
	var eco: Object = ctx["eco"]
	var growth: Object = ctx["growth"]
	var events := _capture(game, Events.PROGRESSION_CULTIVATED)
	check(not bool(prog.call("cultivate", "bogus")), "未知属性修行失败")
	check(is_equal_approx(float(eco.call("get_guishi")), 3.0), "未知属性不扣钱")
	check(not bool(prog.call("cultivate", "attackDamage")), "钱不够修行失败")
	check(int(prog.call("level_of", "attackDamage")) == 0, "钱不够等级不变")
	check(events.is_empty(), "失败不发事件")
	eco.call("add", 20.0)
	check(bool(prog.call("cultivate", "attackDamage")), "修行成功")
	check(is_equal_approx(float(eco.call("get_guishi")), 17.0), "扣 6 诡石")
	check(int(prog.call("level_of", "attackDamage")) == 1, "等级 +1")
	check(is_equal_approx(float(growth.call("attr_of", "player", "str")), 2.0), "力量进入新成长体系")
	check(growth.get("calls").size() == 1, "只委托 growth 一次")
	check(str((growth.get("calls")[0] as Array)[3]) == "legacy_cultivate", "委托带原因")
	check(events.size() == 1, "发出一次旧事件")
	var payload: Dictionary = events[0]
	check(str(payload.get("stat", "")) == "attackDamage", "事件 stat 正确")
	check(is_equal_approx(float(payload.get("value", 0.0)), 2.0), "事件 value 正确")
	check(is_equal_approx(float(payload.get("cost", 0.0)), 6.0), "事件 cost 正确")
	check(is_equal_approx(float(prog.call("cost_of", "attackDamage")), 10.0), "下一级 cost 递增")
	check(bool(prog.call("cultivate", "maxHp")), "修行生命成功")
	check(is_equal_approx(float(growth.call("attr_of", "player", "vit")), 5.0), "体质进入新成长体系")
	check(bool(prog.call("cultivate", "moveSpeed")), "修行移速成功")
	check(is_equal_approx(float(growth.call("attr_of", "player", "agi")), 0.5), "敏捷进入新成长体系")


func _test_look_back() -> void:
	var ctx := _make()
	var game: Object = ctx["game"]
	var prog: Object = game.call("service", Services.PROGRESSION)
	var player: Object = ctx["player"]
	var mind: Object = ctx["mind"]
	var events := _capture(game, Events.PROGRESSION_LOOKED_BACK)
	var max_before := float(player.call("max_hp"))
	var previews: Array = prog.call("look_back")
	check(previews.size() == 2, "返回 2 波预告")
	check(int((previews[0] as Dictionary).get("wave", -1)) == 1, "第一波 wave=1")
	check(int(prog.call("uses_left")) == 2, "次数减为 2")
	check(is_equal_approx(float(player.call("max_hp")), max_before - 20.0), "HP 上限永久 -20")
	check(mind.get("drains").size() == 1, "同时扣理智")
	check(is_equal_approx(float((mind.get("drains")[0] as Array)[1]), 20.0), "理智代价 20")
	check(events.size() == 1 and int((events[0] as Dictionary).get("usesLeft", -1)) == 2, "事件载荷 usesLeft")
	check(is_equal_approx(float((events[0] as Dictionary).get("hpCost", 0.0)), 20.0), "事件载荷 hpCost")
	for i: int in range(2):
		check(not (prog.call("look_back") as Array).is_empty(), "第 %d 次向后看成功" % (i + 2))
	check((prog.call("look_back") as Array).is_empty(), "第 4 次失败")
	check(events.size() == 3, "只发 3 次事件")

	var no_waves := _make(20.0, false)
	var prog3: Object = no_waves["game"].call("service", Services.PROGRESSION)
	check((prog3.call("look_back") as Array).is_empty(), "拿不到 waves 返回空")
	check(int(prog3.call("uses_left")) == 3, "拿不到 waves 不扣次数")


func _test_roles() -> void:
	var ctx := _make()
	var game: Object = ctx["game"]
	var prog: Object = game.call("service", Services.PROGRESSION)
	var eco: Object = ctx["eco"]
	var growth: Object = ctx["growth"]
	var events := _capture(game, Events.PROGRESSION_ROLE_LEARNED)
	check(not bool(prog.call("learn_role", "bogus")), "未知职能失败")
	check(bool(prog.call("learn_role", "nightwalker")), "学夜行者成功")
	check(is_equal_approx(float(eco.call("get_guishi")), 10.0), "扣 10 诡石")
	check(str(growth.call("sub_class", "player")) == "nightwalker", "映射成新副职业")
	check(prog.call("has_role", "nightwalker"), "has_role 命中")
	check((prog.call("roles") as Array).size() == 1, "roles 只有 1 项")
	check(is_equal_approx(float(prog.call("role_bonus", "visibilityMul")), 0.3), "视野加成映射到新职业")
	check(events.size() == 1 and str((events[0] as Dictionary).get("role", "")) == "nightwalker", "事件载荷 role")
	check(not bool(prog.call("learn_role", "nightwalker")), "副职业同时只能一个")
	check(not bool(prog.call("learn_role", "artificer")), "换副职业受新规则限制")
	check(is_equal_approx(float(eco.call("get_guishi")), 10.0), "换失败不扣钱")
