class_name ProgressionModule
extends Module
## 修行 / 守夜人向后看 / 职能学习。
##
## 按 docs/WORLD_AND_ROADMAP.md 2.1，不做人类等级系统：成长只有永久属性与职能。
## 按 2.2，守夜人的"向后看"以永久 HP 上限换未来两波诡潮情报：
## 每次扣 lookBackHpCost 点上限，每局最多 lookBackUses 次。
##
## 对外服务：Services.PROGRESSION
## 取用服务：economy（spend）、player（add_bonus / drain_max_hp）、waves（preview_next）
## 发出事件：progression.cultivated / progression.lookedBack / progression.roleLearned

var _cfg: Dictionary = {}
## stat -> 已修行的等级（从 0 开始）。
var _levels: Dictionary = {}
## role -> true，本局已学会的职能。
var _roles: Dictionary = {}
var _uses_left: int = 0


func _init() -> void:
	module_name = Services.PROGRESSION


func setup(game: Object) -> void:
	super.setup(game)
	game.register_service(Services.PROGRESSION, self)
	_cfg = game.data().call("cfg", "progression")
	_levels.clear()
	_roles.clear()
	_uses_left = int(_cfg.get("lookBackUses", 3))


# ---------- 修行 ----------

## 当前可修行的属性列表。每项含 stat / gain / level / cost / maxLevel。
func cultivation() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for stat: Variant in _cultivation_defs().keys():
		var name := str(stat)
		out.append({
			"stat": name,
			"gain": float(_cultivation_def(name).get("gain", 0.0)),
			"level": level_of(name),
			"cost": cost_of(name),
			"maxLevel": max_level_of(name),
		})
	return out


## 某属性已修行的等级；未知属性返回 0。
func level_of(stat: String) -> int:
	return int(_levels.get(stat, 0))


## 升下一级的价格；未知属性返回 0。
func cost_of(stat: String) -> float:
	var def := _cultivation_def(stat)
	if def.is_empty():
		return 0.0
	var base := float(def.get("baseCost", 0.0))
	var step := float(def.get("costStep", 0.0))
	return base + step * float(level_of(stat))


## 某属性的等级上限；未知属性返回 0。
func max_level_of(stat: String) -> int:
	var def := _cultivation_def(stat)
	if def.is_empty():
		return 0
	return int(def.get("maxLevel", 0))


## 花诡石把一个永久属性加 gain。失败不扣钱、不加点、不发事件。
func cultivate(stat: String) -> bool:
	var def := _cultivation_def(stat)
	if def.is_empty():
		return false
	var max_level := int(def.get("maxLevel", 0))
	if level_of(stat) >= max_level:
		return false
	var eco: Object = game.call("service", Services.ECONOMY)
	var player: Object = game.call("service", Services.PLAYER)
	if eco == null or player == null:
		return false
	var cost := cost_of(stat)
	if not bool(eco.call("spend", cost)):
		return false
	var gain := float(def.get("gain", 0.0))
	player.call("add_bonus", stat, gain)
	_levels[stat] = level_of(stat) + 1
	game.bus().call("emit", Events.PROGRESSION_CULTIVATED, {
		"stat": stat, "value": gain, "cost": cost,
	})
	return true


# ---------- 守夜人：向后看 ----------

## 每次向后扣的永久 HP 上限。
func hp_cost() -> float:
	return float(_cfg.get("lookBackHpCost", 20.0))


## 本局剩余次数。
func uses_left() -> int:
	return _uses_left


## 揭示接下来 lookBackWaves 波诡潮。没有次数 / 拿不到服务 / 扣血失败都不消耗次数。
func look_back() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if _uses_left <= 0:
		return out
	var player: Object = game.call("service", Services.PLAYER)
	var waves: Object = game.call("service", Services.WAVES)
	if player == null or waves == null:
		return out
	var cost := hp_cost()
	if not bool(player.call("drain_max_hp", cost)):
		return out
	_uses_left -= 1
	var raw: Variant = waves.call("preview_next", int(_cfg.get("lookBackWaves", 2)))
	if raw is Array:
		for entry: Variant in (raw as Array):
			if typeof(entry) == TYPE_DICTIONARY:
				out.append(entry)
	game.bus().call("emit", Events.PROGRESSION_LOOKED_BACK, {
		"usesLeft": _uses_left, "hpCost": cost,
	})
	return out


# ---------- 职能 ----------

## 本局已学会的职能（按配置顺序）。
func roles() -> Array[String]:
	var out: Array[String] = []
	for role: Variant in _role_defs().keys():
		var name := str(role)
		if has_role(name):
			out.append(name)
	return out


func has_role(role: String) -> bool:
	return _roles.has(role)


## 花诡石学会一个职能。重复学习 / 未知职能 / 钱不够都不扣钱、不发事件。
func learn_role(role: String) -> bool:
	var defs := _role_defs()
	if role.is_empty() or not defs.has(role) or has_role(role):
		return false
	var eco: Object = game.call("service", Services.ECONOMY)
	if eco == null:
		return false
	var cost := float((defs[role] as Dictionary).get("cost", 0.0))
	if not bool(eco.call("spend", cost)):
		return false
	_roles[role] = true
	game.bus().call("emit", Events.PROGRESSION_ROLE_LEARNED, {"role": role})
	return true


## 已学职能在 bonusKey 上的加成之和。
## 没人提供该键时：乘性键 buildCostMul 默认 1.0，其余默认 0.0。
func role_bonus(key: String) -> float:
	var total := 0.0
	var found := false
	for role: Variant in _role_defs().keys():
		var name := str(role)
		if not has_role(name):
			continue
		var def: Dictionary = _role_defs()[name]
		if str(def.get("bonusKey", "")) != key:
			continue
		found = true
		total += float(def.get("bonus", 0.0))
	if not found:
		return 1.0 if key == "buildCostMul" else 0.0
	return total


# ---------- 内部 ----------

func _cultivation_defs() -> Dictionary:
	return _cfg.get("cultivation", {})


func _cultivation_def(stat: String) -> Dictionary:
	var defs := _cultivation_defs()
	if not defs.has(stat):
		return {}
	return defs[stat]


func _role_defs() -> Dictionary:
	return _cfg.get("roles", {})
