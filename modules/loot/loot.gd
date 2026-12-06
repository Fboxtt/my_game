class_name LootModule
extends Module
## 异宝掉落与品级：击杀按数据抽掉落，进背包，可卖成诡石。
##
## 只订阅 monster.killed；不改 monsters / economy 的内部逻辑。
## 品级体系来自 worldbook/06：白→绿→蓝→黄→紫→红→七彩。
##
## 对外能力（服务名见 core/services.gd）：
##   items / count / count_by_grade / best_grade / sell
## 订阅事件：monster.killed
## 发出事件：loot.dropped

var _items: Dictionary = {}  # 掉落 id -> 条目
var _cfg: Dictionary = {}
var _grades: Array[Dictionary] = []
var _grade_index: Dictionary = {}
var _items_by_id: Dictionary = {}
var _next_id: int = 1


func _init() -> void:
	module_name = Services.LOOT


func setup(game: Object) -> void:
	super.setup(game)
	game.register_service(Services.LOOT, self)
	_cfg = game.data().call("cfg", "loot")
	for entry: Variant in _cfg.get("grades", []):
		var grade: Dictionary = entry
		_grades.append(grade)
		_grade_index[str(grade.get("id", ""))] = _grades.size() - 1
	for entry: Variant in _cfg.get("items", []):
		var item: Dictionary = entry
		var id := str(item.get("id", ""))
		if not id.is_empty():
			_items_by_id[id] = item
	game.bus().call("on", Events.MONSTER_KILLED, _on_monster_killed)


func tick(_dt: float) -> void:
	pass


# ---------- 背包服务 ----------

func items() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for id: String in _items.keys():
		result.append(_items[id])
	return result


func count() -> int:
	return _items.size()


func count_by_grade(grade: String) -> int:
	var result := 0
	for entry: Dictionary in _items.values():
		if str(entry.get("grade", "")) == grade:
			result += 1
	return result


## 背包里最高品级；空背包返回空字符串。
func best_grade() -> String:
	var best := -1
	for entry: Dictionary in _items.values():
		var index := int(_grade_index.get(str(entry.get("grade", "")), -1))
		if index > best:
			best = index
	return "" if best < 0 else str(_grades[best].get("id", ""))


## 卖掉一件异宝，按品级基础价入账。成功返回 true。
func sell(item_id: String) -> bool:
	if not _items.has(item_id):
		return false
	var entry: Dictionary = _items[item_id]
	var eco: Object = game.call("service", Services.ECONOMY)
	if eco == null:
		return false
	var value := float(entry.get("value", 0.0))
	eco.call("add", value)
	_items.erase(item_id)
	return true


# ---------- 内部 ----------

func _on_monster_killed(payload: Dictionary) -> void:
	var kind := str(payload.get("kind", ""))
	var chances: Dictionary = _cfg.get("dropChance", {})
	var chance := float(chances.get(kind, _cfg.get("defaultChance", 0.0)))
	if chance <= 0.0 or game.rng.next() >= chance:
		return
	var grade := _roll_grade()
	if grade.is_empty():
		return
	var item := _pick_item(grade, kind)
	if item.is_empty():
		return
	var id := "l%d" % _next_id
	_next_id += 1
	var grade_value := 0.0
	for g: Dictionary in _grades:
		if str(g.get("id", "")) == grade:
			grade_value = float(g.get("value", 0.0))
			break
	var entry := {
		"id": id,
		"itemId": str(item.get("id", "")),
		"name": str(item.get("name", "")),
		"grade": grade,
		"value": float(item.get("value", grade_value)),
		"monsterKind": kind,
		"pos": payload.get("pos", Vector3.ZERO),
	}
	_items[id] = entry
	game.bus().call("emit", Events.LOOT_DROPPED, {
		"id": id,
		"itemId": str(item.get("id", "")),
		"name": str(item.get("name", "")),
		"grade": grade,
		"monsterKind": kind,
		"pos": entry["pos"],
	})


func _roll_grade() -> String:
	if _grades.is_empty():
		return ""
	var total := 0.0
	for g: Dictionary in _grades:
		total += maxf(0.0001, float(g.get("weight", 1.0)))
	var roll: float = game.rng.next() * total
	var acc := 0.0
	for g: Dictionary in _grades:
		acc += maxf(0.0001, float(g.get("weight", 1.0)))
		if roll <= acc:
			return str(g.get("id", ""))
	return str(_grades[_grades.size() - 1].get("id", ""))


func _pick_item(grade: String, kind: String) -> Dictionary:
	var preferred: Array[Dictionary] = []
	var fallback: Array[Dictionary] = []
	for item: Dictionary in _items_by_id.values():
		if str(item.get("grade", "")) != grade:
			continue
		fallback.append(item)
		var kinds: Array = item.get("kinds", [])
		if kinds.is_empty() or kinds.has(kind):
			preferred.append(item)
	var pool := preferred if not preferred.is_empty() else fallback
	if pool.is_empty():
		return {}
	var picked: Variant = game.rng.pick(pool)
	return picked as Dictionary
