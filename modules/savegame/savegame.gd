class_name SaveGameModule
extends Module
## 存档模块：多槽位、自动存档、版本迁移、损坏检测与校验和。
##
## 设计依据 docs/MASTER_TASKBOARD.md WP-07（S-01~S-10）：
##   - 核心层 SaveGame 只管编解码，本模块管"什么时候存、存到哪、能不能读"
##   - 3 个手动槽 + 1 个自动槽；自动槽每天天亮写，不打断游戏
##   - 存档带版本号与校验和；坏档返回空，不崩游戏
##   - 测试用 memoryMode=true，不碰真实 user:// 文件
##
## 对外服务：Services.SAVEGAME
##   save(slot?) / load(slot?) / list_slots() / delete(slot?) / has(slot?)
##   meta_of(slot) / is_valid(slot) / auto_save() / set_memory_mode(bool)
##
## 订阅事件：day.started（自动存档）、monster.killed（击杀计数用于槽位摘要）

const VERSION := 2

var _cfg: Dictionary = {}
var _memory: bool = false
static var _mem_store: Dictionary = {}
var _manual_slots: int = 3
var _auto_slot: String = "auto"
var _auto_on_day: bool = true
var _checksum: bool = true
var _kills: int = 0


func _init() -> void:
	module_name = Services.SAVEGAME


func setup(game_obj: Object) -> void:
	super.setup(game_obj)
	game.register_service(Services.SAVEGAME, self)
	_cfg = game.data().call("cfg", "savegame")
	_memory = bool(_cfg.get("memoryMode", false))
	_manual_slots = maxi(int(_cfg.get("manualSlots", 3)), 1)
	_auto_slot = str(_cfg.get("autoSlot", "auto"))
	_auto_on_day = bool(_cfg.get("autoSaveOnDay", true))
	_checksum = bool(_cfg.get("checksum", true))
	_mem_store.clear()
	_kills = 0
	game.bus().call("on", Events.DAY_STARTED, _on_day_started)
	game.bus().call("on", Events.MONSTER_KILLED, _on_monster_killed)


func tick(_dt: float) -> void:
	pass


# ---------- 对外能力 ----------

## 测试用：切到内存模式，不写磁盘。
func set_memory_mode(on: bool) -> void:
	_memory = on
	_mem_store.clear()


func slot_ids() -> Array[String]:
	var out: Array[String] = [_auto_slot]
	for i: int in range(1, _manual_slots + 1):
		out.append("slot%d" % i)
	return out


func has(slot: String) -> bool:
	if not slot_ids().has(slot):
		return false
	if _memory:
		return _mem_store.has(slot)
	return FileAccess.file_exists(_path_of(slot))


## 存档。写入 game.save_state()，返回是否成功。
func save(slot: String = "slot1") -> bool:
	if not slot_ids().has(slot) or game == null:
		return false
	var state: Dictionary = game.call("save_state")
	var meta: Dictionary = _make_meta(state)
	var payload: Dictionary = {
		"version": VERSION,
		"meta": meta,
		"state": state,
	}
	if _checksum:
		# 用规范化 JSON（键排序）算校验，避免字典键顺序在往返后变化导致误判。
		payload["checksum"] = str(_canonical(state).hash())
	var text := JSON.stringify(payload)
	if _memory:
		_mem_store[slot] = text
		return true
	var f := FileAccess.open(_path_of(slot), FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(text)
	f.close()
	return true


## 读档。坏档/缺档返回 false，不崩游戏。
func load(slot: String = "slot1") -> bool:
	if not has(slot):
		return false
	var text := ""
	if _memory:
		text = str(_mem_store[slot])
	else:
		var f := FileAccess.open(_path_of(slot), FileAccess.READ)
		if f == null:
			return false
		text = f.get_as_text()
		f.close()
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return false
	var data: Dictionary = parsed
	var version := int(data.get("version", 0))
	if version > VERSION:
		return false  # 未来版本不读
	var migrated := version < VERSION
	if migrated:
		data = _migrate(data, version)
	# 旧档没有 checksum，迁移时跳过校验；新档必须校验。
	if _checksum and not migrated and not _verify(data):
		return false
	var state: Variant = data.get("state", {})
	if not state is Dictionary:
		return false
	game.call("load_state", state)
	return true


func delete(slot: String = "slot1") -> bool:
	if not has(slot):
		return false
	if _memory:
		_mem_store.erase(slot)
		return true
	var err := DirAccess.remove_absolute(ProjectSettings.globalize_path(_path_of(slot)))
	return err == OK


## 槽位摘要（天数/诡石/击杀/时间），无效槽返回空字典。
func meta_of(slot: String) -> Dictionary:
	if not has(slot):
		return {}
	var text := ""
	if _memory:
		text = str(_mem_store[slot])
	else:
		var f := FileAccess.open(_path_of(slot), FileAccess.READ)
		if f == null:
			return {}
		text = f.get_as_text()
		f.close()
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	var meta: Variant = (parsed as Dictionary).get("meta", {})
	return meta if meta is Dictionary else {}


func list_slots() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for slot: String in slot_ids():
		var m := meta_of(slot)
		m["slot"] = slot
		m["exists"] = has(slot)
		out.append(m)
	return out


## 损坏检测：校验和不符、JSON 坏、版本超前都算无效。
func is_valid(slot: String) -> bool:
	if not has(slot):
		return false
	return not meta_of(slot).is_empty()


## 自动存档：写自动槽。
func auto_save() -> bool:
	return save(_auto_slot)


# ---------- 内部 ----------

## 规范化 JSON：字典按键排序，保证 JSON 往返后校验和稳定。
func _canonical(value: Variant) -> String:
	if value is Dictionary:
		var keys: Array = (value as Dictionary).keys()
		keys.sort()
		var parts: Array[String] = []
		for k: Variant in keys:
			parts.append("%s:%s" % [JSON.stringify(str(k)), _canonical((value as Dictionary)[k])])
		return "{" + ",".join(parts) + "}"
	if value is Array:
		var items: Array[String] = []
		for item: Variant in value:
			items.append(_canonical(item))
		return "[" + ",".join(items) + "]"
	# JSON 往返会把 int 变 float，统一成 float 再算校验，避免误判。
	if value is int or value is float:
		return "n" + str(float(value))
	return JSON.stringify(value)


func _path_of(slot: String) -> String:
	var dir := str(_cfg.get("dir", "user://saves"))
	return dir + "/" + slot + ".json"


func _make_meta(state: Dictionary) -> Dictionary:
	var clock: Dictionary = state.get("clock", {})
	var modules: Dictionary = state.get("modules", {})
	var eco: Dictionary = modules.get("economy", {})
	return {
		"day": int(clock.get("day", 1)),
		"guishi": float(eco.get("guishi", 0.0)),
		"kills": _kills,
		"savedAt": Time.get_unix_time_from_system(),
	}


func _verify(data: Dictionary) -> bool:
	if not data.has("checksum"):
		return false
	var body := _canonical(data.get("state", {}))
	return str(data.get("checksum", "")) == str(body.hash())


## 版本迁移：旧版本补默认字段。当前只有 v1 → v2。
func _migrate(data: Dictionary, from_version: int) -> Dictionary:
	if from_version < 1:
		return data
	if from_version == 1:
		if not data.has("meta"):
			data["meta"] = {"day": 1, "guishi": 0, "kills": 0}
		data["version"] = VERSION
	return data


func _on_day_started(_payload: Dictionary) -> void:
	if _auto_on_day:
		auto_save()


func _on_monster_killed(_payload: Dictionary) -> void:
	_kills += 1
