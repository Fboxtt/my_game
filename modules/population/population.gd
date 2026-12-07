class_name PopulationModule
extends Module
## 人口社交模块：人口分组、饱食度、领主等级、印象标签、士气、叛离（WP-10）。
##
## 设计依据 docs/PLAYER_AND_NPC.md 4 / CHARACTER_STATS.md 8：
##   - 分组按饱食度上限区分，领主等级解锁分组（人口规模驱动）
##   - 饱食度 → 属性倍率 + 日耗粮（「决战前那顿饱饭」是主动投资）
##   - 评价是分层数值 + 印象标签 + 目击记录；这里管标签与士气
##   - NPC 长期低饱食度会叛离；魅力提高忠诚度
##
## 对外服务：Services.POPULATION
##   population() / capacity() / add_member(id, group) / remove_member(id)
##   members() / group_of(id) / set_group(id, g) / group_cap(g) / unlocked_groups()
##   satiety(id) / feed(id, amt) / drain_day() / attr_mul(id) / satiety_tier(id)
##   lord_level() / set_lord_level(l) / tags() / add_tag(tag) / has_tag(tag)
##   morale() / add_morale(delta) / morale_mul() / morale_cap()
##   set_social_attrs(cha, lea) / daily_grain() / reputation(scope)
##
## 订阅事件：npc.recruited / day.started / monster.killed / morale.changed
## 发出事件：npc.left / satiety.low / tag.added / lord.levelChanged

var _cfg: Dictionary = {}
var _groups: Dictionary = {}
var _tiers: Array = []
var _lord_levels: Array = []
var _tag_defs: Dictionary = {}
var _morale_cfg: Dictionary = {}
var _cha_cfg: Dictionary = {}
var _lea_cfg: Dictionary = {}

var _members: Dictionary = {}       # id -> {"group": String, "satiety": float, "lowDays": int}
var _tags: Dictionary = {}          # tag -> true
var _reputation: Dictionary = {}    # scope -> int
var _morale: float = 60.0
var _cha: float = 0.0
var _lea: float = 0.0
var _capacity_bonus: int = 0
var _lord_level: int = 1


func _init() -> void:
	module_name = Services.POPULATION


func setup(game_obj: Object) -> void:
	super.setup(game_obj)
	game.register_service(Services.POPULATION, self)
	_cfg = game.data().call("cfg", "population")
	_groups = (_cfg.get("groups", {}) as Dictionary).duplicate()
	_tiers = (_cfg.get("satietyTiers", []) as Array).duplicate()
	_tag_defs = (_cfg.get("tags", {}) as Dictionary).duplicate()
	_morale_cfg = (_cfg.get("morale", {}) as Dictionary).duplicate()
	_cha_cfg = (_cfg.get("charisma", {}) as Dictionary).duplicate()
	_lea_cfg = (_cfg.get("leadership", {}) as Dictionary).duplicate()
	_lord_levels = _cfg.get("lordLevels", [])
	_members.clear()
	_tags.clear()
	_reputation.clear()
	_morale = 60.0
	_cha = 0.0
	_lea = 0.0
	_capacity_bonus = 0
	_lord_level = 1
	var bus: Node = game.bus()
	bus.call("on", Events.NPC_RECRUITED, _on_npc_recruited)
	bus.call("on", Events.DAY_STARTED, _on_day_started)
	bus.call("on", Events.MONSTER_KILLED, _on_monster_killed)
	# 初始组：平民（等级 1 唯一可用组）——从 npc 服务的现有同伴迁移
	var npc: Object = game.call("service", Services.NPC)
	if npc != null:
		for nid: String in npc.call("companions"):
			if not _members.has(nid):
				_members[nid] = {"group": "civilian", "satiety": 100.0, "lowDays": 0}


# ---------- 人口与分组 ----------

func population() -> int:
	return _members.size()


func capacity() -> int:
	var base := int(_cfg.get("baseCapacity", 2))
	# 木屋容量由外部（build 模块）通过 set_capacity_bonus 注入
	return base + _capacity_bonus


func set_capacity_bonus(v: int) -> void:
	_capacity_bonus = maxi(v, 0)


func members() -> Dictionary:
	return _members.duplicate()


func add_member(id: String, group: String = "civilian") -> bool:
	if id.is_empty() or _members.has(id):
		return false
	if population() >= capacity():
		return false
	if not _groups.has(group) or not group_unlocked(group):
		group = "civilian"
	_members[id] = {"group": group, "satiety": 100.0, "lowDays": 0}
	return true


func remove_member(id: String, reason: String = "") -> void:
	if not _members.has(id):
		return
	_members.erase(id)
	if not reason.is_empty():
		game.bus().call("emit", Events.NPC_LEFT, {"npcId": id, "reason": reason})


func group_of(id: String) -> String:
	var m: Dictionary = _dict_of(_members.get(id, {}))
	return str(m.get("group", ""))


func set_group(id: String, group: String) -> bool:
	if not _members.has(id) or not _groups.has(group):
		return false
	if not group_unlocked(group):
		return false
	var m: Dictionary = _members[id]
	m["group"] = group
	_members[id] = m
	return true


func group_cap(group: String) -> float:
	var g: Dictionary = _dict_of(_groups.get(group, {}))
	return float(g.get("satietyCap", 0.4))


func group_unlocked(group: String) -> bool:
	var g: Dictionary = _dict_of(_groups.get(group, {}))
	var need := int(g.get("minLevel", 1))
	return _lord_level >= need


func unlocked_groups() -> Array:
	var out: Array = []
	for g: String in _groups.keys():
		if group_unlocked(g):
			out.append(g)
	return out


# ---------- 饱食度 ----------

func satiety(id: String) -> float:
	var m: Dictionary = _dict_of(_members.get(id, {}))
	return float(m.get("satiety", 0.0))


func feed(id: String, amount: float) -> bool:
	if not _members.has(id) or amount <= 0.0:
		return false
	var m: Dictionary = _members[id]
	var cap := group_cap(str(m.get("group", "civilian"))) * 100.0
	m["satiety"] = minf(float(m.get("satiety", 0.0)) + amount, cap)
	m["lowDays"] = 0
	_members[id] = m
	return true


func drain_day() -> void:
	var drain := float(_cfg.get("satietyDrainPerDay", 25.0))
	for id: String in _members.keys():
		var m: Dictionary = _members[id]
		var cap := group_cap(str(m.get("group", "civilian"))) * 100.0
		var before := float(m.get("satiety", 0.0))
		var after := clampf(before - drain, 0.0, cap)
		m["satiety"] = after
		var low_limit := defect_threshold()
		if after < low_limit:
			m["lowDays"] = int(m.get("lowDays", 0)) + 1
			game.bus().call("emit", Events.SATIETY_LOW, {"npcId": id, "satiety": after})
		else:
			m["lowDays"] = 0
		_members[id] = m


func defect_threshold() -> float:
	var base := float(_cfg.get("defectThreshold", 30.0))
	return base + _cha * float(_cha_cfg.get("defectThresholdBonus", 0.005)) * 100.0


func satiety_tier(id: String) -> Dictionary:
	var s := satiety(id) / 100.0
	for t: Variant in _tiers:
		var d: Dictionary = t
		if s >= float(d.get("threshold", 0.0)):
			return d.duplicate()
	return (_tiers[_tiers.size() - 1] as Dictionary).duplicate()


func attr_mul(id: String) -> float:
	var t := satiety_tier(id)
	var mul := float(t.get("mul", 1.0))
	# 士气联动
	mul *= morale_mul()
	return mul


func daily_grain() -> float:
	var total := 0.0
	for id: String in _members.keys():
		var t := satiety_tier(id)
		total += float(t.get("dailyGrain", 0.0))
	# 领导力省粮
	total *= maxf(1.0 - _lea * 0.004, 0.6)
	return total


# ---------- 领主等级 ----------

func lord_level() -> int:
	return _lord_level


func set_lord_level(level: int) -> bool:
	if level < 1 or level > 5:
		return false
	if level == _lord_level:
		return false
	_lord_level = level
	game.bus().call("emit", Events.LORD_LEVEL_CHANGED, {"level": level})
	return true


func refresh_lord_level() -> void:
	# 按人口规模自动升到匹配的等级
	var best := 1
	for lv: Variant in _lord_levels:
		var d: Dictionary = lv
		if population() >= int(d.get("pop", 0)):
			best = maxi(best, int(d.get("level", 1)))
	set_lord_level(best)


# ---------- 评价标签 / 声望 ----------

func tags() -> Dictionary:
	return _tags.duplicate()


func has_tag(tag: String) -> bool:
	return bool(_tags.get(tag, false))


func add_tag(tag: String) -> bool:
	if not _tag_defs.has(tag) or bool(_tags.get(tag, false)):
		return false
	_tags[tag] = true
	var d: Dictionary = _dict_of(_tag_defs[tag])
	# 标签即时的士气效果
	if d.has("morale"):
		add_morale(float(d.get("morale", 0.0)))
	game.bus().call("emit", Events.TAG_ADDED, {"tag": tag, "scope": "town"})
	return true


func reputation(scope: String = "town") -> int:
	return int(_reputation.get(scope, 0))


func add_reputation(scope: String, delta: int) -> void:
	_reputation[scope] = reputation(scope) + delta


# ---------- 士气 ----------

func morale() -> float:
	return _morale


func morale_cap() -> float:
	var base := float(_lea_cfg.get("moraleCapBase", 50.0))
	var per := float(_lea_cfg.get("moraleCapPer", 2.0))
	return base + _lea * per


func add_morale(delta: float) -> void:
	_morale = clampf(_morale + delta, 0.0, morale_cap())
	game.bus().call("emit", Events.MORALE_CHANGED, {"group": "all", "delta": delta, "morale": _morale})


func morale_mul() -> float:
	var cfg := _dict_of(_morale_cfg)
	if _morale > float(cfg.get("high", 80.0)):
		return float(cfg.get("highMul", 1.1))
	if _morale < float(cfg.get("low", 40.0)):
		return float(cfg.get("lowMul", 0.8))
	return 1.0


# ---------- 社交属性注入 ----------

func set_social_attrs(cha: float, lea: float) -> void:
	_cha = maxf(cha, 0.0)
	_lea = maxf(lea, 0.0)
	_morale = minf(_morale, morale_cap())


func charisma() -> float:
	return _cha


func leadership() -> float:
	return _lea


func affinity_gain(base: float) -> float:
	return base * (1.0 + _cha * float(_cha_cfg.get("affinityMul", 0.03)))


func recruit_success(base: float) -> float:
	return clampf(base + _cha * float(_cha_cfg.get("recruitBonus", 0.01)), 0.0, 1.0)


# ---------- 事件 ----------

func _on_npc_recruited(payload: Dictionary) -> void:
	var id := str(payload.get("npcId", ""))
	add_member(id, "civilian")
	refresh_lord_level()


func _on_day_started(_payload: Dictionary) -> void:
	drain_day()
	_check_defections()


func _on_monster_killed(_payload: Dictionary) -> void:
	add_morale(float(_morale_cfg.get("perKill", 1.0)))


func _check_defections() -> void:
	var need_days := maxi(int(_cfg.get("defectCheckDays", 2)), 1)
	var threshold := defect_threshold()
	var to_remove: Array = []
	for id: String in _members.keys():
		var m: Dictionary = _members[id]
		if float(m.get("satiety", 0.0)) < threshold and int(m.get("lowDays", 0)) >= need_days:
			to_remove.append(id)
	for id: String in to_remove:
		remove_member(id, "starvation")


func _dict_of(v: Variant) -> Dictionary:
	return v if v is Dictionary else {}
