class_name ProgressionModule
extends Module
## 旧「修行 / 守夜 / 职能」服务的兼容层（契约 1.12）。
##
## 新实现以 docs/CHARACTER_STATS.md 为准：真正的成长在 growth / mind / power。
## 这里保留旧服务名与旧 API，让已有 HUD、存档、事件提示继续工作；
## 内部把操作翻译成新体系的属性点、副职业与理智代价。
##
## 旧 stat → 新属性：attackDamage→str，moveSpeed→agi，maxHp→vit。
## 旧 role  → 新职业：nightwalker / alchemist / artificer→smith。
##
## 对外服务：Services.PROGRESSION
## 取用服务：economy、player、waves、growth、mind
## 发出事件：progression.cultivated / progression.lookedBack / progression.roleLearned

var _cfg: Dictionary = {}
var _levels: Dictionary = {}
var _uses_left: int = 3

const STAT_TO_ATTR := {
	"attackDamage": "str",
	"moveSpeed": "agi",
	"maxHp": "vit",
}
const ROLE_TO_CLASS := {
	"nightwalker": "nightwalker",
	"alchemist": "alchemist",
	"artificer": "smith",
}


func _init() -> void:
	module_name = Services.PROGRESSION


func setup(game: Object) -> void:
	super.setup(game)
	game.register_service(Services.PROGRESSION, self)
	_cfg = game.data().call("cfg", "progression")
	_levels.clear()
	_uses_left = int(_cfg.get("lookBackUses", 3))


# ---------- 旧修行 API → 新属性 ----------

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


## 兼容层里的"等级"是旧购买次数；真正的属性强度在新成长体系里。
func level_of(stat: String) -> int:
	return int(_levels.get(stat, 0))


func cost_of(stat: String) -> float:
	var def := _cultivation_def(stat)
	if def.is_empty():
		return 0.0
	var base := float(def.get("baseCost", 0.0))
	var step := float(def.get("costStep", 0.0))
	return base + step * float(level_of(stat))


func max_level_of(stat: String) -> int:
	var def := _cultivation_def(stat)
	if def.is_empty():
		return 0
	return int(def.get("maxLevel", 0))


## 花诡石向新成长体系注入属性。玩家侧加成由 growth 的派生公式同步。
func cultivate(stat: String) -> bool:
	var def := _cultivation_def(stat)
	var attr := str(STAT_TO_ATTR.get(stat, ""))
	if def.is_empty() or attr.is_empty():
		return false
	var growth: Object = game.call("service", Services.GROWTH)
	var eco: Object = game.call("service", Services.ECONOMY)
	var player: Object = game.call("service", Services.PLAYER)
	if growth == null or eco == null or player == null:
		return false
	if level_of(stat) >= max_level_of(stat):
		return false
	var cost := cost_of(stat)
	if not bool(eco.call("spend", cost)):
		return false
	var gain := float(def.get("gain", 0.0))
	if not bool(growth.call("add_attr", "player", attr, gain, "legacy_cultivate")):
		eco.call("add", cost)
		return false
	_levels[stat] = level_of(stat) + 1
	game.bus().call("emit", Events.PROGRESSION_CULTIVATED, {
		"stat": stat, "value": gain, "cost": cost,
	})
	return true


# ---------- 守夜人向后看：保留寿命代价，补上理智代价 ----------

func hp_cost() -> float:
	return float(_cfg.get("lookBackHpCost", 20.0))


func uses_left() -> int:
	return _uses_left


func look_back() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if uses_left() <= 0:
		return out
	var player: Object = game.call("service", Services.PLAYER)
	var waves: Object = game.call("service", Services.WAVES)
	if player == null or waves == null:
		return out
	var cost := hp_cost()
	if not bool(player.call("drain_max_hp", cost)):
		return out
	var mind: Object = game.call("service", Services.MIND)
	if mind != null:
		mind.call("drain", "player", 20.0, "look_back")
	_uses_left -= 1
	var raw: Variant = waves.call("preview_next", int(_cfg.get("lookBackWaves", 2)))
	if raw is Array:
		for entry: Variant in (raw as Array):
			if typeof(entry) == TYPE_DICTIONARY:
				out.append(entry)
	var left := _uses_left
	game.bus().call("emit", Events.PROGRESSION_LOOKED_BACK, {
		"usesLeft": left, "hpCost": cost,
	})
	return out


# ---------- 旧职能 → 新副职业 ----------

func roles() -> Array[String]:
	var out: Array[String] = []
	var growth: Object = game.call("service", Services.GROWTH)
	if growth == null:
		return out
	var current := str(growth.call("sub_class", "player"))
	for role: Variant in ROLE_TO_CLASS.keys():
		if str(ROLE_TO_CLASS[role]) == current:
			out.append(str(role))
	return out


func has_role(role: String) -> bool:
	return roles().has(role)


func learn_role(role: String) -> bool:
	var class_id := str(ROLE_TO_CLASS.get(role, ""))
	if class_id.is_empty() or has_role(role):
		return false
	var eco: Object = game.call("service", Services.ECONOMY)
	var growth: Object = game.call("service", Services.GROWTH)
	if eco == null or growth == null:
		return false
	var cost := float(_cfg.get("roles", {}).get(role, {}).get("cost", 10.0))
	if not bool(eco.call("spend", cost)):
		return false
	if not bool(growth.call("set_sub_class", "player", class_id)):
		eco.call("add", cost)
		return false
	game.bus().call("emit", Events.PROGRESSION_ROLE_LEARNED, {"role": role})
	return true


## 旧 bonusKey 映射到新职业被动。
func role_bonus(key: String) -> float:
	var growth: Object = game.call("service", Services.GROWTH)
	if growth == null:
		return 1.0 if key.ends_with("Mul") else 0.0
	var old_to_new := {
		"visibilityMul": "visibilityMul",
		"cropMul": "cropMul",
		"buildCostMul": "buildCostMul",
	}
	return float(growth.call("class_bonus_of", "player", str(old_to_new.get(key, key))))


# ---------- 内部 ----------

func _cultivation_defs() -> Dictionary:
	return _cfg.get("cultivation", {})


func _cultivation_def(stat: String) -> Dictionary:
	var defs := _cultivation_defs()
	if not defs.has(stat):
		return {}
	return defs[stat]
