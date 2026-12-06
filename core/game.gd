extends Node
## 游戏主控（autoload 名：Game）
##
## 负责：装配模块、推进固定步长模拟、提供服务登记。
##
## 固定步长：逻辑每秒推进 10 次（见 project.godot 的 physics_ticks_per_second），
## 和渲染帧率解耦。渲染每帧只读世界状态，不写回游戏数据。
##
## 服务登记：模块在 setup 里 `game.register_service("fire", self)`，
## 其他模块用 `game.service("fire")` 取用。服务名登记在 `core/services.gd`。

## 时钟
var clock: Clock
## 随机数
var rng: Rng
## 已装配的模块
var modules: Array[Module] = []
## 服务表：名字 -> 对象
var services: Dictionary = {}
## 事件总线节点（setup 时注入，模块用 game.bus() 取，不依赖 autoload 全局名）
var _bus: Node = null
## 数据加载器节点
var _data: Node = null
## 是否正在运行
var running := false

const STEP := 0.1


func _ready() -> void:
	# 无头测试时（--script 模式）不会走 _ready，由测试自己构造 Game
	pass


## 绑定总线与数据节点。测试与正式运行都要先调这个。
func bind(bus_node: Node, data_node: Node) -> void:
	_bus = bus_node
	_data = data_node


## 事件总线。模块通过它收发事件。
func bus() -> Node:
	return _bus


## 数据加载器。模块通过它读数值。
func data() -> Node:
	return _data


## 用当前数据里的配置初始化时钟与随机数。
func init_runtime(seed_value: int = 20261206) -> void:
	clock = Clock.new(data().call("cfg", "daynight"))
	rng = Rng.new(seed_value)


## 装配模块并初始化。模块按数组顺序 setup。
func install(module_list: Array) -> void:
	modules.clear()
	services.clear()
	for m: Variant in module_list:
		var module: Module = m
		modules.append(module)
	for module: Module in modules:
		module.setup(self)
	running = true
	bus().call("emit", Events.GAME_STARTED)


## 推进一个逻辑步。
func step(dt: float = STEP) -> void:
	if not running:
		return
	for module: Module in modules:
		module.tick(dt)


## 当前昼夜阶段。
func phase() -> String:
	if clock == null:
		return Clock.PHASE_DAY
	return clock.phase()


## 登记服务。名字必须在 core/services.gd 里登记过。
func register_service(service_name: String, provider: Object) -> void:
	services[service_name] = provider


## 取服务。没有登记返回 null。
func service(service_name: String) -> Object:
	return services.get(service_name, null)


## 服务是否已登记。
func has_service(service_name: String) -> bool:
	return services.has(service_name)


## 停止模拟（测试用）。
func shutdown() -> void:
	running = false
	modules.clear()
	services.clear()


# ---------- 存档 ----------
## 收集全部可序列化状态：时钟 + 随机数 + 各模块快照。
func save_state() -> Dictionary:
	var out: Dictionary = {
		"clock": {
			"day": clock.day if clock != null else 1,
			"progress": clock.progress if clock != null else 0.0,
		},
		"rng": rng.save_state() if rng != null else {},
		"modules": {},
	}
	for module: Module in modules:
		(out["modules"] as Dictionary)[module.get_module_name()] = module.snapshot()
	return out


## 从快照恢复状态。只恢复存在的模块，不重建模块结构。
func load_state(data: Dictionary) -> void:
	if clock != null and data.has("clock"):
		var c: Dictionary = data["clock"]
		clock.day = int(c.get("day", clock.day))
		clock.progress = float(c.get("progress", clock.progress))
	if rng != null and data.has("rng"):
		rng.load_state(data["rng"])
	if not data.has("modules"):
		return
	var saved: Dictionary = data["modules"]
	for module: Module in modules:
		var name := module.get_module_name()
		if saved.has(name):
			module.restore(saved[name])


## 存档为 JSON 字符串。
func save_json() -> String:
	return SaveGame.to_json(save_state())


## 从 JSON 字符串读档；失败返回 false。
func load_json(text: String) -> bool:
	var data := SaveGame.from_json(text)
	if data.is_empty():
		return false
	load_state(data)
	return true
