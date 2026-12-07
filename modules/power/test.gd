extends "res://tests/testkit.gd"
## power 模块自测：元素亲和/抗性、伤害、附着与反应、法则序列与代价、诡物属性。

const PowerModule = preload("res://modules/power/power.gd")

## 局部假类：不碰 tests/fakes/。
class FakeGrowth extends RefCounted:
	var capacity := 0
	func law_capacity_of(_who: String) -> int:
		return capacity

class FakeMind extends RefCounted:
	var san := 100.0
	var allow := true
	var drain_calls := 0
	var last_amount := 0.0
	var last_reason := ""
	func drain(_who: String, amount: float, reason: String) -> bool:
		drain_calls += 1
		last_amount = amount
		last_reason = reason
		if not allow:
			return false
		san -= amount
		return true
	func restore(_who: String, amount: float) -> void:
		san += amount

var power: Object
var growth_fake: FakeGrowth
var mind_fake: FakeMind


func _run() -> void:
	_test_baseline()
	_test_affinity_resist()
	_test_apply_and_events()
	_test_reactions()
	_test_laws()
	_test_law_effects()
	_test_monsters()


func _fresh(capacity: int = 0) -> void:
	power = PowerModule.new()
	growth_fake = FakeGrowth.new()
	growth_fake.capacity = capacity
	mind_fake = FakeMind.new()
	make_game([power], {"growth": growth_fake, "mind": mind_fake})


func _test_baseline() -> void:
	_fresh()
	var ids: Array[String] = power.call("elements")
	check(ids.size() == 5, "五元素列表")
	check(ids[0] == "fire" and ids[1] == "water" and ids[2] == "electric" and ids[3] == "poison" and ids[4] == "grass", "元素 ID 顺序正确")
	check(str(power.call("element_name", "electric")) == "雷", "元素中文名")
	check(power.call("damage_of", 10.0, "p", "m", "fire") == 10.0, "硬门槛：亲和抗性为 0 时伤害严格等于 base")
	check(power.call("damage_of", 7.5, "p", "m", "water") == 7.5, "硬门槛：任意基础值不被改写")
	check(str(power.call("reaction_of", "fire", "fire")) == "", "同元素无反应")
	check(power.call("law_sequence", "p", "burning") == 0, "开局无法则序列")
	check(power.call("law_capacity", "p") == 0, "开局无容量")


func _test_affinity_resist() -> void:
	_fresh()
	power.call("add_affinity", "p", "fire", 50.0)
	check(is_equal_approx(power.call("affinity", "p", "fire"), 50.0), "亲和度累加")
	check(is_equal_approx(power.call("damage_of", 10.0, "p", "m", "fire"), 15.0), "亲和 +50% → 伤害 15")
	power.call("set_resist", "m", "fire", 0.25)
	check(is_equal_approx(power.call("resist", "m", "fire"), 0.25), "抗性写入")
	check(is_equal_approx(power.call("damage_of", 10.0, "p", "m", "fire"), 11.25), "25% 抗性减伤")
	power.call("set_resist", "m", "fire", -0.5)
	check(is_equal_approx(power.call("resist", "m", "fire"), -0.5), "负抗性=弱点")
	check(is_equal_approx(power.call("damage_of", 10.0, "p", "m", "fire"), 22.5), "弱点受到 150% 伤害")
	power.call("set_resist", "m", "fire", 0.99)
	check(is_equal_approx(power.call("resist", "m", "fire"), 0.9), "抗性封顶 0.9")
	check(is_equal_approx(power.call("damage_of", 10.0, "p", "m", "fire"), 1.5), "封顶后仍留 10% 保底伤害")
	power.call("set_resist", "m", "fire", -2.0)
	check(is_equal_approx(power.call("resist", "m", "fire"), -1.0), "弱点下限 -1.0")
	check(is_equal_approx(power.call("damage_of", 10.0, "p", "m", "fire"), 30.0), "弱点伤害下限 200%")
	power.call("add_affinity", "p", "fire", 100.0)
	check(is_equal_approx(power.call("affinity", "p", "fire"), 100.0), "亲和度封顶 100")
	check(is_equal_approx(power.call("affinity", "nobody", "water"), 0.0), "未知角色亲和为 0")
	check(is_equal_approx(power.call("resist", "m", "water"), 0.0), "未知元素抗性为 0")


func _test_apply_and_events() -> void:
	_fresh()
	var applied: Array = []
	var reacted: Array = []
	bus().call("on", Events.ELEMENT_APPLIED, func(p: Dictionary) -> void: applied.append(p))
	bus().call("on", Events.ELEMENT_REACTED, func(p: Dictionary) -> void: reacted.append(p))

	var first: Dictionary = power.call("apply", "p", "m", "fire", 10.0)
	check(is_equal_approx(float(first.get("damage", -1.0)), 10.0), "首次附着伤害等于基础")
	check(str(first.get("reaction", "x")) == "", "首次附着无反应")
	check(int(first.get("stacks", 0)) == 1, "首次附着 1 层")
	check(applied.size() == 1, "发出 element.applied")
	check(str(applied[0].get("target", "")) == "m" and str(applied[0].get("element", "")) == "fire" and int(applied[0].get("stacks", 0)) == 1, "element.applied 载荷 target/element/stacks 齐全")

	var second: Dictionary = power.call("apply", "p", "m", "fire", 10.0)
	check(int(second.get("stacks", 0)) == 2, "重复施加累加层数")
	check(power.call("stacks_of", "m", "fire") == 2, "层数可从状态读取")
	check(applied.size() == 2 and int(applied[1].get("stacks", 0)) == 2, "第二次事件带 2 层")

	var third: Dictionary = power.call("apply", "p", "m", "grass", 10.0)
	check(str(third.get("reaction", "")) == "燎原", "火+草触发燎原")
	check(int(third.get("stacks", 0)) == 1, "新元素从 1 层开始")
	check(reacted.size() == 1, "发出 element.reacted")
	check(str(reacted[0].get("a", "")) == "fire" and str(reacted[0].get("b", "")) == "grass", "element.reacted 载荷 a/b 正确")
	check(str(reacted[0].get("reaction", "")) == "燎原", "element.reacted 载荷 reaction 正确")
	check(applied.size() == 3, "反应不替代附着事件")
	var fourth: Dictionary = power.call("apply", "p", "m", "fire", 10.0)
	check(str(fourth.get("reaction", "")) == "燎原", "反应查表对称（草+火）")


func _test_reactions() -> void:
	_fresh()
	check(str(power.call("reaction_of", "fire", "grass")) == "燎原", "火+草 燎原")
	check(str(power.call("reaction_of", "grass", "fire")) == "燎原", "燎原对称")
	check(str(power.call("reaction_of", "fire", "poison")) == "爆燃", "火+毒 爆燃")
	check(str(power.call("reaction_of", "poison", "fire")) == "爆燃", "爆燃对称")
	check(str(power.call("reaction_of", "fire", "water")) == "蒸汽", "火+水 蒸汽")
	check(str(power.call("reaction_of", "water", "electric")) == "感电", "水+雷 感电")
	check(str(power.call("reaction_of", "electric", "water")) == "感电", "感电对称")
	check(str(power.call("reaction_of", "water", "poison")) == "毒沼", "水+毒 毒沼")
	check(str(power.call("reaction_of", "electric", "poison")) == "蚀骨", "雷+毒 蚀骨")
	check(str(power.call("reaction_of", "poison", "grass")) == "毒藤", "毒+草 毒藤")
	check(str(power.call("reaction_of", "grass", "water")) == "催生", "草+水 催生")
	check(str(power.call("reaction_of", "water", "grass")) == "催生", "催生对称")
	check(str(power.call("reaction_of", "fire", "unknown")) == "", "未知元素无反应")
	power.call("apply", "p", "m", "water", 10.0)
	var result: Dictionary = power.call("apply", "p", "m", "grass", 10.0)
	check(str(result.get("reaction", "")) == "催生", "施加路径：水+草催生")


func _test_laws() -> void:
	_fresh(0)
	power.call("add_affinity", "p", "fire", 100.0)
	check(not bool(power.call("unlock_law", "p", "burning")), "容量 0 时不能解锁法则")

	_fresh(1)
	power.call("add_affinity", "p", "fire", 50.0)
	check(not bool(power.call("unlock_law", "p", "burning")), "亲和不足不能解锁法则")

	_fresh(1)
	power.call("add_affinity", "p", "fire", 100.0)
	mind_fake.allow = false
	check(not bool(power.call("unlock_law", "p", "burning")), "理智扣除失败不能解锁法则")
	check(mind_fake.drain_calls == 1, "尝试解锁时调用 mind.drain")
	check(is_equal_approx(mind_fake.last_amount, 15.0), "法则理智代价 15")
	check(mind_fake.last_reason == "law", "理智扣除原因带 law")

	_fresh(1)
	var unlocked: Array = []
	bus().call("on", Events.LAW_UNLOCKED, func(p: Dictionary) -> void: unlocked.append(p))
	power.call("add_affinity", "p", "fire", 100.0)
	check(bool(power.call("unlock_law", "p", "burning")), "条件齐全时解锁成功")
	check(power.call("law_sequence", "p", "burning") == 1, "首次解锁序列 1")
	check(bool(power.call("has_law", "p", "burning", 1)), "has_law 命中序列 1")
	check(not bool(power.call("has_law", "p", "burning", 2)), "未解锁序列 2")
	check(unlocked.size() == 1, "发出 law.unlocked")
	check(str(unlocked[0].get("who", "")) == "p" and str(unlocked[0].get("law", "")) == "burning" and int(unlocked[0].get("sequence", 0)) == 1, "law.unlocked 载荷 who/law/sequence 齐全")
	check(is_equal_approx(mind_fake.san, 85.0), "解锁成功后理智扣 15")
	check(not bool(power.call("unlock_law", "p", "burning")), "重复解锁被拒绝")
	check(not bool(power.call("unlock_law", "p", "not_a_law")), "未知法则不能解锁")


func _test_law_effects() -> void:
	_fresh(3)
	power.call("add_affinity", "p", "fire", 100.0)
	check(bool(power.call("unlock_law", "p", "burning")), "容量足够推进序列 1")
	check(is_equal_approx(power.call("law_bonus", "p", "elementMul"), 0.1), "序列 1 效果 0.1")
	check(bool(power.call("unlock_law", "p", "burning")), "再次解锁推进序列 2")
	check(power.call("law_sequence", "p", "burning") == 2, "当前序列 2")
	check(bool(power.call("has_law", "p", "burning", 2)), "has_law 命中序列 2")
	check(not bool(power.call("has_law", "p", "burning", 3)), "序列 3 尚未解锁")
	check(is_equal_approx(power.call("law_bonus", "p", "elementMul"), 0.6), "序列效果累加 0.1+0.5")
	check(is_equal_approx(power.call("law_bonus", "p", "burning"), 0.6), "按法则 ID 也能取加成")
	check(is_equal_approx(power.call("law_bonus", "p", "unknown_key"), 0.0), "未知效果键返回 0")
	power.call("add_affinity", "p", "water", 100.0)
	check(bool(power.call("unlock_law", "p", "flow")), "第二条法则可解锁")
	check(is_equal_approx(power.call("law_bonus", "p", "flowMul"), 0.1), "不同法则的效果键独立累加")
	check(is_equal_approx(power.call("law_bonus", "p", "bonus"), 0.7), "多法则效果合计")
	check(str(power.call("law_element", "burning")) == "fire", "燃烧对应火元素")
	check(str(power.call("law_name", "flow")) == "流动", "法则中文名")


func _test_monsters() -> void:
	_fresh()
	check(str(power.call("element_of_monster", "monkey_ghost")) == "", "猴头鬼无元素")
	check(str(power.call("element_of_monster", "flesh_worm")) == "electric", "肉虫诡雷元素")
	check(str(power.call("element_of_monster", "fake_person_ghost")) == "poison", "伪人鬼毒元素")
	check(str(power.call("element_of_monster", "ghost_king")) == "fire", "诡王火元素")
	check(str(power.call("element_of_monster", "unknown")) == "", "未知诡物无元素")
	check(is_equal_approx(power.call("monster_resist_of", "fake_person_ghost", "fire"), -0.5), "伪人鬼怕火（负抗性）")
	check(is_equal_approx(power.call("monster_resist_of", "fake_person_ghost", "poison"), 0.6), "伪人鬼抗毒")
	check(is_equal_approx(power.call("monster_resist_of", "monkey_ghost", "fire"), 0.0), "未配置抗性默认 0")
	check(is_equal_approx(power.call("monster_resist_of", "unknown", "fire"), 0.0), "未知诡物抗性默认 0")
	check(str(power.call("element_name", "poison")) == "毒", "毒元素中文名")
