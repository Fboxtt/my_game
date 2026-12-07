class_name StoryModule
extends Module
## 剧情模块：章节推进、进度标记(flag)、对话数据、成就（WP-08）。
##
## 设计依据 docs/STORY_AND_QUESTS.md：
##   - 章节用 flag / 事件计数 / 天数判定完成，不用「当前章节号」硬判
##     （玩家天数推进速度不一，用章节号会错位）
##   - 任务步骤用已有事件做条件，不为每个任务新增事件
##   - 对话数据驱动：lines + choices + effects，可回看历史
##   - 成就用 trigger 事件累计计数
##
## 对外服务：Services.STORY
##   flag(key) / set_flag(key,val) / has_flag(key) / flags()
##   current_chapter() / chapter_def() / chapter_title() / chapter_progress()
##   chapters() / next_teaser() / start_chapter(idx) / chapter_completed_count()
##   start_dialog(id) / active_dialog() / dialog_lines() / dialog_choices()
##   advance_dialog() / choose_dialog(idx) / end_dialog() / dialog_history()
##   achievements() / unlocked(id) / unlock_count() / achievement_progress(id)
##
## 订阅事件：大量（章节条件 + 成就 trigger 共用）
## 发出事件：chapter.started / chapter.completed / dialog.started / dialog.ended
##           flag.changed / achievement.unlocked

var _chapters: Array = []
var _flags: Dictionary = {}
var _ach_defs: Dictionary = {}
var _ach_counts: Dictionary = {}
var _ach_unlocked: Dictionary = {}
var _dialogs: Dictionary = {}

# 章节进度：ch_id -> {"done": bool, "progress": float}
var _chapter_state: Dictionary = {}
var _current_chapter: int = -1
var _completed_chapters: int = 0

# 对话播放状态
var _active_dialog: String = ""
var _dialog_def: Dictionary = {}
var _line_cursor: int = 0
var _dialog_history: Array = []
var _history_max: int = 40

# 章节条件事件计数：event_key -> count
var _event_counts: Dictionary = {}


func _init() -> void:
	module_name = Services.STORY


func setup(game_obj: Object) -> void:
	super.setup(game_obj)
	game.register_service(Services.STORY, self)

	var cfg: Dictionary = game.data().call("cfg", "story")
	_chapters = _arr_of(cfg.get("chapters", [])).duplicate()
	_flags = _dict_of(cfg.get("flags", {})).duplicate()
	_history_max = maxi(int(cfg.get("dialogHistoryMax", 40)), 1)
	for ach: Variant in cfg.get("achievements", []):
		if ach is Dictionary:
			var d: Dictionary = (ach as Dictionary).duplicate()
			var id := str(d.get("id", ""))
			if id.is_empty():
				continue
			_ach_defs[id] = d
			_ach_counts[id] = 0
			_ach_unlocked[id] = false

	var dlg_cfg: Dictionary = game.data().call("cfg", "dialogues")
	_dialogs = _dict_of(dlg_cfg.get("dialogues", {})).duplicate()

	_chapter_state.clear()
	_event_counts.clear()
	_completed_chapters = 0
	_current_chapter = -1
	_active_dialog = ""
	_dialog_def = {}
	_line_cursor = 0
	_dialog_history.clear()

	_subscribe_events()

	# 自动开始第一章
	if not _chapters.is_empty():
		start_chapter(0)


func _dict_of(v: Variant) -> Dictionary:
	return v if v is Dictionary else {}


func _arr_of(v: Variant) -> Array:
	return v if v is Array else []


func _subscribe_events() -> void:
	var bus: Node = game.bus()
	# 章节条件与成就 trigger 共用的事件；bind 事件名进回调
	for ev: String in [
		Events.MONSTER_KILLED, Events.TRAP_CLEARED, Events.BUILDING_PLACED,
		Events.WAVE_ENDED, Events.DAY_STARTED, Events.QUEST_COMPLETED,
		Events.FIRE_REPAIRED, Events.RITUAL_SACRIFICED, Events.MARKET_PURCHASED,
		Events.LAW_UNLOCKED, Events.ITEM_APPRAISED, Events.NPC_RECRUITED,
		Events.LOOT_DROPPED, Events.BUILDING_UPGRADED, Events.RESOURCE_CHANGED,
	]:
		bus.call("on", ev, _on_event.bind(ev))


# ---------- flag ----------

func flag(key: String) -> bool:
	return bool(_flags.get(key, false))


func has_flag(key: String) -> bool:
	return _flags.has(key)


func flags() -> Dictionary:
	return _flags.duplicate()


func set_flag(key: String, value: bool) -> void:
	if key.is_empty():
		return
	var old := bool(_flags.get(key, false))
	_flags[key] = value
	if old != value:
		game.bus().call("emit", Events.FLAG_CHANGED, {"flag": key, "value": value})
	_check_chapters()
	_check_flag_achievements()


# ---------- 章节 ----------

func chapters() -> Array:
	var out: Array = []
	for ch: Variant in _chapters:
		var d: Dictionary = (ch as Dictionary).duplicate()
		var id := str(d.get("id", ""))
		var st: Dictionary = _dict_of(_chapter_state.get(id, {}))
		d["done"] = bool(st.get("done", false))
		d["progress"] = float(st.get("progress", 0.0))
		out.append(d)
	return out


func chapter_count() -> int:
	return _chapters.size()


func current_chapter() -> int:
	return _current_chapter


func chapter_def(chapter: int = -1) -> Dictionary:
	var idx := chapter if chapter >= 0 else _current_chapter
	if idx < 0 or idx >= _chapters.size():
		return {}
	return (_chapters[idx] as Dictionary).duplicate()


func chapter_title(chapter: int = -1) -> String:
	return str(chapter_def(chapter).get("title", ""))


func next_teaser() -> String:
	var d := chapter_def()
	return str(d.get("nextTeaser", ""))


func chapter_completed_count() -> int:
	return _completed_chapters


func chapter_progress() -> float:
	var d := chapter_def()
	var id := str(d.get("id", ""))
	var st: Dictionary = _dict_of(_chapter_state.get(id, {}))
	return float(st.get("progress", 0.0))


func start_chapter(idx: int) -> bool:
	if idx < 0 or idx >= _chapters.size():
		return false
	var d: Dictionary = _chapters[idx]
	if bool(_dict_of(_chapter_state.get(str(d.get("id", "")), {})).get("done", false)):
		return false
	_current_chapter = idx
	var id := str(d.get("id", ""))
	if not _chapter_state.has(id):
		_chapter_state[id] = {"done": false, "progress": 0.0}
	game.bus().call("emit", Events.CHAPTER_STARTED, {
		"chapter": int(d.get("chapter", idx)), "title": str(d.get("title", "")),
	})
	_check_chapters()
	return true


## 由条件满足触发；发 chapter.completed 并自动开下一章。
func complete_chapter(idx: int) -> bool:
	if idx < 0 or idx >= _chapters.size():
		return false
	var d: Dictionary = _chapters[idx]
	var id := str(d.get("id", ""))
	var st: Dictionary = _dict_of(_chapter_state.get(id, {}))
	if bool(st.get("done", false)):
		return false
	st["done"] = true
	st["progress"] = 1.0
	_chapter_state[id] = st
	_completed_chapters += 1
	game.bus().call("emit", Events.CHAPTER_COMPLETED, {
		"chapter": int(d.get("chapter", idx)),
		"stats": {"guishi": 0, "days": int(d.get("chapter", idx))},
	})
	# 奖励诡石
	var reward: Dictionary = _dict_of(d.get("reward", {}))
	var g := float(reward.get("guishi", 0.0))
	if g > 0.0:
		var eco: Object = game.call("service", Services.ECONOMY)
		if eco != null:
			eco.call("add", g)
	if idx + 1 < _chapters.size():
		start_chapter(idx + 1)
	return true


func _check_chapters() -> void:
	if _current_chapter < 0 or _current_chapter >= _chapters.size():
		return
	var d: Dictionary = _chapters[_current_chapter]
	var cond: Dictionary = _dict_of(d.get("condition", {}))
	if _condition_met(cond):
		complete_chapter(_current_chapter)


func _condition_met(cond: Dictionary) -> bool:
	var typ := str(cond.get("type", ""))
	match typ:
		"flag":
			return flag(str(cond.get("key", ""))) == bool(cond.get("value", true))
		"event":
			var key := str(cond.get("key", ""))
			return int(_event_counts.get(key, 0)) >= int(cond.get("target", 1))
		"day":
			var clock: Object = game.clock
			var day := 0
			if clock != null and clock.get("day") != null:
				day = int(clock.get("day"))
			return day >= int(cond.get("value", 1))
		_:
			return false


# ---------- 对话 ----------

func start_dialog(id: String) -> bool:
	if not _dialogs.has(id):
		return false
	_active_dialog = id
	_dialog_def = _dict_of(_dialogs[id]).duplicate()
	_line_cursor = 0
	game.bus().call("emit", Events.DIALOG_STARTED, {
		"id": id, "speaker": str(_dialog_def.get("speaker", "")),
	})
	return true


func active_dialog() -> String:
	return _active_dialog


func dialog_lines() -> Array:
	return _arr_of(_dialog_def.get("lines", [])).duplicate()


func dialog_choices() -> Array:
	return _arr_of(_dialog_def.get("choices", [])).duplicate()


func current_line() -> Dictionary:
	var lines := _arr_of(_dialog_def.get("lines", []))
	if _line_cursor < lines.size():
		return (lines[_line_cursor] as Dictionary).duplicate()
	return {}


func line_cursor() -> int:
	return _line_cursor


func line_count() -> int:
	return _arr_of(_dialog_def.get("lines", [])).size()


## 推进到下一句。全部播完后停在末尾（此时有 choices 等待选择）。
func advance_dialog() -> bool:
	var lines := _arr_of(_dialog_def.get("lines", []))
	if _line_cursor < lines.size():
		_line_cursor += 1
		return true
	return false


func dialog_finished() -> bool:
	return _line_cursor >= _arr_of(_dialog_def.get("lines", [])).size()


## 选择一个选项：执行 effects，跳到 next 对话或结束。
func choose_dialog(idx: int) -> bool:
	if _active_dialog.is_empty():
		return false
	if not dialog_finished():
		return false
	var choices := _arr_of(_dialog_def.get("choices", []))
	if idx < 0 or idx >= choices.size():
		return false
	var choice: Dictionary = (choices[idx] as Dictionary).duplicate()
	_apply_effects(_dict_of(choice.get("effects", {})))
	var text := str(choice.get("text", ""))
	var next := str(choice.get("next", ""))
	game.bus().call("emit", Events.DIALOG_ENDED, {"id": _active_dialog, "choice": text})
	_dialog_history.append({"id": _active_dialog, "choice": text})
	if _dialog_history.size() > _history_max:
		_dialog_history.pop_front()
	if not next.is_empty() and _dialogs.has(next):
		return start_dialog(next)
	end_dialog()
	return true


func _apply_effects(effects: Dictionary) -> void:
	if effects.has("flag"):
		set_flag(str(effects.get("flag", "")), bool(effects.get("value", true)))
	if effects.has("guishi"):
		var eco: Object = game.call("service", Services.ECONOMY)
		if eco != null:
			eco.call("add", float(effects.get("guishi", 0.0)))
	if effects.has("sanity"):
		var mind: Object = game.call("service", Services.MIND)
		var delta := float(effects.get("sanity", 0.0))
		if mind != null:
			if delta < 0.0:
				mind.call("drain", "player", -delta, "剧情选择")
			else:
				mind.call("restore_san", "player", delta, "剧情选择")
	if effects.has("reputation"):
		var faction: Object = game.call("service", Services.FACTION)
		if faction != null:
			faction.call("add_reputation", int(effects.get("reputation", 0)))
	# 任意事件型效果，如 "item.appraised": true
	for key: Variant in effects.keys():
		var k := str(key)
		if k in ["flag", "value", "guishi", "sanity", "reputation"]:
			continue
		if bool(effects[key]):
			game.bus().call("emit", k, {})


func end_dialog() -> void:
	_active_dialog = ""
	_dialog_def = {}
	_line_cursor = 0


func dialog_history() -> Array:
	return _dialog_history.duplicate()


# ---------- 成就 ----------

func achievements() -> Array:
	var out: Array = []
	for id: String in _ach_defs.keys():
		var d: Dictionary = (_ach_defs[id] as Dictionary).duplicate()
		d["unlocked"] = bool(_ach_unlocked.get(id, false))
		d["progress"] = int(_ach_counts.get(id, 0))
		out.append(d)
	return out


func unlocked(id: String) -> bool:
	return bool(_ach_unlocked.get(id, false))


func unlock_count() -> int:
	var n := 0
	for id: String in _ach_unlocked.keys():
		if bool(_ach_unlocked[id]):
			n += 1
	return n


func achievement_progress(id: String) -> int:
	return int(_ach_counts.get(id, 0))


# ---------- 事件推进 ----------

## 事件推进：总线先传 payload，bind 的事件名作为最后一个参数追加。
func _on_event(payload: Dictionary, event_name: String) -> void:
	_event_counts[event_name] = int(_event_counts.get(event_name, 0)) + 1
	# 章节条件
	_check_chapters()

	# 资源型成就：用当前值（不是累加次数），key=guishi
	var resource_value := -1.0
	var ach_event := event_name
	if event_name == Events.RESOURCE_CHANGED and str(payload.get("key", "")) == "guishi":
		resource_value = float(payload.get("value", 0.0))
		ach_event = "resource.guishi"

	for id: String in _ach_defs.keys():
		var d: Dictionary = _ach_defs[id]
		if str(d.get("trigger", "")) != ach_event:
			continue
		if bool(_ach_unlocked.get(id, false)):
			continue
		var n: int
		if resource_value >= 0.0:
			n = int(resource_value)
		else:
			n = int(_ach_counts.get(id, 0)) + 1
		_ach_counts[id] = n
		if n >= int(d.get("target", 1)):
			_ach_unlocked[id] = true
			game.bus().call("emit", Events.ACHIEVEMENT_UNLOCKED, {
				"id": id, "title": str(d.get("title", "")),
			})


func _check_flag_achievements() -> void:
	for id: String in _ach_defs.keys():
		var d: Dictionary = _ach_defs[id]
		var trig := str(d.get("trigger", ""))
		if not trig.begins_with("flag."):
			continue
		if bool(_ach_unlocked.get(id, false)):
			continue
		var key := trig.substr(5)
		if flag(key):
			_ach_counts[id] = int(d.get("target", 1))
			_ach_unlocked[id] = true
			game.bus().call("emit", Events.ACHIEVEMENT_UNLOCKED, {
				"id": id, "title": str(d.get("title", "")),
			})
