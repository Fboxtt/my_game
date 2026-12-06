extends Node3D
## 主场景：装配逻辑模块 + 构建 3D 场景 + HUD。
##
## 职责边界：
##   - 逻辑模块（modules/）只管状态，不碰节点
##   - 渲染（本目录）只读状态、订阅事件，不写回游戏数据
##   - 这里负责把两者接起来
##
## 固定步长：`_physics_process` 按 project.godot 的 10 Hz 推进逻辑，
## `_process` 每帧只更新表现（光源半径、HUD）。

const MAP_ID := "site37"

var game: Node
var map_def: Dictionary

## 渲染对象
var sun: DirectionalLight3D
var world_env: WorldEnvironment
var fire_nodes: Dictionary = {}  # 诡火 id -> { "light": OmniLight3D, "ring": MeshInstance3D }

## HUD 元素
var hud: Dictionary = {}


func _ready() -> void:
	var bus: Node = get_node("/root/Bus")
	var data: Node = get_node("/root/Data")
	game = get_node("/root/Game")

	map_def = data.call("map", MAP_ID)
	if map_def.is_empty():
		push_error("地图 %s 不存在" % MAP_ID)
		return

	# 1. 装配逻辑模块
	game.call("bind", bus, data)
	game.call("init_runtime", 20261206)
	var mods: Array = [
		FireModule.new(),
		DayNightModule.new(),
		EconomyModule.new(),
	]
	game.call("install", mods)

	# 2. 构建场景
	_build_scene()

	# 3. 放一座初始诡火（地图里的 F 位置）
	var fire_pos: Variant = SceneBuilder.find_cell(map_def, "F")
	if fire_pos != null:
		var pos: Vector3 = fire_pos
		bus.call("emit", Events.BUILDING_PLACED, {
			"id": "fire_main", "defId": "fire", "pos": pos, "level": 1,
		})

	# 4. 订阅事件做表现
	bus.call("on", Events.BUILDING_PLACED, _on_building_placed)
	bus.call("on", Events.FIRE_RADIUS_CHANGED, _on_fire_radius_changed)
	bus.call("on", Events.FIRE_EXTINGUISHED, _on_fire_extinguished)
	bus.call("on", Events.TRAP_THROWN, _on_trap_thrown)
	bus.call("on", Events.TRAP_REELED, _on_trap_reeled)
	bus.call("on", Events.TRAP_CLEARED, _on_trap_cleared)
	bus.call("on", Events.TRAP_EXPIRED, _on_trap_expired)

	# 5. HUD
	_build_hud()
	_refresh_hud()


func _physics_process(delta: float) -> void:
	game.call("step", delta)


func _process(_delta: float) -> void:
	_update_lighting()
	_refresh_hud()


# ---------- 场景 ----------

func _build_scene() -> void:
	var style := _load_style()

	# 地形
	var terrain := SceneBuilder.build_terrain(map_def)
	add_child(terrain)

	# 光照
	var lighting := SceneBuilder.create_lighting(style)
	sun = lighting["sun"]
	world_env = lighting["env"]
	add_child(sun)
	add_child(world_env)

	# 相机
	var cam := SceneBuilder.create_camera(style)
	add_child(cam)
	cam.make_current()


func _load_style() -> Dictionary:
	var raw := FileAccess.get_file_as_string("res://assets/style.json")
	if raw.is_empty():
		return {}
	var parsed: Variant = JSON.parse_string(raw)
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	var d: Dictionary = parsed
	return d


# ---------- 事件表现 ----------

func _on_building_placed(payload: Dictionary) -> void:
	var def_id := str(payload.get("defId", ""))
	var id := str(payload.get("id", ""))
	var pos: Vector3 = payload.get("pos", Vector3.ZERO)
	var asset_id := "building_" + def_id
	var node := ProxyFactory.create(asset_id)
	node.position = pos
	add_child(node)

	if def_id == "fire":
		var light := SceneBuilder.create_fire_light(Color(1.0, 0.7, 0.28))
		light.position = pos + Vector3(0, 1.5, 0)
		add_child(light)
		var ring := SceneBuilder.create_fire_ring(Color(1.0, 0.7, 0.28))
		ring.position = pos + Vector3(0, 0.15, 0)
		add_child(ring)
		fire_nodes[id] = {"light": light, "ring": ring, "pos": pos}


func _on_fire_radius_changed(payload: Dictionary) -> void:
	var id := str(payload.get("fireId", ""))
	var radius := float(payload.get("radius", 0.0))
	if not fire_nodes.has(id):
		return
	var entry: Dictionary = fire_nodes[id]
	var light: OmniLight3D = entry["light"]
	var ring: MeshInstance3D = entry["ring"]
	# 光源范围与光环半径直接读逻辑层数值：燃料不足时光圈自动收缩
	light.omni_range = maxf(radius * 1.6, 0.01)
	light.light_energy = 3.0 if radius > 0.01 else 0.0
	ring.scale = Vector3(maxf(radius, 0.01), 0.05, maxf(radius, 0.01))
	ring.visible = radius > 0.01


func _on_fire_extinguished(payload: Dictionary) -> void:
	var id := str(payload.get("fireId", ""))
	if not fire_nodes.has(id):
		return
	var entry: Dictionary = fire_nodes[id]
	var light: OmniLight3D = entry["light"]
	var ring: MeshInstance3D = entry["ring"]
	light.light_energy = 0.0
	ring.visible = false


func _on_trap_thrown(payload: Dictionary) -> void:
	var to: Vector3 = payload.get("to", Vector3.ZERO)
	var node := ProxyFactory.create("monster_monkey_ghost")
	node.name = "TrapPrey"
	node.position = to
	node.visible = false  # 咬钩前看不见
	add_child(node)


func _on_trap_reeled(payload: Dictionary) -> void:
	var pos: Vector3 = payload.get("pos", Vector3.ZERO)
	var node := get_node_or_null("TrapPrey")
	if node is Node3D:
		var n: Node3D = node
		n.visible = true
		n.position = pos


func _on_trap_cleared(_payload: Dictionary) -> void:
	var node := get_node_or_null("TrapPrey")
	if node != null:
		node.queue_free()


func _on_trap_expired(_payload: Dictionary) -> void:
	var node := get_node_or_null("TrapPrey")
	if node != null:
		node.queue_free()


# ---------- 昼夜光照 ----------

func _update_lighting() -> void:
	var clock: Clock = game.get("clock")
	if clock == null:
		return
	var phase := clock.phase()
	# 白昼亮、夜晚暗。数值集中在这里，想调氛围只改这几个数。
	var target_energy := 1.2
	var target_ambient := 0.6
	match phase:
		Clock.PHASE_DUSK:
			target_energy = 0.5
			target_ambient = 0.35
		Clock.PHASE_NIGHT:
			target_energy = 0.05
			target_ambient = 0.08
	# 平滑过渡，避免阶段切换时跳变
	sun.light_energy = lerpf(sun.light_energy, target_energy, 0.05)
	if world_env != null and world_env.environment != null:
		world_env.environment.ambient_light_energy = lerpf(
			world_env.environment.ambient_light_energy, target_ambient, 0.05
		)


# ---------- HUD ----------

func _build_hud() -> void:
	var layer := CanvasLayer.new()
	layer.name = "HUD"
	add_child(layer)

	var panel := PanelContainer.new()
	panel.position = Vector2(16, 16)
	layer.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.custom_minimum_size = Vector2(240, 0)
	panel.add_child(vbox)

	hud["day"] = _add_row(vbox, "天数")
	hud["phase"] = _add_row(vbox, "时段")
	hud["fuel"] = _add_row(vbox, "燃料")
	hud["radius"] = _add_row(vbox, "安全半径")
	hud["guishi"] = _add_row(vbox, "诡石")
	hud["trap"] = _add_row(vbox, "捕兽夹")

	var sep := HSeparator.new()
	vbox.add_child(sep)

	hud["btn_fuel"] = _add_button(vbox, "投入诡石 +10", _on_add_fuel)
	hud["btn_throw"] = _add_button(vbox, "抛捕兽夹", _on_throw_trap)
	hud["btn_reel"] = _add_button(vbox, "拉回", _on_reel)
	hud["btn_finish"] = _add_button(vbox, "补刀刨尸", _on_finish)

	var hint := Label.new()
	hint.text = "燃料耗尽后光圈熄灭"
	hint.modulate = Color(1, 1, 1, 0.6)
	hint.add_theme_font_size_override("font_size", 12)
	vbox.add_child(hint)


func _add_row(parent: Control, title: String) -> Label:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var key := Label.new()
	key.text = title
	key.custom_minimum_size = Vector2(80, 0)
	row.add_child(key)
	var value := Label.new()
	value.text = "-"
	row.add_child(value)
	return value


func _add_button(parent: Control, text: String, handler: Callable) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.pressed.connect(handler)
	parent.add_child(btn)
	return btn


func _refresh_hud() -> void:
	var clock: Clock = game.get("clock")
	if clock == null or hud.is_empty():
		return

	(hud["day"] as Label).text = str(clock.day)
	(hud["phase"] as Label).text = _phase_label(clock.phase())

	var fire: Object = game.call("service", "fire")
	if fire != null:
		(hud["fuel"] as Label).text = "%.1f / %.0f" % [
			float(fire.call("fuel_of", "fire_main")),
			float(fire.call("capacity_of", "fire_main")),
		]
		(hud["radius"] as Label).text = "%.1f 米" % float(fire.call("radius_of", "fire_main"))

	var eco: Object = game.call("service", "economy")
	if eco != null:
		(hud["guishi"] as Label).text = "%.0f" % float(eco.call("get_guishi"))
		(hud["trap"] as Label).text = "%s（耐久 %d）" % [
			_state_label(str(eco.call("state"))),
			int(eco.call("durability")),
		]
		# 按钮可用性跟着状态走
		(hud["btn_throw"] as Button).disabled = str(eco.call("state")) != "idle"
		(hud["btn_reel"] as Button).disabled = str(eco.call("state")) != "sprung"
		(hud["btn_finish"] as Button).disabled = str(eco.call("state")) != "reeled"


func _phase_label(phase: String) -> String:
	match phase:
		Clock.PHASE_DAY:
			return "白昼"
		Clock.PHASE_DUSK:
			return "黄昏"
		Clock.PHASE_NIGHT:
			return "永夜"
	return phase


func _state_label(state: String) -> String:
	match state:
		"idle":
			return "待命"
		"waiting":
			return "等待咬钩"
		"sprung":
			return "咬钩了"
		"reeled":
			return "拉回中"
	return state


# ---------- 按钮 ----------

func _on_add_fuel() -> void:
	var eco: Object = game.call("service", "economy")
	var fire: Object = game.call("service", "fire")
	if eco == null or fire == null:
		return
	if bool(eco.call("spend", 1.0)):
		fire.call("add_fuel", "fire_main", 10.0)


func _on_throw_trap() -> void:
	var eco: Object = game.call("service", "economy")
	var fire: Object = game.call("service", "fire")
	if eco == null or fire == null:
		return
	var from: Vector3 = fire.call("pos_of", "fire_main")
	# 往圈外 7 米抛（1 级半径 5）
	eco.call("throw_trap", from, from + Vector3(7, 0, 0))


func _on_reel() -> void:
	var eco: Object = game.call("service", "economy")
	if eco != null:
		eco.call("reel")


func _on_finish() -> void:
	var eco: Object = game.call("service", "economy")
	if eco != null:
		eco.call("finish")
