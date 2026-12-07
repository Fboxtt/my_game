class_name GrowthModule
extends Module
## 人物成长：五属性叠加层 / 派生公式 / 经验等级 / 境界 / 主副职业。
##
## 设计依据 docs/CHARACTER_STATS.md：属性全为 0 时，派生值严格等于
## data/ 下的基础值——这是硬门槛，既有断言不能回退。
##
## 对外服务：Services.GROWTH
## 取用服务：economy（换副职业花费）、player（同步派生加成）
## 发出事件：attr.changed / level.up / exp.gained / class.changed
## 订阅事件：monster.killed / building.placed / building.upgraded /
##           crop.harvested / day.started / item.appraised / quest.completed

var _cfg: Dictionary = {}
var _class_cfg: Dictionary = {}
var _attrs: Dictionary = {}
var _exp: Dictionary = {}
var _levels: Dictionary = {}
var _points: Dictionary = {}
var _skill_points: Dictionary = {}
var _classes: Dictionary = {}


func _init() -> void:
	module_name = Services.GROWTH


func setup(game: Object) -> void:
	super.setup(game)
	game.register_service(Services.GROWTH, self)
	_cfg = game.data().call("cfg", "attrs")
	_class_cfg = game.data().call("cfg", "classes")
	_reset()
	var player_cfg: Dictionary = game.data().call("cfg", "player")
	var initial: Dictionary = player_cfg.get("attrs", {})
	for attr: Variant in initial.keys():
		_attrs["player"][str(attr)] = float(initial[attr])

	var bus: Node = game.bus()
	bus.call("on", Events.MONSTER_KILLED, _on_monster_killed)
	bus.call("on", Events.BUILDING_PLACED, _on_building_placed)
	bus.call("on", Events.BUILDING_UPGRADED, _on_building_upgraded)
	bus.call("on", Events.CROP_HARVESTED, _on_crop_harvested)
	bus.call("on", Events.DAY_STARTED, _on_day_started)
	bus.call("on", Events.ITEM_APPRAISED, _on_item_appraised)
	bus.call("on", Events.QUEST_COMPLETED, _on_quest_completed)


func _reset() -> void:
	_attrs.clear()
	_exp.clear()
	_levels.clear()
	_points.clear()
	_skill_points.clear()
	_classes.clear()
	_attrs["player"] = {}
	_exp["player"] = 0.0
	_levels["player"] = 1
	_points["player"] = 0
	_skill_points["player"] = 0
	_classes["player"] = {"main": str(_class_cfg.get("main", "architect")), "sub": ""}


# ---------- 属性 ----------

## 属性 ID 列表（vit/str/agi/per/spi）。
func attr_ids() -> Array[String]:
	var out: Array[String] = []
	for value: Variant in _cfg.get("attrs", []):
		out.append(str(value))
	return out


func attr_of(who: String, attr: String) -> float:
	if not _attrs.has(who):
		return 0.0
	return float((_attrs[who] as Dictionary).get(attr, 0.0))


func attrs_of(who: String) -> Dictionary:
	var out: Dictionary = {}
	for attr: String in attr_ids():
		out[attr] = attr_of(who, attr)
	return out


## 改一项属性并发出 attr.changed。delta 可以为负（疯狂、洗点）。
func add_attr(who: String, attr: String, delta: float, reason: String = "") -> bool:
	if attr.is_empty() or is_equal_approx(delta, 0.0):
		return false
	if not _attrs.has(who):
		_attrs[who] = {}
	var bag: Dictionary = _attrs[who]
	var old := float(bag.get(attr, 0.0))
	bag[attr] = old + delta
	game.bus().call("emit", Events.ATTR_CHANGED, {
		"who": who, "attr": attr, "old": old, "new": float(bag[attr]),
	})
	if who == "player":
		_sync_player_bonuses()
	return true


## 派生值：maxHp / attackDamage / moveSpeed / attackCooldown / crit /
## vision / maxSanity / sanityResist / ailmentResist。
func derived_of(who: String, key: String) -> float:
	var spec: Dictionary = (_cfg.get("derive", {}) as Dictionary).get(key, {})
	if spec.is_empty():
		return 0.0
	var value := _base_of(who, str(spec.get("base", key)))
	for attr: Variant in (spec.get("add", {}) as Dictionary).keys():
		value += attr_of(who, str(attr)) * float((spec["add"] as Dictionary)[attr])
	for attr: Variant in (spec.get("mul", {}) as Dictionary).keys():
		value *= 1.0 + attr_of(who, str(attr)) * float((spec["mul"] as Dictionary)[attr])
	for attr: Variant in (spec.get("div", {}) as Dictionary).keys():
		var divisor := 1.0 + attr_of(who, str(attr)) * float((spec["div"] as Dictionary)[attr])
		if divisor > 0.01:
			value /= divisor
	return value


func tier_attrs(tier: int) -> Dictionary:
	var table: Dictionary = _cfg.get("tierBase", {})
	var out: Dictionary = {}
	var raw: Dictionary = table.get(str(clampi(tier, 0, 5)), {})
	for attr: String in attr_ids():
		out[attr] = float(raw.get(attr, 0.0))
	return out


# ---------- 经验与等级 ----------

func level_of(who: String) -> int:
	return int(_levels.get(who, 1))


func exp_of(who: String) -> float:
	return float(_exp.get(who, 0.0))


## need(level) = expBase × level^expPower。
func exp_needed(level: int) -> float:
	var base := float(_cfg.get("expBase", 40.0))
	var power := float(_cfg.get("expPower", 1.5))
	return base * pow(float(maxi(level, 1)), power)


func add_exp(who: String, amount: float, source: String = "") -> bool:
	if amount <= 0.0:
		return false
	if not _exp.has(who):
		_exp[who] = 0.0
		_levels[who] = 1
		_points[who] = 0
		_skill_points[who] = 0
		_classes[who] = {"main": str(_class_cfg.get("main", "architect")), "sub": ""}
	var mul := 1.0
	if not str((_classes[who] as Dictionary).get("sub", "")).is_empty():
		mul = float(_class_cfg.get("subExpMul", 1.5))
	var gained := amount * mul
	_exp[who] = float(_exp[who]) + gained
	game.bus().call("emit", Events.EXP_GAINED, {"who": who, "amount": gained, "source": source})
	var cap := int(_cfg.get("levelCap", 20))
	var per_level := int(_cfg.get("pointsPerLevel", 3))
	var skills := int(_cfg.get("skillPointsPerLevel", 1))
	while level_of(who) < cap and float(_exp[who]) >= exp_needed(level_of(who)):
		_exp[who] = float(_exp[who]) - exp_needed(level_of(who))
		_levels[who] = level_of(who) + 1
		_points[who] = int(_points.get(who, 0)) + per_level
		_skill_points[who] = int(_skill_points.get(who, 0)) + skills
		game.bus().call("emit", Events.LEVEL_UP, {
			"who": who, "level": level_of(who), "points": per_level,
		})
	return true


func points_left(who: String) -> int:
	return int(_points.get(who, 0))


func skill_points_left(who: String) -> int:
	return int(_skill_points.get(who, 0))


## 花 1 点自由属性点。实际加成 = max(1, floor(3 × 职业成长倍率))。
func allocate(who: String, attr: String) -> bool:
	if not attr_ids().has(attr) or points_left(who) <= 0:
		return false
	var growth := class_growth_of(who, attr)
	var gain := maxi(1, int(floor(3.0 * growth)))
	if not add_attr(who, attr, float(gain), "allocate"):
		return false
	_points[who] = points_left(who) - 1
	return true


# ---------- 境界与职业 ----------

## 当前境界（凡躯/武徒/武王/武皇/武尊/武圣/武帝）。
func realm_of(who: String) -> String:
	var result := "凡躯"
	for entry: Variant in _cfg.get("realms", []):
		var realm: Dictionary = entry
		if level_of(who) >= int(realm.get("min", 99)):
			result = str(realm.get("name", result))
	return result


func law_capacity_of(who: String) -> int:
	var cap := 0
	for entry: Variant in _cfg.get("realms", []):
		var realm: Dictionary = entry
		if level_of(who) >= int(realm.get("min", 99)):
			cap = int(realm.get("lawCapacity", cap))
	var classes: Dictionary = _classes.get(who, {})
	for slot: String in ["main", "sub"]:
		var class_id := str(classes.get(slot, ""))
		if class_id.is_empty():
			continue
		cap += int(_class_def(class_id).get("passives", {}).get("lawCapacityBonus", 0))
	return cap


func main_class(who: String) -> String:
	var classes: Dictionary = _classes.get(who, {})
	return str(classes.get("main", str(_class_cfg.get("main", "architect"))))


func sub_class(who: String) -> String:
	var classes: Dictionary = _classes.get(who, {})
	return str(classes.get("sub", ""))


func class_ids() -> Array[String]:
	var out: Array[String] = []
	for value: Variant in (_class_cfg.get("classes", {}) as Dictionary).keys():
		out.append(str(value))
	return out


func class_growth_of(who: String, attr: String) -> float:
	var total := float(_class_def(main_class(who)).get("growth", {}).get(attr, 1.0))
	var sub := sub_class(who)
	if not sub.is_empty():
		var sub_value := float(_class_def(sub).get("growth", {}).get(attr, 1.0))
		total += sub_value * 0.5
	return total


## 职业被动加成。乘性键没有来源时返回 1.0，加性键返回 0.0。
func class_bonus_of(who: String, key: String) -> float:
	var total := 0.0
	var found := false
	for class_id: String in [main_class(who), sub_class(who)]:
		if class_id.is_empty():
			continue
		var passives: Dictionary = _class_def(class_id).get("passives", {})
		if passives.has(key):
			found = true
			total += float(passives[key])
	if not found:
		# visibilityMul 虽带 Mul 后缀但是加性键，用白名单区分乘性被动。
		var multiplicative := ["buildCostMul", "cropMul", "attackDamageMul", "sanityMul"]
		return 1.0 if multiplicative.has(key) else 0.0
	return total


## 选/换副职业。5 级解锁；15 级以后换要花诡石（属性点不返还）。
func set_sub_class(who: String, class_id: String) -> bool:
	if not _class_cfg.get("classes", {}).has(class_id) or class_id == main_class(who):
		return false
	if level_of(who) < int(_class_cfg.get("subUnlockLevel", 5)):
		return false
	var old := sub_class(who)
	if not old.is_empty():
		if level_of(who) < int(_class_cfg.get("subReplaceLevel", 15)):
			return false
		var eco: Object = game.call("service", Services.ECONOMY)
		if eco == null or not bool(eco.call("spend", float(_class_cfg.get("subReplaceCost", 10.0)))):
			return false
	(_classes[who] as Dictionary)["sub"] = class_id
	game.bus().call("emit", Events.CLASS_CHANGED, {"who": who, "class": class_id, "slot": "sub"})
	return true


# ---------- 事件：多元经验来源 ----------

func _grant_exp(amount: float, source: String) -> void:
	if game.call("service", Services.PLAYER) == null:
		return
	add_exp("player", amount, source)


func _on_monster_killed(payload: Dictionary) -> void:
	var kind := str(payload.get("kind", ""))
	var def: Dictionary = game.data().call("monster", kind)
	var tier := int(def.get("tier", 1))
	_grant_exp(float(tier) * float(_sources().get("killPerTier", 5.0)), "kill")


func _on_building_placed(payload: Dictionary) -> void:
	_grant_build_exp(payload)


func _on_building_upgraded(payload: Dictionary) -> void:
	_grant_build_exp(payload)


func _grant_build_exp(payload: Dictionary) -> void:
	var def_id := str(payload.get("defId", ""))
	var level := maxi(int(payload.get("level", 1)), 1)
	var stats: Dictionary = game.data().call("building_stats", def_id, level)
	_grant_exp(float(stats.get("cost", 0.0)) * float(_sources().get("buildPerCost", 0.5)), "build")


func _on_crop_harvested(_payload: Dictionary) -> void:
	_grant_exp(float(_sources().get("harvest", 3.0)), "harvest")


func _on_day_started(payload: Dictionary) -> void:
	var day := int(payload.get("day", 1))
	var src: Dictionary = _sources()
	_grant_exp(float(src.get("dayBase", 20.0)) + float(day) * float(src.get("dayPerDay", 5.0)), "day")


func _on_item_appraised(payload: Dictionary) -> void:
	var grades: Dictionary = _cfg.get("gradeExp", {"white": 1, "green": 2, "blue": 3, "yellow": 4, "purple": 5, "red": 6, "rainbow": 7})
	var grade := int(grades.get(str(payload.get("grade", "white")), 1))
	_grant_exp(float(grade) * float(_sources().get("appraisePerGrade", 4.0)), "appraise")


func _on_quest_completed(_payload: Dictionary) -> void:
	_grant_exp(float(_sources().get("questDefault", 5.0)), "quest")


# ---------- 内部 ----------

func _sources() -> Dictionary:
	return _cfg.get("expSources", {})


func _class_def(class_id: String) -> Dictionary:
	var table: Dictionary = _class_cfg.get("classes", {})
	return table.get(class_id, {})


func _base_of(who: String, key: String) -> float:
	var defaults: Dictionary = _cfg.get("base", {})
	if who.begins_with("monster:"):
		var def: Dictionary = game.data().call("monster", who.substr(8))
		match key:
			"maxHp":
				return float(def.get("hp", 0.0))
			"attackDamage":
				return float(def.get("attack", 0.0))
			"moveSpeed":
				return float(def.get("speed", 0.0))
			"maxSanity":
				return 0.0
			_:
				return float(defaults.get(key, 0.0))
	if who != "player":
		return float(defaults.get(key, 0.0))
	var cfg: Dictionary = game.data().call("cfg", "player")
	return float(cfg.get(key, defaults.get(key, 0.0)))


## 把派生加成同步到 player 模块。属性全 0 时写入 0，不改变基础值。
func _sync_player_bonuses() -> void:
	var player: Object = game.call("service", Services.PLAYER)
	if player == null:
		return
	var base_cfg: Dictionary = game.data().call("cfg", "player")
	var mapping := {
		"maxHp": ["maxHp", "maxHp"],
		"attackDamage": ["attackDamage", "attackDamage"],
		"moveSpeed": ["moveSpeed", "speed"],
	}
	for stat: Variant in mapping.keys():
		var pair: Array = mapping[stat]
		var derived := derived_of("player", str(pair[0]))
		var base := float(base_cfg.get(str(pair[1]), 0.0))
		var bonus := derived - base
		if player.has_method("set_bonus"):
			player.call("set_bonus", str(stat), bonus)
		elif bonus > 0.0:
			player.call("add_bonus", str(stat), bonus)
