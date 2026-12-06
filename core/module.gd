class_name Module
extends RefCounted
## 模块基类。
##
## 每个玩法模块继承它，实现 `setup()` 和 `tick()`。模块之间**不直接引用**，
## 只通过 Bus 发事件、订阅事件，或通过 Game 取用登记过的服务。
##
## 生命周期：
##   1. Game 创建模块实例
##   2. 调 `setup(game)` —— 在这里订阅事件、注册服务
##   3. 每个逻辑步调 `tick(dt)` —— 在这里推进状态
##
## 约定：模块不持有节点（Node），纯逻辑；表现由 render/ 订阅事件去做。
## 这样模块能在无头测试里跑，不依赖场景树。

## 模块名（用于服务登记与日志）。子类覆盖。
var module_name: String = "unnamed"

## 指向 Game（setup 时注入）。子类通过它取服务、读时钟。
var game: Object = null


## 初始化。子类覆盖。game 是 Game 实例。
func setup(game: Object) -> void:
	self.game = game


## 每个逻辑步推进。子类覆盖。
func tick(_dt: float) -> void:
	pass


## 模块名（子类覆盖）。
func get_module_name() -> String:
	return module_name
