class_name SceneBuilder
extends RefCounted
## 场景构建：地形、相机、光照。
##
## 渲染层只读世界状态、不写回任何游戏数据。所以换渲染实现不影响玩法，
## 逻辑测试也不需要浏览器/窗口。


## 按地图数据生成地形节点。返回地形根节点。
static func build_terrain(map_def: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "Terrain"

	var rows: Array = map_def.get("rows", [])
	var legend: Dictionary = map_def.get("legend", {})
	var cell := float(map_def.get("cellSize", 2.0))
	if rows.is_empty():
		return root

	var row_count := rows.size()
	var col_count := str(rows[0]).length()
	var origin_x := -(col_count - 1) * cell * 0.5
	var origin_z := -(row_count - 1) * cell * 0.5

	for r: int in row_count:
		var row := str(rows[r])
		for c: int in row.length():
			var ch := row[c]
			if not legend.has(ch):
				continue
			var entry: Dictionary = legend[ch]
			var asset_id := str(entry.get("assetId", "tile_wasteland"))
			var node := ProxyFactory.create(asset_id)
			var base_y := _tile_base_y(entry, asset_id)
			node.position = Vector3(origin_x + c * cell, base_y, origin_z + r * cell)
			root.add_child(node)
	return root


## 模型都以脚底为原点，地图里的 height 只是"想要的地表高度"。
## 直接拿它当底面 Y 会让岩石整块抬到空中、裂缝沉到地面下一米变成空洞。
## 这里把底面夹在 [-模型厚度, 0]：岩石贴地，裂缝只浅浅凹下去，视觉上连续。
static func _tile_base_y(entry: Dictionary, asset_id: String) -> float:
	var spec := ProxyFactory.spec_of(asset_id)
	var size_arr: Array = spec.get("size", [1.0, 1.0, 1.0])
	var model_h := maxf(float(size_arr[1]) if size_arr.size() > 1 else 1.0, 0.01)
	return clampf(float(entry.get("height", 0.0)), -model_h, 0.0)


## 地图中心点（世界坐标）。
static func map_center(map_def: Dictionary) -> Vector3:
	var rows: Array = map_def.get("rows", [])
	if rows.is_empty():
		return Vector3.ZERO
	var cell := float(map_def.get("cellSize", 2.0))
	var row_count := rows.size()
	var col_count := str(rows[0]).length()
	return Vector3(0, 0, 0) if col_count == 0 else Vector3(0, 0, 0)


## 地图里某个字符的位置（世界坐标）。找不到返回 null。
static func find_cell(map_def: Dictionary, ch: String) -> Variant:
	var rows: Array = map_def.get("rows", [])
	var legend: Dictionary = map_def.get("legend", {})
	var cell := float(map_def.get("cellSize", 2.0))
	if rows.is_empty():
		return null
	var row_count := rows.size()
	var col_count := str(rows[0]).length()
	var origin_x := -(col_count - 1) * cell * 0.5
	var origin_z := -(row_count - 1) * cell * 0.5
	for r: int in row_count:
		var row := str(rows[r])
		for c: int in row.length():
			if row[c] == ch:
				var base_y := 0.0
				if legend.has(ch):
					var entry: Dictionary = legend[ch]
					base_y = _tile_base_y(entry, str(entry.get("assetId", "tile_wasteland")))
				return Vector3(origin_x + c * cell, base_y, origin_z + r * cell)
	return null


## 固定相机：俯视斜角，这就是 2.5D 观感。
## 相机很少动，所以玩法逻辑可以假设一个固定视角。
static func create_camera(style: Dictionary) -> Camera3D:
	var cam := Camera3D.new()
	cam.name = "Camera"
	var cam_cfg: Dictionary = style.get("camera", {})
	var pitch := deg_to_rad(float(cam_cfg.get("pitchDeg", 50.0)))
	var yaw := deg_to_rad(float(cam_cfg.get("yawDeg", 0.0)))
	var dist := float(cam_cfg.get("distance", 40.0))
	var target: Array = cam_cfg.get("target", [0, 0, 0])
	var look_at := Vector3(float(target[0]), float(target[1]), float(target[2]))

	# 相机在目标点的后上方
	var offset := Vector3(
		sin(yaw) * cos(pitch) * dist,
		sin(pitch) * dist,
		cos(yaw) * cos(pitch) * dist
	)
	# 注意：节点还没进场景树时不能调 look_at()，要用 look_at_from_position()
	cam.look_at_from_position(look_at + offset, look_at, Vector3.UP)

	var fov := float(cam_cfg.get("fov", 45.0))
	cam.fov = fov
	cam.near = 0.5
	cam.far = 500.0
	return cam


## 光照：方向光（日月）+ 环境光。返回 { "sun": DirectionalLight3D, "env": WorldEnvironment }
static func create_lighting(style: Dictionary) -> Dictionary:
	var light_cfg: Dictionary = style.get("lighting", {})

	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.shadow_enabled = true
	sun.rotation_degrees = Vector3(
		float(light_cfg.get("sunPitchDeg", -50.0)),
		float(light_cfg.get("sunYawDeg", 30.0)),
		0
	)

	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color.from_string(
		str(light_cfg.get("skyColor", "#05060a")), Color(0.02, 0.02, 0.03)
	)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color.from_string(
		str(light_cfg.get("ambientColor", "#1a1c24")), Color(0.1, 0.1, 0.14)
	)
	env.ambient_light_energy = float(light_cfg.get("ambientEnergy", 0.6))
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	# 雾：让远处的黑暗有层次
	env.fog_enabled = true
	env.fog_light_color = env.background_color
	env.fog_density = float(light_cfg.get("fogDensity", 0.01))

	var world_env := WorldEnvironment.new()
	world_env.name = "Environment"
	world_env.environment = env

	return {"sun": sun, "env": world_env}


## 诡火光源：点光源 + 地面光环。半径由逻辑层给，所以"燃料不足光圈收缩"在画面上自动成立。
static func create_fire_light(color: Color) -> OmniLight3D:
	var light := OmniLight3D.new()
	light.name = "FireLight"
	light.light_color = color
	light.light_energy = 3.0
	light.omni_range = 5.0
	light.omni_attenuation = 1.2
	light.shadow_enabled = true
	light.position = Vector3(0, 1.5, 0)
	return light


## 地面光环：一个扁平圆环，标出安全圈边界。
static func create_fire_ring(color: Color) -> MeshInstance3D:
	var mesh := TorusMesh.new()
	mesh.inner_radius = 0.96
	mesh.outer_radius = 1.0
	mesh.rings = 64
	mesh.ring_segments = 8
	var inst := MeshInstance3D.new()
	inst.name = "FireRing"
	inst.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = 1.5
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	inst.material_override = mat
	inst.scale = Vector3(5, 0.05, 5)
	inst.position = Vector3(0, 0.15, 0)
	return inst
