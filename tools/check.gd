extends SceneTree
## 边界与契约校验。
## 运行：godot --headless --path . --script res://tools/check.gd
##
## 检查内容：
##   1. 数据校验（Data 加载时的字段与引用检查）
##   2. 资产校验（数据引用的资产 ID 是否都在清单里）
##   3. 事件校验（模块订阅/发布的事件是否都在契约层登记）
##   4. 服务校验（模块取用的服务是否都已登记）
##   5. 边界校验（模块不能引用别的模块的内部实现）
##
## 静态扫描 .gd 源码文本——不执行模块逻辑，所以不需要场景树。

var problems: Array[String] = []
var warnings: Array[String] = []
var scanned := 0


func _initialize() -> void:
	var data: Node = root.get_node("Data")
	data.call("load_all")

	print("=== 1. 数据校验 ===")
	var errors: Array = data.get("errors")
	if errors.is_empty():
		print("  OK 数据校验通过")
	else:
		for e: String in errors:
			problems.append("数据：" + e)

	print("=== 2. 资产校验 ===")
	_check_assets(data)

	print("=== 3. 事件校验 ===")
	_check_events()

	print("=== 4. 服务校验 ===")
	_check_services()

	print("=== 5. 边界校验 ===")
	_check_boundaries()

	print("")
	if warnings.size() > 0:
		print("警告 %d 条：" % warnings.size())
		for w: String in warnings:
			print("  ! " + w)
		print("")

	if problems.is_empty():
		print("校验通过（扫描 %d 个脚本）" % scanned)
		quit(0)
	else:
		print("校验失败，%d 个问题：" % problems.size())
		for p: String in problems:
			print("  x " + p)
		quit(1)


func _check_assets(data: Node) -> void:
	var manifest := ProxyFactory.manifest()
	if manifest.is_empty():
		problems.append("资产清单为空或读取失败")
		return

	var refs: Array[String] = []
	var buildings: Dictionary = data.get("buildings")
	for id: String in buildings.keys():
		var def: Dictionary = buildings[id]
		refs.append(str(def.get("assetId", "")))
	var monsters: Dictionary = data.get("monsters")
	for id: String in monsters.keys():
		var def: Dictionary = monsters[id]
		refs.append(str(def.get("assetId", "")))
	var maps: Dictionary = data.get("maps")
	for id: String in maps.keys():
		var map_def: Dictionary = maps[id]
		var legend: Dictionary = map_def.get("legend", {})
		for ch: String in legend.keys():
			var entry: Dictionary = legend[ch]
			refs.append(str(entry.get("assetId", "")))
	var player_cfg: Dictionary = data.call("cfg", "player")
	if not player_cfg.is_empty():
		refs.append(str(player_cfg.get("assetId", "")))

	var missing: Array[String] = []
	for asset_id: String in refs:
		if asset_id.is_empty():
			continue
		if not ProxyFactory.has_asset(asset_id) and not missing.has(asset_id):
			missing.append(asset_id)
	if missing.is_empty():
		print("  OK 数据引用的 %d 个资产 ID 都在清单里" % refs.size())
	else:
		for asset_id: String in missing:
			problems.append("资产：数据引用了清单里没有的 ID \"%s\"" % asset_id)

	# 规格字段
	for asset_id: String in manifest.keys():
		var spec := ProxyFactory.spec_of(asset_id)
		for field: String in ["size", "proxy", "color"]:
			if not spec.has(field):
				problems.append("资产：%s 的 spec 缺少 %s" % [asset_id, field])


func _check_events() -> void:
	var emitted: Dictionary = {}
	var subscribed: Dictionary = {}
	var sources: Array[String] = []
	for dir: String in ["res://modules", "res://scenes", "res://render"]:
		for path: String in _gd_files(dir):
			sources.append(path)
	for path: String in sources:
		var text := _read(path)
		for event: String in _find_events(text, "emit"):
			emitted[event] = path
		for event: String in _find_events(text, "on"):
			subscribed[event] = path

	var unknown := 0
	for event: String in emitted.keys():
		if not Events.is_known(event):
			problems.append("事件：%s 发布了未登记的事件 \"%s\"" % [emitted[event], event])
			unknown += 1
	for event: String in subscribed.keys():
		if not Events.is_known(event):
			problems.append("事件：%s 订阅了未登记的事件 \"%s\"" % [subscribed[event], event])
			unknown += 1
	if unknown == 0:
		print("  OK 发布 %d 个、订阅 %d 个事件，全部已登记" % [emitted.size(), subscribed.size()])

	# 发布了但没人订阅的事件：可能是遗漏，也可能是留给表现层的
	for event: String in emitted.keys():
		if not subscribed.has(event):
			warnings.append("事件 \"%s\" 有发布者但没有订阅者（表现层可能还没接）" % event)


func _check_services() -> void:
	var used: Dictionary = {}
	for path: String in _gd_files("res://modules"):
		var text := _read(path)
		for svc: String in _find_services(text):
			used[svc] = path

	var unknown := 0
	for svc: String in used.keys():
		if not Services.is_known(svc):
			problems.append("服务：%s 取用了未登记的服务 \"%s\"" % [used[svc], svc])
			unknown += 1
	if unknown == 0:
		print("  OK 模块取用的 %d 个服务全部已登记" % used.size())


func _check_boundaries() -> void:
	# 模块不能直接 preload/load 别的模块的脚本
	var module_dirs := _subdirs("res://modules")
	var violations := 0
	for dir: String in module_dirs:
		var self_name := dir.get_file()
		for path: String in _gd_files(dir):
			var text := _read(path)
			for other: String in module_dirs:
				var other_name := other.get_file()
				if other_name == self_name:
					continue
				# 禁止 preload("res://modules/别的模块/...")
				if text.contains("modules/" + other_name + "/"):
					problems.append("边界：%s 引用了别的模块 %s 的内部文件" % [path, other_name])
					violations += 1
			# 模块不能引用核心层的内部实现文件（只能通过 game / Bus / Data 接口）
			if text.contains("res://core/"):
				problems.append("边界：%s 直接引用了 core 的内部文件（应通过 game.bus() / game.data()）" % path)
				violations += 1
	if violations == 0:
		print("  OK %d 个模块无越界引用" % module_dirs.size())


# ---------- 工具 ----------

func _gd_files(dir_path: String) -> Array[String]:
	var result: Array[String] = []
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return result
	for f: String in dir.get_files():
		if f.ends_with(".gd"):
			result.append(dir_path + "/" + f)
	for sub: String in dir.get_directories():
		for p: String in _gd_files(dir_path + "/" + sub):
			result.append(p)
	return result


func _subdirs(dir_path: String) -> Array[String]:
	var result: Array[String] = []
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return result
	for sub: String in dir.get_directories():
		result.append(dir_path + "/" + sub)
	return result


func _read(path: String) -> String:
	scanned += 1
	return FileAccess.get_file_as_string(path)


## 找源码里的事件名。
## 模块里写的是 `call("emit", Events.DAY_STARTED, ...)`——扫到的是**常量名**，
## 所以要把常量名解析成契约层里登记的事件名字符串。
func _find_events(text: String, action: String) -> Array[String]:
	var result: Array[String] = []
	var pattern := "call(\"" + action + "\", Events."
	var idx := text.find(pattern)
	while idx != -1:
		var start := idx + pattern.length()
		var end := start
		while end < text.length() and _is_ident(text[end]):
			end += 1
		var const_name := text.substr(start, end - start)
		if not const_name.is_empty():
			var event := _event_name_of(const_name)
			if not event.is_empty() and not result.has(event):
				result.append(event)
		idx = text.find(pattern, end)
	return result


## 常量名 -> 事件名字符串。查 Events 类的常量表。
func _event_name_of(const_name: String) -> String:
	var script: GDScript = load("res://core/events.gd")
	var value: Variant = script.get(const_name)
	if typeof(value) == TYPE_STRING or typeof(value) == TYPE_STRING_NAME:
		return str(value)
	return ""


## 找源码里取用的服务名。
## 模块里写 `game.call("service", Services.FIRE)` 与 `register_service(Services.FIRE)`，
## 扫到的是常量名，要解析成服务名字符串。
func _find_services(text: String) -> Array[String]:
	var result: Array[String] = []
	for pattern: String in ["call(\"service\", Services.", "register_service(Services.", ".service(Services."]:
		var idx := text.find(pattern)
		while idx != -1:
			var start := idx + pattern.length()
			var end := start
			while end < text.length() and _is_ident(text[end]):
				end += 1
			var const_name := text.substr(start, end - start)
			if not const_name.is_empty():
				var svc := _service_name_of(const_name)
				if not svc.is_empty() and not result.has(svc):
					result.append(svc)
			idx = text.find(pattern, end)
	return result


## 常量名 -> 服务名字符串。
func _service_name_of(const_name: String) -> String:
	var script: GDScript = load("res://core/services.gd")
	var value: Variant = script.get(const_name)
	if typeof(value) == TYPE_STRING or typeof(value) == TYPE_STRING_NAME:
		return str(value)
	return ""


func _is_ident(ch: String) -> bool:
	if ch.is_empty():
		return false
	var code := ch.unicode_at(0)
	return (code >= 65 and code <= 90) or (code >= 97 and code <= 122) or (code >= 48 and code <= 57) or ch == "_"
