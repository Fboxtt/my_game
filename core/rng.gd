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
