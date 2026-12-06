class_name FakeEconomy
extends RefCounted
## 假的经济服务（测试用）。
##
## 给需要"诡石账本"的模块测试用。行为与真经济模块的账本部分一致：
## 监听 `monster.killed`，按载荷里的 guishi 入账。
##
## 用法：
##     var eco := FakeEconomy.new()
##     var game := make_game([MonstersModule.new()], {"economy": eco, "fire": fire})
##     # make_game 会自动调用 setup(bus) 完成订阅

var guishi: float = 10.0

var _bus: Node = null


## 由 testkit 的 make_game 调用：订阅击杀事件。
func setup(bus_node: Node) -> void:
	_bus = bus_node
	if _bus != null:
		_bus.call("on", Events.MONSTER_KILLED, _on_monster_killed)


func get_guishi() -> float:
	return guishi


func add(amount: float) -> void:
	if amount > 0.0:
		guishi += amount


func spend(amount: float) -> bool:
	if amount < 0.0 or guishi < amount:
		return false
	guishi -= amount
	return true


func can_afford(amount: float) -> bool:
	return guishi >= amount


func _on_monster_killed(payload: Dictionary) -> void:
	var reward := float(payload.get("guishi", 0.0))
	if reward > 0.0:
		add(reward)
