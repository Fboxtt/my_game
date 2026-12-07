class_name FakePlayer
extends RefCounted
## 假的玩家服务：给诡物模块测试追击/攻击用，不 import 真的 player 模块。

var pos: Vector3 = Vector3.ZERO
var safe: bool = true
var dead: bool = false
var _hp_val: float = 20.0
var _max_hp_val: float = 20.0
var damage_calls: int = 0
var charm_left: float = 0.0
var charm_sources: Array = []
## 修行永久加成（stat -> 累加值）
var bonuses: Dictionary = {}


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
	return _max_hp_val + float(bonuses.get("maxHp", 0.0))


func add_bonus(stat: String, value: float) -> void:
	bonuses[stat] = float(bonuses.get(stat, 0.0)) + value
	if stat == "maxHp":
		set_hp(mini(_hp_val + value, max_hp()))


func set_bonus(stat: String, value: float) -> void:
	if value == 0.0:
		bonuses.erase(stat)
	else:
		bonuses[stat] = value
	_hp_val = mini(_hp_val, max_hp())


func bonus_of(stat: String) -> float:
	return float(bonuses.get(stat, 0.0))


func drain_max_hp(amount: float) -> bool:
	if dead or amount <= 0.0:
		return false
	_max_hp_val = maxf(1.0, _max_hp_val - amount)
	_hp_val = mini(_hp_val, max_hp())
	return true


func damage(amount: float, _source: String = "fake") -> bool:
	if dead or amount <= 0.0:
		return false
	damage_calls += 1
	_hp_val = maxf(_hp_val - amount, 0.0)
	if _hp_val <= 0.0:
		dead = true
	return true


func charm(duration: float, source: String = "boss") -> bool:
	if dead or duration <= 0.0:
		return false
	charm_left = maxf(charm_left, duration)
	charm_sources.append(source)
	return true


func is_charmed() -> bool:
	return charm_left > 0.0
