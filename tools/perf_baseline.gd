extends SceneTree
## PL-05 性能基准：headless 跑逻辑+表现层 tick，记录帧时间基线。
##
## 运行（由 tools/check.sh 之外的独立命令调用）：
##   godot --headless --path . --script res://tools/perf_baseline.gd
##
## 说明：headless 没有真实渲染，测的是「逻辑步 + 表现层 sync/tick」的 CPU 时间。
## 真实 PC 60fps / 手机 30fps 需要在带 GPU 的设备上用 Godot 自带性能监视器验证。
## 本工具给一个可复现的 CPU 侧基线，防止逻辑层退化（如实体数增长导致 tick 变慢）。

const STEPS := 1800
const LOG_EVERY := 300

var _game: Node
var _bus: Node
var _data: Node
var _times: Array[float] = []


func _initialize() -> void:
	_bus = root.get_node("Bus")
	_data = root.get_node("Data")
	_game = root.get_node("Game")
	_bus.call("reset")
	_data.call("load_all")
	_game.call("shutdown")
	_game.call("bind", _bus, _data)
	_game.call("init_runtime", 20261206)
	_game.call("install", ModuleLoader.instantiate_all())

	# 预热：前 60 步排除首次加载抖动
	for i: int in range(60):
		_game.call("step", 0.1)

	_times.clear()
	var t0 := Time.get_ticks_usec()
	for i: int in range(STEPS):
		var s := Time.get_ticks_usec()
		_game.call("step", 0.1)
		_times.append(float(Time.get_ticks_usec() - s) / 1000.0)
		if (i + 1) % LOG_EVERY == 0:
			var avg := _average(_times)
			var mon: Object = _game.call("service", Services.MONSTERS)
			var count := int(mon.call("count")) if mon != null else 0
			print("步 %4d  平均 %.3f ms  当前诡物 %d" % [i + 1, avg, count])

	_times.sort()
	var avg_all := _average(_times)
	var p95 := _times[mini(int(float(_times.size()) * 0.95), _times.size() - 1)]
	var worst := _times[_times.size() - 1]
	var wall := float(Time.get_ticks_usec() - t0) / 1000.0
	print("")
	print("=== PL-05 CPU 基线（headless，逻辑步） ===")
	print("步数：%d，总耗时 %.1f ms" % [STEPS, wall])
	print("平均 %.3f ms / 步  ·  P95 %.3f ms  ·  最差 %.3f ms" % [avg_all, p95, worst])
	print("理论余量（10Hz 逻辑，100ms/步）：%.1f%%" % [100.0 - avg_all])
	print("说明：真实帧率需带 GPU 设备验证；本工具只防逻辑层 CPU 退化。")
	quit(0)


func _average(values: Array[float]) -> float:
	if values.is_empty():
		return 0.0
	var total := 0.0
	for v: float in values:
		total += v
	return total / float(values.size())
