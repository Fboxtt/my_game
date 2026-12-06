class_name FakeMonsters
extends RefCounted
## 假的诡物服务（测试用）。
##
## 给需要"生成诡物 / 数诡物"的模块测试用（比如诡潮）。
## 只实现别的模块真正调用的那几个方法。
##
## 用法：
##     var monsters := FakeMonsters.new()
##     var game := make_game([WavesModule.new()], {"monsters": monsters, "fire": fire})

## 存活诡物：id -> { "kind", "pos" }
var monsters: Dictionary = {}
## 生成过的种类（按顺序）
var spawned_kinds: Array = []
## 测试总线（setup 时注入，用于发 monster.killed）
var _bus: Node = null
## 假粘液区：pos -> 倍率（地形互动测试用）
var slime_mul: float = 1.0
## 生成失败时返回的 id（设为 true 可以模拟"生成不出来"）
var spawn_fails := false

var _next_id: int = 1


func setup(bus_node: Node) -> void:
	_bus = bus_node


func spawn(kind: String, pos: Vector3) -> String:
	if spawn_fails:
		return ""
	var id := "fm%d" % _next_id
	_next_id += 1
	monsters[id] = {"kind": kind, "pos": pos, "hp": 20.0}
	spawned_kinds.append(kind)
	return id


func count() -> int:
	return monsters.size()


func ids() -> Array[String]:
	var result: Array[String] = []
	for id: String in monsters.keys():
		result.append(id)
	return result


func pos_of(id: String) -> Vector3:
	if not monsters.has(id):
		return Vector3.ZERO
	var p: Vector3 = (monsters[id] as Dictionary)["pos"]
	return p


func kind_of(id: String) -> String:
	if not monsters.has(id):
		return ""
	return str((monsters[id] as Dictionary)["kind"])


func hp_of(id: String) -> float:
	if not monsters.has(id):
		return 0.0
	return float((monsters[id] as Dictionary).get("hp", 0.0))


## 假伤害：掉血，归零时发一次 monster.killed（经济假服务会入账）。
func damage(id: String, amount: float) -> bool:
	if not monsters.has(id) or amount <= 0.0:
		return false
	var entry: Dictionary = monsters[id]
	var hp := float(entry.get("hp", 0.0)) - amount
	if hp <= 0.0:
		monsters.erase(id)
		if _bus != null:
			_bus.call("emit", Events.MONSTER_KILLED, {
				"id": id, "kind": str(entry.get("kind", "")),
				"pos": entry.get("pos", Vector3.ZERO), "guishi": 1.0,
			})
		return true
	entry["hp"] = hp
	return true


func clear(_reason: String = "cleared") -> void:
	monsters.clear()


## 假减速查询：统一返回 slime_mul。
func slow_mul_at(_pos: Vector3) -> float:
	return slime_mul
