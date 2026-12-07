class_name FakeWaves
extends RefCounted
## 假的诡潮服务：给守夜人预告 / 商会情报测试用。

var previews: Array = []
var current: int = 0


func preview_next(n: int = 1) -> Array:
	var out: Array = []
	for i: int in range(mini(n, previews.size())):
		out.append(previews[i])
	return out


func current_wave() -> int:
	return current
