class_name ModuleLoader
extends RefCounted
## 模块自动发现与实例化（冻结区）。
##
## 每个模块目录下必须有 `module.json`：
##
##     {
##       "id": "fire",                    # 必须等于目录名
##       "name": "诡火",
##       "entry": "fire.gd",              # 模块主脚本（相对本目录）
##       "order": 20,                     # 装配顺序，小的先装
##       "contract": "1.2",               # 依赖的契约版本
##       "provides": ["fire"],            # 注册的服务（core/services.gd 里的名字）
##       "requires": ["fire"],            # 取用的服务
##       "emits": ["fire.fuelChanged"],   # 发出的事件
##       "subscribes": ["building.placed"],
##       "data": ["data/buildings/fire.json"]
##     }
##
## 主场景用 `ModuleLoader.instantiate_all()` 装配，所以**新增模块不需要改
## `scenes/` 或 `tests/`**——这是模块 AI 能独立干完一件事的关键。
##
## `tools/check.gd` 会校验清单与源码是否一致：源码用到了但没声明的
## 事件/服务会报错（别人可能因此踩坑），声明了但源码没实现的只警告。

const ROOT := "res://modules"


## 所有模块清单，按 order 升序。每项是 module.json 的内容，外加 `_dir`（目录名）。
static func manifests() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var dir := DirAccess.open(ROOT)
	if dir == null:
		push_error("模块目录不存在：" + ROOT)
		return result
	for sub: String in dir.get_directories():
		var m := read_manifest(sub)
		if m.is_empty():
			continue
		result.append(m)
	result.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.get("order", 100)) < int(b.get("order", 100))
	)
	return result


## 读某个模块目录的清单。读不到或不是对象返回空字典。
static func read_manifest(dir_name: String) -> Dictionary:
	var path := "%s/%s/module.json" % [ROOT, dir_name]
	if not FileAccess.file_exists(path):
		return {}
	var raw := FileAccess.get_file_as_string(path)
	if raw.is_empty():
		return {}
	var parsed: Variant = JSON.parse_string(raw)
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	var d: Dictionary = parsed
	d["_dir"] = dir_name
	return d


## 实例化全部模块（按 order 升序）。清单或脚本有问题时跳过并 push_error。
static func instantiate_all() -> Array:
	var result: Array = []
	for m: Dictionary in manifests():
		var dir_name := str(m.get("_dir", ""))
		var entry := str(m.get("entry", ""))
		if dir_name.is_empty() or entry.is_empty():
			push_error("模块清单缺少 entry：%s" % dir_name)
			continue
		var path := "%s/%s/%s" % [ROOT, dir_name, entry]
		if not ResourceLoader.exists(path):
			push_error("模块 %s 的入口脚本不存在：%s" % [dir_name, path])
			continue
		var script: GDScript = load(path)
		if script == null:
			push_error("模块 %s 的入口脚本加载失败：%s" % [dir_name, path])
			continue
		var inst: Variant = script.new()
		if inst == null:
			push_error("模块 %s 实例化失败" % dir_name)
			continue
		result.append(inst)
	return result


## 某模块的清单。找不到返回空字典。
static func manifest_of(dir_name: String) -> Dictionary:
	return read_manifest(dir_name)
