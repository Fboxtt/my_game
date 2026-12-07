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


# ---------- 存档 ----------
## 这些前缀是配置缓存或派生数据，读档时由 setup() 重建，不进存档。
const SAVE_SKIP_PREFIXES: Array[String] = [
	"_cfg", "_map", "_rows", "_legend", "_defs", "_perk",
	"_grades", "_items_by_id", "_grade_index", "_crops",
]


func _is_save_field(name: String) -> bool:
	if name == "game" or name == "module_name" or name == "script":
		return false
	for prefix: String in SAVE_SKIP_PREFIXES:
		if name.begins_with(prefix):
			return false
	return true


## 反射式状态快照：收集本模块除配置缓存外的所有字段。
## 子类可覆盖做定制；默认实现覆盖绝大多数模块。
func snapshot() -> Dictionary:
	var out: Dictionary = {}
	for prop: Dictionary in get_property_list():
		var name := str(prop.get("name", ""))
		if not _is_save_field(name):
			continue
		var value: Variant = get(name)
		# 跳过对象引用（服务/节点等不可序列化）
		if value is Object:
			continue
		out[name] = SaveGame.encode(value)
	return out


## 从快照恢复状态。只写回快照里存在的字段，避免误清未存档字段。
func restore(data: Dictionary) -> void:
	for key: Variant in data.keys():
		var name := str(key)
		if not _is_save_field(name):
			continue
		# 只恢复确实存在的属性，防止脏档注入
		var valid := false
		for prop: Dictionary in get_property_list():
			if str(prop.get("name", "")) == name:
				valid = true
				break
		if valid:
			set(name, SaveGame.decode(data[key]))
