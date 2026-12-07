class_name QuestModule
extends Module
## 任务节点：主线目标、事件推进与手动领奖。
##
## 六个节点来自 data/config/quests.json：订阅既有事件按 trigger 推进 count，
## 加到 target 即完成；**不自动领奖**，由玩家调用 claim() 结算。
## 领奖时通过 Services.ECONOMY.add 发放奖励，并发出 quest.completed；
## 随后自动开启下一个未领取的节点（quest.started）。
##
## 对外服务：Services.QUEST
##   active / progress / target_of / is_complete / claim / completed_count / all

## 定义表：id -> 配置副本（配置缓存，不进存档）
var _defs: Dictionary = {}
## 各节点当前进度
var _counts: Dictionary = {}
## 是否已领取奖励
var _claimed: Dictionary = {}
## 是否已经开启（发过 quest.started）
var _started: Dictionary = {}
## 当前链式开启的节点 id
var _active_id: String = ""


func _init() -> void:
	module_name = Services.QUEST


func setup(p_game: Object) -> void:
	super.setup(p_game)
	p_game.register_service(Services.QUEST, self)

	_defs.clear()
	_counts.clear()
	_claimed.clear()
	_started.clear()
	_active_id = ""

	var cfg: Dictionary = p_game.data().call("cfg", "quests")
	var list: Array = cfg.get("quests", [])
	for item: Variant in list:
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var def: Dictionary = item.duplicate()
		var id := str(def.get("id", ""))
		if id.is_empty() or _defs.has(id):
			continue
		def["count"] = int(def.get("count", 0))
		_defs[id] = def
		_counts[id] = int(def["count"])
		_claimed[id] = false
		_started[id] = false

	p_game.bus().call("on", Events.MONSTER_KILLED, _on_monster_killed)
	p_game.bus().call("on", Events.WAVE_ENDED, _on_wave_ended)
	p_game.bus().call("on", Events.BOSS_SPAWNED, _on_boss_spawned)
	p_game.bus().call("on", Events.DAY_STARTED, _on_day_started)

	if not _defs.is_empty():
		_start(_defs.keys()[0])


# ---------- 对外服务 ----------

## 未领取奖励的当前任务（按配置顺序）。
func active() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for id: String in _defs.keys():
		if not bool(_started.get(id, false)) or bool(_claimed.get(id, false)):
			continue
		out.append(_public_def(id))
	return out


## 某节点的当前进度。
func progress(quest_id: String) -> int:
	return int(_counts.get(quest_id, 0))


## 某节点的目标数。
func target_of(quest_id: String) -> int:
	if not _defs.has(quest_id):
		return 0
	var def: Dictionary = _defs[quest_id]
	return int(def.get("target", 0))


## 进度是否已达目标（只表示可领奖，不代表已领取）。
func is_complete(quest_id: String) -> bool:
	if not _defs.has(quest_id):
		return false
	var target := target_of(quest_id)
	return target > 0 and progress(quest_id) >= target


## 手动领奖：只有完成且未领取过才成功。
func claim(quest_id: String) -> bool:
	if not _defs.has(quest_id):
		return false
	if bool(_claimed.get(quest_id, false)):
		return false
	if not is_complete(quest_id):
		return false

	_claimed[quest_id] = true
	var def: Dictionary = _defs[quest_id]
	var reward := float(def.get("reward", 0.0))
	var economy: Object = game.call("service", Services.ECONOMY)
	if economy != null:
		economy.call("add", reward)
	game.bus().call("emit", Events.QUEST_COMPLETED, {
		"questId": quest_id, "reward": reward,
	})

	var next_id := _next_unclaimed_id()
	if next_id.is_empty():
		_active_id = ""
	else:
		_start(next_id)
	return true


## 已领取奖励的节点数。
func completed_count() -> int:
	var n := 0
	for id: String in _defs.keys():
		if bool(_claimed.get(id, false)):
			n += 1
	return n


## 全部节点（按配置顺序），count 为当前进度。
func all() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for id: String in _defs.keys():
		out.append(_public_def(id))
	return out


# ---------- 事件推进 ----------

func _on_monster_killed(_payload: Dictionary) -> void:
	_advance("kill")


func _on_wave_ended(_payload: Dictionary) -> void:
	_advance("wave")


func _on_boss_spawned(_payload: Dictionary) -> void:
	_advance("boss")


func _on_day_started(_payload: Dictionary) -> void:
	_advance("day")


## 所有触发类型吻合且未领取的节点都推进一格（不自动领奖）。
func _advance(trigger: String) -> void:
	for id: String in _defs.keys():
		var def: Dictionary = _defs[id]
		if str(def.get("trigger", "")) != trigger:
			continue
		if bool(_claimed.get(id, false)):
			continue
		var target := int(def.get("target", 0))
		if target <= 0:
			continue
		var n := int(_counts.get(id, 0))
		if n >= target:
			continue
		_counts[id] = n + 1


# ---------- 内部 ----------

func _public_def(id: String) -> Dictionary:
	var def: Dictionary = _defs[id].duplicate()
	def["count"] = int(_counts.get(id, 0))
	return def


func _next_unclaimed_id() -> String:
	for id: String in _defs.keys():
		if not bool(_claimed.get(id, false)):
			return id
	return ""


func _start(quest_id: String) -> void:
	if not _defs.has(quest_id) or bool(_started.get(quest_id, false)):
		return
	_started[quest_id] = true
	_active_id = quest_id
	game.bus().call("emit", Events.QUEST_STARTED, {"questId": quest_id})
