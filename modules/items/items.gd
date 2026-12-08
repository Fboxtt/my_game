class_name ItemsModule
extends Module
## 物品与装备：把 loot 掉落的异宝收进统一库存，装备加成、消耗品生效。
##
## 只订阅 loot.dropped；装备通过服务暴露加成，其他模块按需取用。
## 数值来自 data/items/definitions.json。
##
## 对外能力（服务名见 core/services.gd）：
##   inventory / grant / take / equip / unequip / equipped / use / bonus_of / slot_of
##   inventory_detailed / bonuses / kind_of / items_by_kind（UI 面板只读）
## 订阅事件：loot.dropped
## 发出事件：item.equipped / item.unequipped / item.consumed
##
## UI-01 键映射（详见 docs/ITEMS_DESIGN.md）：
##   visibilityMul -> 人物 vision（乘性）；radiusMul / damageMul 是场景键，
##   不进人物属性面板；attrs.* 直接加成长属性。

## 库存：itemId -> 数量
var _stock: Dictionary = {}
## 已装备：slot -> itemId
var _equipped: Dictionary = {}
## 物品定义：itemId -> 定义
var _defs: Dictionary = {}
## 槽位列表
var _slots: Array[String] = []


func _init() -> void:
	module_name = Services.ITEMS


func setup(game: Object) -> void:
	super.setup(game)
	game.register_service(Services.ITEMS, self)
	var defs: Dictionary = game.data().call("item", "definitions")
	for entry: Variant in defs.get("slots", []):
		_slots.append(str(entry))
	for id: String in defs.get("items", {}):
		var item: Dictionary = defs["items"][id]
		_defs[id] = item
	game.bus().call("on", Events.LOOT_DROPPED, _on_loot_dropped)


func tick(_dt: float) -> void:
	pass


# ---------- 库存服务 ----------

## 库存快照：["itemId", count] 字典数组。
func inventory() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for id: String in _stock.keys():
		result.append({"itemId": id, "count": int(_stock[id])})
	return result


## 某物品数量。
func count_of(item_id: String) -> int:
	return int(_stock.get(item_id, 0))


## 直接发放一件物品（坊市购买、祭塔奖励用）。成功返回 true。
func grant(item_id: String) -> bool:
	if not _defs.has(item_id):
		return false
	_stock[item_id] = int(_stock.get(item_id, 0)) + 1
	return true


## 从库存移除一件物品（坊市出售、赠礼用）。成功返回 true。
func take(item_id: String) -> bool:
	if int(_stock.get(item_id, 0)) <= 0:
		return false
	var n := int(_stock[item_id]) - 1
	if n <= 0:
		_stock.erase(item_id)
	else:
		_stock[item_id] = n
	return true


## 物品定义。
func def_of(item_id: String) -> Dictionary:
	return _defs.get(item_id, {})


## 可用槽位列表。
func slots() -> Array[String]:
	return _slots


## 库存明细（UI 面板用）：[{itemId, count, kind, name, desc, effects, stack}]。
func inventory_detailed() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for entry: Dictionary in inventory():
		var id := str(entry.get("itemId", ""))
		var def: Dictionary = _defs.get(id, {})
		result.append({
			"itemId": id,
			"count": int(entry.get("count", 0)),
			"kind": str(def.get("kind", "material")),
			"name": str(def.get("name", id)),
			"desc": str(def.get("desc", "")),
			"effects": def.get("effects", {}),
			"stack": bool(def.get("stack", false)),
		})
	return result


## 按种类筛选库存（material / consumable / equipment / blueprint）。
func items_by_kind(kind: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for entry: Dictionary in inventory_detailed():
		if str(entry.get("kind", "")) == kind:
			result.append(entry)
	return result


## 某物品种类。
func kind_of(item_id: String) -> String:
	return str((_defs.get(item_id, {}) as Dictionary).get("kind", ""))


## 当前装备提供的全部加成（UI-14 用）：{effectKey: total}。
func bonuses() -> Dictionary:
	var result: Dictionary = {}
	for slot: String in _equipped.keys():
		var def: Dictionary = _defs.get(str(_equipped[slot]), {})
		for key: Variant in (def.get("effects", {}) as Dictionary).keys():
			result[str(key)] = float(result.get(str(key), 0.0)) + float(
				(def["effects"] as Dictionary)[key]
			)
	return result


# ---------- 装备 ----------

## 装备一件物品。成功返回 true；换装会卸下同槽位的旧件。
func equip(item_id: String, owner_id: String = "player") -> bool:
	if int(_stock.get(item_id, 0)) <= 0:
		return false
	var def: Dictionary = _defs.get(item_id, {})
	if str(def.get("kind", "")) != "equipment":
		return false
	var slot := str(def.get("slot", ""))
	if slot.is_empty() or not _slots.has(slot):
		return false
	# 同槽位已装同一件：幂等返回 false，不做无意义的换装
	var old := str(_equipped.get(slot, ""))
	if old == item_id:
		return false
	# 同槽位有别的旧件：先卸下
	if not old.is_empty():
		_equipped.erase(slot)
		game.bus().call("emit", Events.ITEM_UNEQUIPPED, {"itemId": old, "slot": slot})
	_equipped[slot] = item_id
	game.bus().call("emit", Events.ITEM_EQUIPPED, {
		"itemId": item_id, "slot": slot, "ownerId": owner_id,
	})
	return true


## 卸下某槽位的装备。
func unequip(slot: String) -> bool:
	if not _equipped.has(slot):
		return false
	var item_id := str(_equipped[slot])
	_equipped.erase(slot)
	game.bus().call("emit", Events.ITEM_UNEQUIPPED, {"itemId": item_id, "slot": slot})
	return true


## 某槽位当前装备的 itemId；空槽返回空串。
func equipped(slot: String) -> String:
	return str(_equipped.get(slot, ""))


# ---------- 消耗品 ----------

## 使用一个消耗品。成功返回 true，效果通过 item.consumed 事件广播，
## 具体生效由监听方（如 player / fire）处理，这里不改别人的内部状态。
func use(item_id: String) -> bool:
	if int(_stock.get(item_id, 0)) <= 0:
		return false
	var def: Dictionary = _defs.get(item_id, {})
	if str(def.get("kind", "")) != "consumable":
		return false
	var effects: Dictionary = def.get("effects", {})
	if effects.is_empty():
		return false
	_consume(item_id)
	for key: String in effects.keys():
		game.bus().call("emit", Events.ITEM_CONSUMED, {
			"itemId": item_id, "effect": key,
		})
	return true


## 物品效果值总和（只统计已装备的加成）。
func bonus_of(key: String) -> float:
	var total := 0.0
	for slot: String in _equipped.keys():
		var id := str(_equipped[slot])
		var def: Dictionary = _defs.get(id, {})
		var effects: Dictionary = def.get("effects", {})
		if effects.has(key):
			total += float(effects[key])
	return total


# ---------- 内部 ----------

func _on_loot_dropped(payload: Dictionary) -> void:
	var item_id := str(payload.get("itemId", ""))
	if item_id.is_empty():
		return
	_stock[item_id] = int(_stock.get(item_id, 0)) + 1


func _consume(item_id: String) -> void:
	var n := int(_stock.get(item_id, 0)) - 1
	if n <= 0:
		_stock.erase(item_id)
	else:
		_stock[item_id] = n
