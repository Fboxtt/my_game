class_name ProxyFactory
extends RefCounted
## 资产工厂：优先加载真模型，缺模型时回退占位体。
##
## `assets/manifest.json` 里登记了 `file` 的条目会走 GLTFDocument 加载 GLB，
## 并按 `spec.scale` 统一缩放；文件缺失或加载失败会自动回退。
## 其余条目仍用方块/胶囊/球/圆柱顶替，尺寸与颜色取自 spec，
## 这样逻辑层照样能跑能测，AI 也不会因为"模型不存在"卡住。

const MANIFEST_PATH := "res://assets/manifest.json"

static var _manifest: Dictionary = {}
static var _loaded := false
## GLB 解析结果模板缓存：怪物/建筑反复生成时不再每次重解析同一文件。
## 缓存的模板绝不直接交出，调用方拿到的始终是 duplicate()。
static var _templates: Dictionary = {}


## 读清单（只读一次）。
static func manifest() -> Dictionary:
	if not _loaded:
		_loaded = true
		var raw := FileAccess.get_file_as_string(MANIFEST_PATH)
		if raw.is_empty():
			push_error("资产清单读取失败：" + MANIFEST_PATH)
			_manifest = {}
		else:
			var parsed: Variant = JSON.parse_string(raw)
			if typeof(parsed) == TYPE_DICTIONARY:
				var d: Dictionary = parsed
				_manifest = d.get("assets", {})
	return _manifest


## 某资产 ID 的完整清单条目。找不到返回空字典。
static func entry_of(asset_id: String) -> Dictionary:
	var m := manifest()
	if not m.has(asset_id):
		return {}
	var entry: Dictionary = m[asset_id]
	return entry


## 某资产 ID 的 spec。找不到返回空字典。
static func spec_of(asset_id: String) -> Dictionary:
	var entry := entry_of(asset_id)
	if entry.is_empty():
		return {}
	var spec: Dictionary = entry.get("spec", {})
	return spec


## 清单里是否有这个资产 ID。
static func has_asset(asset_id: String) -> bool:
	return manifest().has(asset_id)


## 真模型已登记时优先加载 GLB；任何失败都返回 null 让调用方回退占位体。
##
## 模型文件由 assets/manifest.json 的 `file` 字段指定。生成器交付的 GLB 已经是
## Y 轴向上、脚底中心为原点，所以这里只按 spec.scale 做统一缩放，不再重定轴心。
static func _load_model(asset_id: String) -> Node3D:
	var entry := entry_of(asset_id)
	var path := str(entry.get("file", ""))
	if path.is_empty():
		return null
	if _templates.has(asset_id):
		return (_templates[asset_id] as Node3D).duplicate()
	if not FileAccess.file_exists(path):
		push_warning("模型文件不存在，回退占位体：%s" % path)
		return null

	var gltf := GLTFDocument.new()
	var state := GLTFState.new()
	var err: int = gltf.append_from_file(path, state)
	if err != OK:
		push_warning("模型加载失败，回退占位体：%s（错误 %d）" % [path, err])
		return null
	var scene: Node3D = gltf.generate_scene(state) as Node3D
	if scene == null:
		push_warning("模型场景生成失败，回退占位体：%s" % path)
		return null

	var spec := spec_of(asset_id)
	var s := float(spec.get("scale", 1.0))
	scene.scale = Vector3(s, s, s)
	_templates[asset_id] = scene
	return scene.duplicate()


## 生成节点：清单登记了模型就加载真 GLB，否则生成占位体。
## asset_id 不存在时返回一个 1 米见方的灰色方块。
static func create(asset_id: String) -> Node3D:
	var model := _load_model(asset_id)
	if model != null:
		return model

	var spec := spec_of(asset_id)
	if spec.is_empty():
		return _make_box(Vector3.ONE, Color(0.5, 0.5, 0.5))

	var size_arr: Array = spec.get("size", [1, 1, 1])
	var size := Vector3(
		float(size_arr[0]) if size_arr.size() > 0 else 1.0,
		float(size_arr[1]) if size_arr.size() > 1 else 1.0,
		float(size_arr[2]) if size_arr.size() > 2 else 1.0
	)
	var color := Color.from_string(str(spec.get("color", "#808080")), Color(0.5, 0.5, 0.5))
	var proxy := str(spec.get("proxy", "box"))

	match proxy:
		"capsule":
			return _make_capsule(size, color)
		"sphere":
			return _make_sphere(size, color)
		"cylinder":
			return _make_cylinder(size, color)
		"cone":
			return _make_cone(size, color)
		_:
			return _make_box(size, color)


static func _material(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.9
	return mat


## 方块：锚点在脚底中心（底面贴地）。
static func _make_box(size: Vector3, color: Color) -> Node3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var inst := MeshInstance3D.new()
	inst.mesh = mesh
	inst.material_override = _material(color)
	inst.position = Vector3(0, size.y * 0.5, 0)
	var root := Node3D.new()
	root.add_child(inst)
	return root


## 胶囊：按高度拉伸。
static func _make_capsule(size: Vector3, color: Color) -> Node3D:
	var mesh := CapsuleMesh.new()
	mesh.radius = maxf(size.x, size.z) * 0.5
	mesh.height = maxf(size.y, mesh.radius * 2.0)
	var inst := MeshInstance3D.new()
	inst.mesh = mesh
	inst.material_override = _material(color)
	inst.position = Vector3(0, size.y * 0.5, 0)
	var root := Node3D.new()
	root.add_child(inst)
	return root


static func _make_sphere(size: Vector3, color: Color) -> Node3D:
	var mesh := SphereMesh.new()
	mesh.radius = maxf(size.x, maxf(size.y, size.z)) * 0.5
	mesh.height = mesh.radius * 2.0
	var inst := MeshInstance3D.new()
	inst.mesh = mesh
	inst.material_override = _material(color)
	inst.position = Vector3(0, size.y * 0.5, 0)
	var root := Node3D.new()
	root.add_child(inst)
	return root


static func _make_cylinder(size: Vector3, color: Color) -> Node3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = maxf(size.x, size.z) * 0.5
	mesh.bottom_radius = mesh.top_radius
	mesh.height = size.y
	var inst := MeshInstance3D.new()
	inst.mesh = mesh
	inst.material_override = _material(color)
	inst.position = Vector3(0, size.y * 0.5, 0)
	var root := Node3D.new()
	root.add_child(inst)
	return root


static func _make_cone(size: Vector3, color: Color) -> Node3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.0
	mesh.bottom_radius = maxf(size.x, size.z) * 0.5
	mesh.height = size.y
	var inst := MeshInstance3D.new()
	inst.mesh = mesh
	var mat := _material(color)
	# 诡火自发光，黑暗里要亮起来
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = 2.0
	inst.material_override = mat
	inst.position = Vector3(0, size.y * 0.5, 0)
	var root := Node3D.new()
	root.add_child(inst)
	return root
