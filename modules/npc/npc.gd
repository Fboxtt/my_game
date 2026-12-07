class_name NpcModule
extends Module
## 站点 NPC 与同伴：赠礼提升好感，达阈值招募，已招募同伴提供被动加成。
##
## 只通过服务取用 items / economy，不改其他模块内部实现。
## 数值与对白来自 data/config/npc.json。
##
## 对外能力（服务名见 core/services.gd）：
##   talk / gift / affinity_of / recruit / companions / bonus_of / recruited
## 订阅事件：monster.killed
## 发出事件：npc.affinityChanged / npc.recruited

## 好感：npcId -> int
var _affinity: Dictionary = {}
## 已招募：npcId -> true
var _recruited: Dictionary = {}
## NPC 定义：npcId -> Dictionary（保持配置顺序）
var _defs: Dictionary = {}
## 配置缓存
var _cfg: Dictionary = {}


func _init() -> void:
	module_name = Services.NPC


func setup(game: Object) -> void:
	super.setup(game)
	game.register_service(Services.NPC, self)
	_cfg = game.data().call("cfg", "npc")
	var entries: Array = _cfg.get("npcs", [])
	for entry: Variant in entries:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var def: Dictionary = entry
		var id := str(def.get("id", ""))
		if id.is_empty():
			continue
		_defs[id] = def
	game.bus().call("on", Events.MONSTER_KILLED, _on_monster_killed)


func tick(_dt: float) -> void:
	pass


# ---------- 对外服务 ----------

## 对白：未招募用 greeting，已招募用 line；不存在的 NPC 返回空串。
func talk(npc_id: String) -> String:
	if not _defs.has(npc_id):
		return ""
	var def: Dictionary = _defs[npc_id]
	if _recruited.has(npc_id):
		return str(def.get("line", ""))
	return str(def.get("greeting", ""))


## 赠礼：只有物品是该 NPC 喜欢的礼物且库存扣除成功才加好感；
## 送错东西直接返回 false，不消耗物品。
func gift(npc_id: String, item_id: String) -> bool:
	if not _defs.has(npc_id):
		return false
	var def: Dictionary = _defs[npc_id]
	if item_id != str(def.get("giftItem", "")):
		return false
	var items_obj: Object = game.call("service", Services.ITEMS)
	if items_obj == null or not bool(items_obj.call("take", item_id)):
		return false
	var gain := int(def.get("giftAffinity", 1))
	var value := int(_affinity.get(npc_id, 0)) + gain
	_affinity[npc_id] = value
	game.bus().call("emit", Events.NPC_AFFINITY, {"npcId": npc_id, "affinity": value})
	return true


## 好感值；不存在的 NPC 返回 0。
func affinity_of(npc_id: String) -> int:
	return int(_affinity.get(npc_id, 0))


## 招募：好感达到 recruitAt 且未招募时成功，并发出招募事件。
func recruit(npc_id: String) -> bool:
	if not _defs.has(npc_id) or _recruited.has(npc_id):
		return false
	var def: Dictionary = _defs[npc_id]
	if affinity_of(npc_id) < int(def.get("recruitAt", 0)):
		return false
	_recruited[npc_id] = true
	game.bus().call("emit", Events.NPC_RECRUITED, {"npcId": npc_id})
	return true


## 已招募同伴的 id 列表（按配置顺序）。
func companions() -> Array[String]:
	var result: Array[String] = []
	for id: String in _defs.keys():
		if _recruited.has(id):
			result.append(id)
	return result


## 已招募同伴的某项加成之和。
func bonus_of(key: String) -> float:
	var total := 0.0
	for id: String in _defs.keys():
		if not _recruited.has(id):
			continue
		var def: Dictionary = _defs[id]
		var bonus: Dictionary = def.get("bonus", {})
		if bonus.has(key):
			total += float(bonus[key])
	return total


## 是否已招募；不存在的 NPC 返回 false。
func recruited(npc_id: String) -> bool:
	return _recruited.has(npc_id)


# ---------- 内部 ----------

## 击杀额外诡石：按已招募同伴的 guishiMul 总和加成，不修改 economy 内部。
func _on_monster_killed(payload: Dictionary) -> void:
	var mul := bonus_of("guishiMul")
	if mul <= 0.0:
		return
	var eco: Object = game.call("service", Services.ECONOMY)
	if eco == null:
		return
	var extra := float(payload.get("guishi", 0.0)) * mul
	if extra > 0.0:
		eco.call("add", extra)
