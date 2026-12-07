class_name Rng
extends RefCounted
## 确定性随机数。
##
## 用固定种子的随机数发生器，保证同一个种子得到同一串结果。
## 这样无头测试可复现，AI 改完逻辑能验证"模拟 30 个夜晚"的数值是否崩。

var _rng: RandomNumberGenerator
var seed_value: int


func _init(seed_value: int = 20261206) -> void:
	_rng = RandomNumberGenerator.new()
	_rng.seed = seed_value
	self.seed_value = seed_value


## [0, 1) 的浮点数。
func next() -> float:
	return _rng.randf()


## [min, max] 的浮点数。
func range_f(min_v: float, max_v: float) -> float:
	return _rng.randf_range(min_v, max_v)


## [min, max] 的整数（闭区间）。
func range_i(min_v: int, max_v: int) -> int:
	return _rng.randi_range(min_v, max_v)


## 数组里随机挑一个。空数组返回 null。
func pick(items: Array) -> Variant:
	if items.is_empty():
		return null
	return items[_rng.randi_range(0, items.size() - 1)]


## 按概率返回 true。p 取 0~1。
func chance(p: float) -> bool:
	return _rng.randf() < p


## 重新播种（测试用）。
func reseed(new_seed: int) -> void:
	_rng.seed = new_seed
	seed_value = new_seed


## 存档：种子 + 发生器内部状态，读档后能继续同一串随机数。
## state 用字符串存，避免 JSON 对 64 位整数的精度丢失。
func save_state() -> Dictionary:
	return {"seed": seed_value, "state": str(_rng.state)}


## 读档：先播种再恢复内部状态。
func load_state(data: Dictionary) -> void:
	var s := int(data.get("seed", seed_value))
	reseed(s)
	_rng.state = int(str(data.get("state", str(s))))
