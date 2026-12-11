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
## 每日研习：按 who 记录 {day: 最近一个游戏日, used: 当日是否已研习}。
## 嵌套 Dictionary 可被 Module 反射快照与 SaveGame.encode/decode 原样存取。
var _study_day: Dictionary = {}
## 技能专精等级：{who: {skillId: rank}}。
var _skill_ranks: Dictionary = {}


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
	_study_day.clear()
	_skill_ranks.clear()
	_attrs["player"] = {}
	_exp["player"] = 0.0
	_levels["player"] = 1
	_points["player"] = 0
	_skill_points["player"] = 0
	_classes["player"] = {"main": str(_class_cfg.get("main", "architect")), "sub": ""}
	_study_day["player"] = {"day": 0, "used": false}
	_skill_ranks["player"] = {}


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


# ---------- 每日研习 ----------

## 研习状态：ready / done（今日已研习）/ poor（诡石不足）/ max（已满级）。
## UI 只读此方法，不自行复制守卫逻辑。
func study_status(who: String = "player") -> String:
	if level_of(who) >= int(_cfg.get("levelCap", 30)):
		return "max"
	var state: Dictionary = _study_state(who)
	if bool(state.get("used", false)):
		return "done"
	var eco: Object = game.call("service", Services.ECONOMY)
	if eco == null or (eco.has_method("can_afford") and not bool(eco.call("can_afford", _study_cost()))):
		return "poor"
	return "ready"


## 今日研习：花 studyCost 诡石换 research 经验，每个游戏日一次。
## 守卫顺序：满级 → 当日已用 → 余额不足；先扣费、再置标记、最后走 add_exp。
func daily_study(who: String = "player") -> bool:
	if level_of(who) >= int(_cfg.get("levelCap", 30)):
		return false
	var state: Dictionary = _study_state(who)
	if bool(state.get("used", false)):
		return false
	var eco: Object = game.call("service", Services.ECONOMY)
	if eco == null or not bool(eco.call("spend", _study_cost())):
		return false
	state["used"] = true
	_study_day[who] = state
	add_exp(who, float(_sources().get("research", 15.0)), "research")
	return true


func _study_state(who: String) -> Dictionary:
	var state: Variant = _study_day.get(who)
	if not state is Dictionary:
		return {"day": 0, "used": false}
	return state


func _study_cost() -> float:
	return float(_sources().get("studyCost", 3.0))


## 路线视图数据接缝（纯读、无副作用）：headless 测试与 UI 共用同一套计算结果。
## 所有文案都由配置与 exp_needed() 实时生成，调用方不得再自行计算路线数值。
func route_view_data(who: String = "player") -> Dictionary:
	var realms: Array = _cfg.get("realms", [])
	var cap := int(_cfg.get("levelCap", 30))
	var lv := level_of(who)
	var realm := realm_of(who)
	var early_min := 10
	var mid_min := 20
	var final_min := cap
	var final_name := "武帝"
	var current_min := 1
	var next_min := cap + 1
	var next_realm := ""
	for entry: Variant in realms:
		var r: Dictionary = entry
		var min_lv := int(r.get("min", 99))
		var realm_name := str(r.get("name", ""))
		match realm_name:
			"武王": early_min = min_lv
			"武尊": mid_min = min_lv
			"武帝":
				final_min = min_lv
				final_name = realm_name
		if min_lv <= lv and min_lv >= current_min:
			current_min = min_lv
		if min_lv > lv and min_lv < next_min:
			next_min = min_lv
			next_realm = realm_name
	var maxed := lv >= cap
	var stage := "后期"
	var stage_text := ""
	if lv < early_min:
		stage = "前期"
		stage_text = "前期 · 站稳脚跟：建造第一批建筑、白天采集、夜里守住箭塔；Lv5 解锁副职业。"
	elif lv < mid_min:
		stage = "中期"
		stage_text = "中期 · 成体系：完善守城链与副职业专精，完成主线任务，推进法则序列 1-2。"
	else:
		stage_text = "后期 · 冲顶：应对高阶诡物与天灾，研习不辍，目标%s。法则序列 5 需亲和满 100 并付出理智代价（15/次），容量够了也别忘堆亲和。" % final_name
	var exp_left := 0.0
	var levels_left := 0
	var next_text := ""
	var realm_progress := 1.0
	if maxed or next_min > cap:
		next_realm = final_name
		next_text = "下一境界：已至%s · 路线完成" % final_name
	else:
		levels_left = next_min - lv
		for k: int in range(lv, next_min):
			exp_left += exp_needed(k)
		exp_left = maxf(0.0, exp_left - exp_of(who))
		next_text = "下一境界：%s（还差 %d 级 / 约 %.0f 经验）" % [next_realm, levels_left, exp_left]
		realm_progress = clampf(
			float(lv - current_min) / float(maxi(next_min - current_min, 1)), 0.0, 1.0
		)
	var route_progress := clampf(float(lv) / float(maxi(cap, 1)), 0.0, 1.0)
	var position_text := "Lv.%d %s · %s ｜ 距%s还有 %d 级" % [
		lv, realm, stage, final_name, maxi(final_min - lv, 0),
	]
	var study_state := study_status(who)
	var src: Dictionary = _sources()
	var reward := float(src.get("research", 15.0))
	var cost := float(src.get("studyCost", 3.0))
	var study_text := ""
	var study_button_text := ""
	match study_state:
		"max":
			study_text = "今日研习：已满级"
			study_button_text = "已满级"
		"done":
			study_text = "今日研习：今日已研习"
			study_button_text = "今日已研习"
		"poor":
			study_text = "今日研习：诡石不足（需 %.0f）" % cost
			study_button_text = "诡石不足（需 %.0f）" % cost
		_:
			study_text = "今日研习：可用（%.0f 经验 / %.0f 诡石）" % [reward, cost]
			study_button_text = "研习 · %.0f 经验 / %.0f 诡石" % [reward, cost]
	var points_text := "未分配：属性 %d ｜ 技能 %d（职业分页可投）" % [
		points_left(who), skill_points_left(who),
	]
	var stage_line := "阶段目标：" + stage_text
	var lines: Array[String] = [
		position_text, next_text, stage_line,
		"境界内进度 %d%%" % int(round(realm_progress * 100.0)),
		"总路线进度 %d%%" % int(round(route_progress * 100.0)),
		study_text, points_text,
	]
	var attr_points := points_left(who)
	var skill_points := skill_points_left(who)
	return {
		"level": lv, "level_cap": cap, "realm": realm, "final_realm": final_name,
		"stage": stage, "position_text": position_text, "next_realm": next_realm,
		"levels_left": levels_left, "exp_left": exp_left, "next_text": next_text,
		"stage_text": stage_text, "stage_line": stage_line,
		"realm_progress": realm_progress, "route_progress": route_progress,
		"study_state": study_state, "study_text": study_text,
		"study_button_text": study_button_text,
		"study_enabled": study_state == "ready", "study_visible": study_state != "max",
		"attr_points": attr_points, "skill_points": skill_points, "points_text": points_text,
		"lines": lines,
	}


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


# ---------- 技能点专精 ----------

## 当前技能等级（未投过返回 0）。
func skill_rank_of(who: String, skill_id: String) -> int:
	var ranks: Variant = _skill_ranks.get(who)
	if not ranks is Dictionary:
		return 0
	return int((ranks as Dictionary).get(skill_id, 0))


## 只能投当前主/副职业的技能；等级 / 上限 / 点数不足均返回 false 且不扣点。
## 效果走已有 add_attr → derived_of → _sync_player_bonuses 管线，不发新事件。
func spend_skill_point(who: String, skill_id: String) -> bool:
	var def: Dictionary = _skill_def_for(who, skill_id)
	if def.is_empty():
		return false
	var rank := skill_rank_of(who, skill_id)
	if rank >= int(def.get("maxRank", 3)):
		return false
	if level_of(who) < int(def.get("reqLevel", 1)):
		return false
	if skill_points_left(who) <= 0:
		return false
	if not add_attr(who, str(def.get("attr", "")), float(def.get("perRank", 2.0)), "skill_rank"):
		return false
	if not _skill_ranks.has(who):
		_skill_ranks[who] = {}
	(_skill_ranks[who] as Dictionary)[skill_id] = rank + 1
	_skill_points[who] = skill_points_left(who) - 1
	return true


func _skill_def_for(who: String, skill_id: String) -> Dictionary:
	for class_id: String in [main_class(who), sub_class(who)]:
		if class_id.is_empty():
			continue
		var defs: Dictionary = _class_def(class_id).get("skillDefs", {})
		if defs.has(skill_id):
			return defs[skill_id]
	return {}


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
	# 只在游戏日推进时重置研习标记；重复派发同一天不会刷新次数。
	for who: Variant in _study_day.keys():
		var state: Dictionary = _study_state(str(who))
		if day > int(state.get("day", 0)):
			state["day"] = day
			state["used"] = false
			_study_day[str(who)] = state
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
