class_name PowerModule
extends Module
## 元素与法则：五元素亲和/抗性、元素反应、法则序列与代价。
##
## 设计依据 docs/CHARACTER_STATS.md 第 6/7 节：
##   - 元素伤害 = 基础 × (1 + 亲和/100) × (1 - 抗性)，亲和与抗性为 0 时严格等于基础值
##   - 抗性 0~90%，允许负值=弱点（下限 -100%）
##   - 元素组合触发反应，草+水 = 催生
##   - 法则由元素亲和满 100 开启，序列 1~5，容量取 growth，代价扣理智
##
## 对外服务：Services.POWER
## 取用服务：growth（法则容量）、mind（法则理智代价）
## 发出事件：element.applied / element.reacted / law.unlocked
## 订阅事件：无

## 法则序列上限。
const MAX_SEQUENCE := 5

var _cfg: Dictionary = {}
var _cfg_elements: Array[String] = []
var _cfg_reactions: Dictionary = {}
var _cfg_laws: Dictionary = {}
var _cfg_monster_elements: Dictionary = {}
var _cfg_monster_resist: Dictionary = {}
var _resist_cap: float = 0.9
var _law_sanity_cost: float = 15.0
var _affinity_for_law: float = 100.0

## who -> {element: affinity}
var _affinities: Dictionary = {}
## who -> {element: resist}
var _resists: Dictionary = {}
## target -> {element: stacks}
var _stacks: Dictionary = {}
## target -> 最近一次附着的元素（用于反应判定）
var _active: Dictionary = {}
## who -> {law: 已解锁到的序列}
var _unlocked: Dictionary = {}


func _init() -> void:
	module_name = Services.POWER


func setup(game: Object) -> void:
	super.setup(game)
	game.register_service(Services.POWER, self)
	_cfg = game.data().call("cfg", "power")
	_cfg_elements.clear()
	for value: Variant in _cfg.get("elements", []):
		_cfg_elements.append(str(value))
	_cfg_reactions = _cfg.get("reactions", {})
	_cfg_laws = _cfg.get("laws", {})
	_cfg_monster_elements = _cfg.get("monsterElements", {})
	_cfg_monster_resist = _cfg.get("monsterResist", {})
	_resist_cap = float(_cfg.get("resistCap", 0.9))
	_law_sanity_cost = float(_cfg.get("lawSanityCost", 15.0))
	_affinity_for_law = float(_cfg.get("affinityForLaw", 100.0))
	_reset()


func _reset() -> void:
	_affinities.clear()
	_resists.clear()
	_stacks.clear()
	_active.clear()
	_unlocked.clear()


# ---------- 基础定义 ----------

## 五元素 ID 列表。
func elements() -> Array[String]:
	return _cfg_elements.duplicate()


## 元素中文名。
func element_name(element: String) -> String:
	var names: Dictionary = _cfg.get("elementNames", {})
	return str(names.get(element, ""))


# ---------- 亲和与抗性 ----------

func affinity(who: String, element: String) -> float:
	if not _affinities.has(who):
		return 0.0
	return float((_affinities[who] as Dictionary).get(element, 0.0))


## 增减亲和度，取值固定在 0~100。
func add_affinity(who: String, element: String, delta: float) -> void:
	if not _affinities.has(who):
		_affinities[who] = {}
	var bag: Dictionary = _affinities[who]
	bag[element] = clampf(float(bag.get(element, 0.0)) + delta, 0.0, 100.0)


## 抗性：负值=弱点，上限由配置 resistCap 决定（默认 90%）。
func resist(who: String, element: String) -> float:
	if not _resists.has(who):
		return 0.0
	return clampf(float((_resists[who] as Dictionary).get(element, 0.0)), -1.0, _resist_cap)


func set_resist(who: String, element: String, value: float) -> void:
	if not _resists.has(who):
		_resists[who] = {}
	(_resists[who] as Dictionary)[element] = clampf(value, -1.0, _resist_cap)


## base × (1 + 亲和/100) × (1 - 抗性)。两者为 0 时严格返回 base。
func damage_of(base: float, who: String, target: String, element: String) -> float:
	var aff := affinity(who, element)
	var res := resist(target, element)
	if is_equal_approx(aff, 0.0) and is_equal_approx(res, 0.0):
		return base
	return base * (1.0 + aff / 100.0) * (1.0 - res)


# ---------- 元素附着与反应 ----------

## 施加元素：累加层数、发 element.applied；与已有元素能反应时再发 element.reacted。
func apply(who: String, target: String, element: String, base: float) -> Dictionary:
	var damage := damage_of(base, who, target, element)
	if not _stacks.has(target):
		_stacks[target] = {}
	var bag: Dictionary = _stacks[target]
	var stacks := int(bag.get(element, 0)) + 1
	bag[element] = stacks
	game.bus().call("emit", Events.ELEMENT_APPLIED, {
		"target": target, "element": element, "stacks": stacks,
	})

	var a := str(_active.get(target, ""))
	var reaction := ""
	if a != element and not a.is_empty():
		reaction = reaction_of(a, element)
	if reaction.is_empty():
		for other: String in _cfg_elements:
			if other == element or int(bag.get(other, 0)) <= 0:
				continue
			reaction = reaction_of(other, element)
			if not reaction.is_empty():
				a = other
				break
	_active[target] = element

	if not reaction.is_empty():
		game.bus().call("emit", Events.ELEMENT_REACTED, {
			"target": target, "a": a, "b": element, "reaction": reaction,
		})
		return {"damage": damage, "reaction": reaction, "stacks": stacks}
	return {"damage": damage, "reaction": "", "stacks": stacks}


## 某目标身上某元素的层数。
func stacks_of(target: String, element: String) -> int:
	if not _stacks.has(target):
		return 0
	return int((_stacks[target] as Dictionary).get(element, 0))


## 对称查表：返回反应中文名，无反应返回空串。
func reaction_of(a: String, b: String) -> String:
	if a.is_empty() or b.is_empty() or a == b:
		return ""
	var direct := str(_cfg_reactions.get(a + "+" + b, ""))
	if not direct.is_empty():
		return direct
	return str(_cfg_reactions.get(b + "+" + a, ""))


# ---------- 法则 ----------

## 已解锁到的序列（0 表示未解锁）。
func law_sequence(who: String, law: String) -> int:
	if not _unlocked.has(who):
		return 0
	return int((_unlocked[who] as Dictionary).get(law, 0))


func has_law(who: String, law: String, sequence: int) -> bool:
	return sequence > 0 and law_sequence(who, law) >= sequence


## 法则容量取 growth.law_capacity_of；growth 缺席时按 0 处理。
func law_capacity(who: String) -> int:
	var growth: Object = game.call("service", Services.GROWTH)
	if growth == null or not growth.has_method("law_capacity_of"):
		return 0
	return int(growth.call("law_capacity_of", who))


## 亲和满值、容量足够、未解锁过该序列、且理智扣除成功，才推进一个序列。
func unlock_law(who: String, law: String) -> bool:
	var spec: Dictionary = _cfg_laws.get(law, {})
	if spec.is_empty():
		return false
	var element := str(spec.get("element", ""))
	if affinity(who, element) < _affinity_for_law:
		return false
	var next_sequence := law_sequence(who, law) + 1
	if next_sequence > MAX_SEQUENCE or has_law(who, law, next_sequence):
		return false
	if next_sequence > law_capacity(who):
		return false
	var mind: Object = game.call("service", Services.MIND)
	if mind == null or not mind.has_method("drain"):
		return false
	if not bool(mind.call("drain", who, _law_sanity_cost, "law")):
		return false
	if not _unlocked.has(who):
		_unlocked[who] = {}
	(_unlocked[who] as Dictionary)[law] = next_sequence
	game.bus().call("emit", Events.LAW_UNLOCKED, {
		"who": who, "law": law, "sequence": next_sequence,
	})
	return true


## 已解锁法则的效果值累加；key 也可以是法则 ID（取效果的 bonus 键）。
func law_bonus(who: String, key: String) -> float:
	var total := 0.0
	for law: String in _cfg_laws.keys():
		var sequence := law_sequence(who, law)
		if sequence <= 0:
			continue
		var effects: Array = (_cfg_laws[law] as Dictionary).get("effects", [])
		for i: int in range(mini(sequence, effects.size())):
			var effect: Dictionary = effects[i]
			if effect.has(key):
				total += float(effect[key])
			elif key == law and effect.has("bonus"):
				total += float(effect["bonus"])
	return total


## 法则对应元素 / 法则中文名。
func law_element(law: String) -> String:
	var spec: Dictionary = _cfg_laws.get(law, {})
	return str(spec.get("element", ""))


func law_name(law: String) -> String:
	var spec: Dictionary = _cfg_laws.get(law, {})
	return str(spec.get("name", ""))


# ---------- 诡物元素 ----------

## 诡物天生元素；空串表示无。
func element_of_monster(kind: String) -> String:
	var element: Variant = _cfg_monster_elements.get(kind, null)
	if element == null:
		return ""
	return str(element)


## 诡物对某元素的抗性，默认 0。
func monster_resist_of(kind: String, element: String) -> float:
	var table: Dictionary = _cfg_monster_resist.get(kind, {})
	return clampf(float(table.get(element, 0.0)), -1.0, _resist_cap)
