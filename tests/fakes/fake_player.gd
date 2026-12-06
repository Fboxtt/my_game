class_name FakePlayer
extends RefCounted
## 假的玩家服务：给诡物模块测试追击/攻击用，不 import 真的 player 模块。

var pos: Vector3 = Vector3.ZERO
var safe: bool = true
var dead: bool = false
var _hp_val: float = 20.0
var _max_hp_val: float = 20.0
var damage_calls: int = 0


func position() -> Vector3:
	return pos


func place(p: Vector3) -> void:
	pos = p


func set_safe(value: bool) -> void:
	safe = value


func is_safe() -> bool:
	return safe


func is_dead() -> bool:
	return dead


func set_hp(value: float) -> void:
	_hp_val = value
	if _hp_val > 0.0:
		dead = false


func hp() -> float:
	return _hp_val


func max_hp() -> float:
	return _max_hp_val


func damage(amount: float, _source: String = "fake") -> bool:
	if dead or amount <= 0.0:
		return false
	damage_calls += 1
	_hp_val = maxf(_hp_val - amount, 0.0)
	if _hp_val <= 0.0:
		dead = true
	return true
