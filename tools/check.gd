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

	print("=== 6. 模块清单校验 ===")
	_check_manifests()

	print("=== 7. 契约版本校验 ===")
	_check_contract()

	print("=== 8. 所有权登记校验 ===")
	_check_ownership()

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
			# 模块的测试只能用 tests/testkit.gd 与 tests/fakes/，不能引 tests/ 下别的文件
			if path.get_file() == "test.gd" and text.contains("res://tests/"):
				for allowed: String in ["res://tests/testkit.gd", "res://tests/fakes/"]:
					text = text.replace(allowed, "")
				if text.contains("res://tests/"):
					problems.append("边界：%s 引用了 tests/ 下 testkit 与 fakes 之外的文件" % path)
					violations += 1
	if violations == 0:
		print("  OK %d 个模块无越界引用" % module_dirs.size())


## 校验每个模块的 module.json：
##   - 必填字段齐全、id 与目录名一致、entry 脚本存在
##   - provides / requires 都在契约层登记过
##   - emits / subscribes 都在契约层登记过
##   - 源码里实际用到的服务/事件必须在清单里声明（漏声明会让别人踩坑，报错）
##   - 清单里声明了但源码没用到的（还没实现完），只警告
##   - requires 的服务必须真的有模块提供
func _check_manifests() -> void:
	var manifests := ModuleLoader.manifests()
	if manifests.is_empty():
		problems.append("清单：没有找到任何 module.json")
		return

	var provided: Dictionary = {}
	for m: Dictionary in manifests:
		for svc: Variant in m.get("provides", []):
			provided[str(svc)] = str(m.get("id", ""))

	var ok_count := 0
	for m: Dictionary in manifests:
		var id := str(m.get("id", ""))
		var dir_name := str(m.get("_dir", ""))
		var label := "%s（%s）" % [id, dir_name]
		var before := problems.size()

		for field: String in ["id", "name", "entry", "order", "contract"]:
			if not m.has(field):
				problems.append("清单：%s 缺少字段 %s" % [label, field])
		if id != dir_name:
			problems.append("清单：%s 的 id 与目录名不一致" % label)

		var entry := str(m.get("entry", ""))
		if not entry.is_empty():
			var entry_path := "res://modules/%s/%s" % [dir_name, entry]
			if not ResourceLoader.exists(entry_path):
				problems.append("清单：%s 的 entry 脚本不存在：%s" % [label, entry_path])

		# 契约层登记检查
		for svc: Variant in m.get("provides", []):
			if not Services.is_known(str(svc)):
				problems.append("清单：%s 的 provides 含未登记的服务 \"%s\"" % [label, str(svc)])
		for svc: Variant in m.get("requires", []):
			if not Services.is_known(str(svc)):
				problems.append("清单：%s 的 requires 含未登记的服务 \"%s\"" % [label, str(svc)])
			elif not provided.has(str(svc)):
				problems.append("清单：%s 需要服务 \"%s\"，但没有任何模块提供它" % [label, str(svc)])
		for ev: Variant in m.get("emits", []):
			if not Events.is_known(str(ev)):
				problems.append("清单：%s 的 emits 含未登记的事件 \"%s\"" % [label, str(ev)])
		for ev: Variant in m.get("subscribes", []):
			if not Events.is_known(str(ev)):
				problems.append("清单：%s 的 subscribes 含未登记的事件 \"%s\"" % [label, str(ev)])

		# 源码与清单对照（只看模块自己的实现文件，不看 test.gd）
		var dir_path := "res://modules/" + dir_name
		var src_emits: Array[String] = []
		var src_subs: Array[String] = []
		var src_provides: Array[String] = []
		var src_requires: Array[String] = []
		for path: String in _gd_files(dir_path):
			if path.get_file() == "test.gd":
				continue
			var text := _read(path)
			for ev: String in _find_events(text, "emit"):
				if not src_emits.has(ev):
					src_emits.append(ev)
			for ev: String in _find_events(text, "on"):
				if not src_subs.has(ev):
					src_subs.append(ev)
			for svc: String in _find_services(text, "register"):
				if not src_provides.has(svc):
					src_provides.append(svc)
			for svc: String in _find_services(text, "use"):
				if not src_requires.has(svc):
					src_requires.append(svc)

		_compare_manifest(label, "emits", m.get("emits", []), src_emits, true)
		_compare_manifest(label, "subscribes", m.get("subscribes", []), src_subs, true)
		_compare_manifest(label, "provides", m.get("provides", []), src_provides, true)
		_compare_manifest(label, "requires", m.get("requires", []), src_requires, true)

		# 数据文件必须存在
		for data_path: Variant in m.get("data", []):
			var p := "res://" + str(data_path)
			if not FileAccess.file_exists(p):
				problems.append("清单：%s 的 data 引用了不存在的文件 %s" % [label, str(data_path)])

		if problems.size() == before:
			ok_count += 1

	if ok_count == manifests.size():
		print("  OK %d 个模块清单与源码一致" % manifests.size())
	else:
		print("  %d/%d 个模块清单有问题" % [manifests.size() - ok_count, manifests.size()])


## 清单字段与源码实际用法对照。
## 源码有、清单没有 → 报错（别人可能因此踩坑）；
## 清单有、源码没有 → 警告（可能还没实现完）。
func _compare_manifest(label: String, field: String, declared: Array, actual: Array[String], strict: bool) -> void:
	var declared_names: Array[String] = []
	for v: Variant in declared:
		declared_names.append(str(v))
	for name: String in actual:
		if not declared_names.has(name):
			problems.append("清单：%s 的源码用到了 %s \"%s\"，但 module.json 没声明" % [label, field, name])
	for name: String in declared_names:
		if not actual.has(name):
			warnings.append("清单：%s 声明了 %s \"%s\"，但源码里没用到（可能还没实现）" % [label, field, name])


## 契约版本：每个模块声明的版本必须与当前契约兼容。
func _check_contract() -> void:
	var manifests := ModuleLoader.manifests()
	var bad := 0
	for m: Dictionary in manifests:
		var id := str(m.get("id", ""))
		var required := str(m.get("contract", ""))
		if required.is_empty():
			problems.append("契约：模块 %s 没有声明 contract 版本" % id)
			bad += 1
			continue
		if not Contract.is_compatible(required):
			problems.append("契约：模块 %s 需要契约 %s，当前 %s 不兼容（请同步模块或升契约版本）" % [
				id, required, Contract.VERSION,
			])
			bad += 1
	if bad == 0:
		print("  OK %d 个模块的契约版本要求都被满足（当前 %s）" % [manifests.size(), Contract.VERSION])


## ownership.json 与契约层、模块清单必须对得上：
##   - 契约层登记的每个事件都要有归属人
##   - 契约层登记的每个服务都要有归属人
##   - 归属人必须是已登记的负责人
##   - 模块清单里 provides 的服务，归属人必须是该模块自己
func _check_ownership() -> void:
	var raw := FileAccess.get_file_as_string("res://ownership.json")
	if raw.is_empty():
		problems.append("所有权：ownership.json 读取失败")
		return
	var parsed: Variant = JSON.parse_string(raw)
	if typeof(parsed) != TYPE_DICTIONARY:
		problems.append("所有权：ownership.json 不是 JSON 对象")
		return
	var own: Dictionary = parsed
	var owners: Dictionary = own.get("owners", {})
	var event_owners: Dictionary = own.get("eventOwners", {})
	var service_owners: Dictionary = own.get("serviceOwners", {})

	var bad := 0
	for ev: String in Events.DEFS.keys():
		if not event_owners.has(ev):
			problems.append("所有权：事件 \"%s\" 在契约层登记了，但 ownership.json 没有归属人" % ev)
			bad += 1
	for ev: String in event_owners.keys():
		if not Events.is_known(ev):
			problems.append("所有权：ownership.json 登记了不存在的事件 \"%s\"" % ev)
			bad += 1
	for svc: String in Services.ALL:
		if not service_owners.has(svc):
			problems.append("所有权：服务 \"%s\" 在契约层登记了，但 ownership.json 没有归属人" % svc)
			bad += 1
	for svc: String in service_owners.keys():
		if not Services.is_known(svc):
			problems.append("所有权：ownership.json 登记了不存在的服务 \"%s\"" % svc)
			bad += 1

	# 归属人必须是已登记的负责人（"core" 是契约层自己的保留名）
	for key: String in event_owners.keys():
		var who := str(event_owners[key])
		if who != "core" and not owners.has(who):
			problems.append("所有权：事件 \"%s\" 的归属人 \"%s\" 不在 owners 里" % [key, who])
			bad += 1
	for key: String in service_owners.keys():
		var who := str(service_owners[key])
		if who != "core" and not owners.has(who):
			problems.append("所有权：服务 \"%s\" 的归属人 \"%s\" 不在 owners 里" % [key, who])
			bad += 1

	# 模块提供的服务，归属人得是它自己
	for m: Dictionary in ModuleLoader.manifests():
		var id := str(m.get("id", ""))
		for svc: Variant in m.get("provides", []):
			var who := str(service_owners.get(str(svc), ""))
			if not who.is_empty() and who != id:
				problems.append("所有权：模块 %s 声明提供 \"%s\"，但 ownership.json 把该服务归给了 %s" % [
					id, str(svc), who,
				])
				bad += 1

	if bad == 0:
		print("  OK 事件 %d 个、服务 %d 个的归属与契约层一致" % [Events.DEFS.size(), Services.ALL.size()])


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


## 找源码里取用或注册的服务名。
## 模块里写 `game.call("service", Services.FIRE)` 与 `register_service(Services.FIRE)`，
## 扫到的是常量名，要解析成服务名字符串。
## action = "register" 只找注册，"use" 只找取用，"all" 两者都找。
func _find_services(text: String, action: String = "all") -> Array[String]:
	var patterns: Array[String] = []
	if action == "register" or action == "all":
		patterns.append("register_service(Services.")
	if action == "use" or action == "all":
		patterns.append("call(\"service\", Services.")
		patterns.append(".service(Services.")
	var result: Array[String] = []
	for pattern: String in patterns:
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
