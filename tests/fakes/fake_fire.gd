class_name FakeFire
extends RefCounted
## 假的诡火服务（测试用）。
##
## 别的模块的测试需要"诡火能力"但不该 import 真的诡火模块时，用它注册成
## `fire` 服务。只实现别的模块真正调用的那几个方法。
##
## 用法：
##     var fire := FakeFire.new()
##     fire.add_fire("f1", Vector3.ZERO, 5.0)
##     var game := make_game([EconomyModule.new()], {"fire": fire})

## 诡火：id -> { "pos", "radius", "alive", "fuel" }
var fires: Dictionary = {}
## 记录被抽走的燃料：[fire_id, amount]
var drained: Array = []
## 记录被敌对熄灭：[fire_id, reason]
var extinguished: Array = []
## 测试祭塔铜管时手动把某座火标记为损坏
var damaged: Dictionary = {}
## 记录自动修复过的火
var auto_repaired: Array = []


## 加一座诡火。fuel 初始等于 radius（够烧一阵）。
## brightness 默认 0：老测试仍按"诡物能进圈灼烧"跑；需要验证威慑时显式传值。
func add_fire(id: String, pos: Vector3 = Vector3.ZERO, radius: float = 5.0,
		alive: bool = true, brightness: float = 0.0) -> void:
	fires[id] = {
		"pos": pos,
		"radius": radius,
		"alive": alive,
		"fuel": radius,
		"brightness": brightness,
	}


## 改亮度（测试用）。
func set_brightness(id: String, brightness: float) -> void:
	if fires.has(id):
		(fires[id] as Dictionary)["brightness"] = brightness


## 某座诡火是否亮着。
func set_alive(id: String, alive: bool) -> void:
	if fires.has(id):
		(fires[id] as Dictionary)["alive"] = alive


func is_safe(pos: Vector3) -> bool:
	for id: String in fires.keys():
		var f: Dictionary = fires[id]
		if not bool(f["alive"]):
			continue
		var center: Vector3 = f["pos"]
		var dx := pos.x - center.x
		var dz := pos.z - center.z
		var r := float(f["radius"])
		if dx * dx + dz * dz <= r * r:
			return true
	return false


func radius_of(id: String) -> float:
	if not fires.has(id) or not bool((fires[id] as Dictionary)["alive"]):
		return 0.0
	return float((fires[id] as Dictionary)["radius"])


func is_alive(id: String) -> bool:
	return fires.has(id) and bool((fires[id] as Dictionary)["alive"])


## 当前亮度；熄灭为 0。
func brightness_of(id: String) -> float:
	if not fires.has(id) or not bool((fires[id] as Dictionary)["alive"]):
		return 0.0
	return float((fires[id] as Dictionary)["brightness"])


func fire_ids() -> Array[String]:
	var result: Array[String] = []
	for id: String in fires.keys():
		result.append(id)
	return result


func pos_of(id: String) -> Vector3:
	if not fires.has(id):
		return Vector3.ZERO
	var p: Vector3 = (fires[id] as Dictionary)["pos"]
	return p


## 假诡火不真的烧燃料，加燃料只返回 0。
func add_fuel(_id: String, _amount: float) -> float:
	return 0.0


## 抽燃料：记录下来，燃料抽干就熄灭。
func drain_fuel(id: String, amount: float) -> float:
	if not fires.has(id) or amount <= 0.0:
		return 0.0
	var f: Dictionary = fires[id]
	if not bool(f["alive"]):
		return 0.0
	var before := float(f["fuel"])
	var after := maxf(before - amount, 0.0)
	f["fuel"] = after
	drained.append([id, amount])
	if after <= 0.0:
		f["alive"] = false
	return before - after


## 敌对熄灭：记录原因并熄灭。
func extinguish(id: String, reason: String) -> bool:
	if not fires.has(id) or not bool((fires[id] as Dictionary)["alive"]):
		return false
	(fires[id] as Dictionary)["alive"] = false
	extinguished.append([id, reason])
	return true


## 当前燃料量。
func fuel_of(id: String) -> float:
	if not fires.has(id):
		return 0.0
	return float((fires[id] as Dictionary)["fuel"])


## 假诡火容量取初始燃料值（add_fire 时 fuel=radius）。
func capacity_of(id: String) -> float:
	if not fires.has(id):
		return 0.0
	return float((fires[id] as Dictionary).get("radius", 0.0))


## 假诡火默认 1 级；需要测试抗熄灭阈值时显式设置。
func level_of(_id: String) -> int:
	return 1


func repair_cost_of(_id: String) -> float:
	return 3.0


## 假火是否损坏（祭塔铜管测试用）。
func is_damaged(id: String) -> bool:
	return bool(damaged.get(id, false))


## 免费自动修复：只清损坏态并点亮，不动燃料。
func auto_repair(id: String) -> bool:
	if not bool(damaged.get(id, false)):
		return false
	damaged.erase(id)
	if fires.has(id):
		(fires[id] as Dictionary)["alive"] = true
	auto_repaired.append(id)
	return true


func damage_reason_of(_id: String) -> String:
	return ""


func is_quenched(_id: String) -> bool:
	return false
