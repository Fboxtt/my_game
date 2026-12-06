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
## 生成失败时返回的 id（设为 true 可以模拟"生成不出来"）
var spawn_fails := false

var _next_id: int = 1


func spawn(kind: String, pos: Vector3) -> String:
	if spawn_fails:
		return ""
	var id := "fm%d" % _next_id
	_next_id += 1
	monsters[id] = {"kind": kind, "pos": pos}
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


func clear(_reason: String = "cleared") -> void:
	monsters.clear()
