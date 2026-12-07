extends SceneTree
## WP-04 生成资产校验：确认程序化 GLB 能被 Godot GLTFDocument 正确加载。
## 运行：godot --headless --path . --script res://tools/check_gen_models.gd

var problems: Array[String] = []
var checked := 0
var total_tris := 0


func _initialize() -> void:
	print("=== WP-04 生成 GLB 加载校验 ===")
	var raw := FileAccess.get_file_as_string("res://assets/manifest.json")
	var parsed: Variant = JSON.parse_string(raw)
	if not parsed is Dictionary:
		problems.append("manifest 解析失败")
		_finish()
		return
	var assets: Dictionary = (parsed as Dictionary).get("assets", {})
	for id: String in assets.keys():
		var d: Dictionary = assets[id]
		var file_path := str(d.get("file", ""))
		if not file_path.ends_with(".glb"):
			continue
		# 只校验 p3_ 前缀（本生成器产出）
		if not file_path.contains("/p3_"):
			continue
		checked += 1
		total_tris += int(d.get("tris", 0))
		_verify(id, file_path)
	_finish()


func _verify(id: String, path: String) -> void:
	if not FileAccess.file_exists(path):
		problems.append("%s：文件不存在 %s" % [id, path])
		return
	var gltf := GLTFDocument.new()
	var state := GLTFState.new()
	var err: int = gltf.append_from_file(path, state)
	if err != OK:
		problems.append("%s：GLTF 加载失败 err=%d" % [id, err])
		return
	var root: Node3D = gltf.generate_scene(state)
	if root == null:
		problems.append("%s：generate_scene 返回 null" % id)
		return
	var mesh_count := _count_meshes(root)
	if mesh_count == 0:
		problems.append("%s：场景内无 MeshInstance3D" % id)
	# 检查模型脚底是否在 y≈0（底面中心锚点约定）
	var min_y := _min_y(root)
	if absf(min_y) > 0.35:
		problems.append("%s：脚底偏离地面 min_y=%.2f" % [id, min_y])
	root.free()


func _count_meshes(node: Node) -> int:
	var n := 0
	if node is MeshInstance3D:
		n += 1
	for c: Node in node.get_children():
		n += _count_meshes(c)
	return n


func _min_y(node: Node3D) -> float:
	var best := INF
	_min_y_recursive(node, node.transform, best)
	# 用可变容器绕过 GDScript 值传递
	var holder := [INF]
	_min_y_recursive2(node, holder)
	return holder[0]


func _min_y_recursive(node: Node3D, _t: Transform3D, _best: float) -> void:
	pass  # 保留签名，实际用 _min_y_recursive2


func _min_y_recursive2(node: Node3D, holder: Array) -> void:
	if node is MeshInstance3D:
		var mesh: Mesh = (node as MeshInstance3D).mesh
		if mesh != null:
			var aabb: AABB = mesh.get_aabb()
			var world := _world_of(node)
			var lo: Vector3 = world * aabb.position
			# AABB 8 角点里取最小 y
			for cx: float in [aabb.position.x, aabb.position.x + aabb.size.x]:
				for cy: float in [aabb.position.y, aabb.position.y + aabb.size.y]:
					for cz: float in [aabb.position.z, aabb.position.z + aabb.size.z]:
						var y: float = (world * Vector3(cx, cy, cz)).y
						if y < holder[0]:
							holder[0] = y
	for c: Node in node.get_children():
		if c is Node3D:
			_min_y_recursive2(c as Node3D, holder)


func _world_of(node: Node3D) -> Transform3D:
	# 累积到根的世界变换（generate_scene 的节点通常无父级变换，直接取自身）
	return node.transform


func _finish() -> void:
	print("校验 %d 个生成 GLB，声明三角面合计 %d" % [checked, total_tris])
	if problems.is_empty():
		print("  OK 生成资产全部可加载、锚点合规")
		quit(0)
	else:
		print("校验失败，%d 个问题：" % problems.size())
		for p: String in problems:
			print("  x " + p)
		quit(1)
