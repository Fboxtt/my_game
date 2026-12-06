extends SceneTree
## 测试基类：模块自测与集成测试共用（冻结区）。
##
## 用法：新建测试脚本，第一行写
##
##     extends "res://tests/testkit.gd"
##
## 然后实现 `func _run() -> void:`，在里面用 `check()` 断言。
## 基类负责：取 Bus / Data、构造干净的 Game、统计通过与失败、设置退出码。
##
## 运行：
##     godot --headless --path . --script res://<你的测试>.gd
##
## `tools/check.sh` 会自动发现 `modules/*/test.gd` 并逐个运行，
## 所以模块负责人只要在自己目录里放 `test.gd` 就够了。
##
## 规则：**测试不 import 别的模块**。需要别的模块的能力时，
## 用 `tests/fakes/` 里的假实现（FakeFire / FakeMonsters / FakeEconomy）
## 通过 `make_game` 的 `fakes` 参数注册成同名服务。

var passes := 0
var fails := 0

var _bus: Node
var _data: Node


func bus() -> Node:
	if _bus == null:
		_bus = root.get_node("Bus")
	return _bus


func data() -> Node:
	if _data == null:
		_data = root.get_node("Data")
	return _data


## 断言。失败只记录不中断，方便一次看全所有问题。
func check(cond: bool, label: String) -> void:
	if cond:
		passes += 1
		print("  PASS ", label)
	else:
		fails += 1
		print("  FAIL ", label)


## 构造一个装好模块的 Game。
##   mods          要装的模块实例数组（被依赖的先装）
##   fakes         假服务：{ 服务名: 对象 }。装完模块后注册；
##                 假对象如果有 `setup(bus)` 方法会被调用（用来订阅事件）
##   seed_value    随机种子。固定它保证可复现
##   cfg_overrides 要覆盖的全局配置：{ 配置名: Dictionary }
func make_game(
	mods: Array,
	fakes: Dictionary = {},
	seed_value: int = 1,
	cfg_overrides: Dictionary = {}
) -> Object:
	bus().call("reset")
	data().call("load_all")
	if not cfg_overrides.is_empty():
		var cfg: Dictionary = data().get("config")
		for key: String in cfg_overrides.keys():
			cfg[key] = cfg_overrides[key]
	var game: Node = root.get_node("Game")
	game.call("shutdown")
	game.call("bind", bus(), data())
	game.call("init_runtime", seed_value)
	game.call("install", mods)
	for service_name: String in fakes.keys():
		var fake: Object = fakes[service_name]
		game.call("register_service", service_name, fake)
		if fake.has_method("setup"):
			fake.call("setup", bus())
	return game


func _initialize() -> void:
	_run()
	print("")
	print("通过 %d 项，失败 %d 项" % [passes, fails])
	quit(1 if fails > 0 else 0)


## 子类实现：在这里写测试用例。
func _run() -> void:
	pass
