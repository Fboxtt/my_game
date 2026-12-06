class_name FakeItems
extends RefCounted
## 假的物品服务（测试用）：只实现坊市/NPC/祭塔真正调用的那几个方法。

var defs: Dictionary = {}
var stock: Dictionary = {}


func add_def(item_id: String, def: Dictionary = {}) -> void:
	defs[item_id] = def


func grant(item_id: String) -> bool:
	if not defs.has(item_id):
		return false
	stock[item_id] = int(stock.get(item_id, 0)) + 1
	return true


func take(item_id: String) -> bool:
	if int(stock.get(item_id, 0)) <= 0:
		return false
	var n := int(stock[item_id]) - 1
	if n <= 0:
		stock.erase(item_id)
	else:
		stock[item_id] = n
	return true


func count_of(item_id: String) -> int:
	return int(stock.get(item_id, 0))


func def_of(item_id: String) -> Dictionary:
	return defs.get(item_id, {})


func inventory() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for id: String in stock.keys():
		out.append({"itemId": id, "count": int(stock[id])})
	return out
