extends Node3D
## 主场景：装配逻辑模块 + 构建 3D 场景 + HUD + 鼠标输入。
##
## 职责边界：
##   - 逻辑模块（modules/）只管状态，不碰节点
##   - 渲染（本目录）只读状态、订阅事件，不写回游戏数据
##   - 这里负责把两者接起来
##
## 固定步长：`_physics_process` 按 project.godot 的 10 Hz 推进逻辑，
## `_process` 每帧只更新表现（光源半径、HUD、角色位置插值）。
##
## 操作：
##   - 方向键 / WASD：按住持续移动角色，松开停下（走 nav 路径）
##   - 鼠标左键点地面：角色走过去
##   - 鼠标右键点地面：朝那一点抛捕兽夹（要求人在光圈内、落点在圈外、距离 1~8 米）
##   - 左上面板按钮：投入诡石续命、抛夹、拉回、补刀
##   - 左上面板"建造"按钮：进入放置模式，左键点地面落建筑，右键/Esc 取消；
##     下方建筑列表可对每座建筑升级（弹三选一）或拆除；
##     农田行另有"种植/收获/施肥"，尸体来自击杀

const MAP_ID := "site37"

var game: Node
var map_def: Dictionary

## 渲染对象
var sun: DirectionalLight3D
var world_env: WorldEnvironment
## 基础雾浓度（来自美术配置）；主动熄火期间临时加浓，做黑雾侵袭表现
var _fog_base: float = 0.01
var cam: Camera3D
var actors: ActorView
## 音频表现层：把 audio 模块的调用记录转成实际播放器
var audio_view: AudioView
## 战斗特效表现层：把事件转成短生命周期 fx_* 节点，到期自动回收。
var fx_view: FxView
## 攻击/受击反馈表现层：伤害飘字、边缘泛红、双通道文字、屏幕震动（FB-ENG）。
var feedback_view: FeedbackView
## 采集表现层（IA-05~08）：四类资源点的差异化动作/粒子/暖金飘字接线。
var harvest_fx: HarvestFxView
## HUD 生命行受击闪色剩余时间（秒），到期恢复主题色。
var _hp_pulse_left: float = 0.0
## 受击音冷却（秒），避免连击叠音爆音（美术规格 B.5）。
var _hurt_sfx_cd: float = 0.0
## 画质表现层：把 quality 档位参数应用到 Viewport / 阴影 / 光源
var quality_view: QualityView
## UI 面板管理器（WP-14）：背包 / 人物面板，快捷键 I/Tab / C
var ui: UIManager
## 建筑动画表现层：驱动弩机转向/炮管后坐/城门开合/叶片旋转/火苗跳动（WP-13）
var building_anim: AnimView = AnimView.new()
## 地上掉落物表现节点：drop id -> Node3D（WP-15 拾取）
var _loot_markers: Dictionary = {}
## 掉落物可视化表现层（LOOT-VIZ）：光环/光柱/浮动/爆开/拾取闪光
var loot_view: LootView
## 世界资源节点层（WP-21）：树/矿/草/废墟，左键互动采集
var world_resources: WorldResources
## 互动目标 id 前缀
const INTERACT_LOOT_PREFIX := "loot_"
## 生态净化节流计时（WP-16）：每 0.5 秒按光圈净化一次侵染度
var _purify_timer: float = 0.0
var fire_nodes: Dictionary = {}  # 诡火 id -> { "light": OmniLight3D, "ring": MeshInstance3D }
var building_nodes: Dictionary = {}  # 建筑 id -> Node3D
## WP-17：建筑 id -> 当前使用模型 assetId，升级时按形态表替换
var building_assets: Dictionary = {}
var fire_id: String = "fire_main"

## 地图半宽（世界坐标），用来把点击位置夹回地图内
var _half_x: float = 15.0
var _half_z: float = 15.0

## HUD 元素
var hud: Dictionary = {}
## 结算界面
var settlement: Dictionary = {}
## 面板底部的一行提示（操作结果）
var _hint: Label
## HUD 滚动容器：内容超出视口时滚动，按钮不会被挤出屏幕
var _hud_scroll: ScrollContainer
## 分辨率下拉
var _resolution_option: OptionButton
var _resolution_index: int = 3
var _display_cfg: Dictionary = {}
## 画质档位下拉
var _quality_option: OptionButton
var _quality_levels: Array[String] = []
## 重启二次确认：首次点击进入确认态， deadline 为到期毫秒时间戳（0 表示未确认）
var _restart_confirm_deadline: int = 0
const RESTART_CONFIRM_MS: int = 5000

## 相机：角度固定（pitch/yaw 不变），缩放只沿视线推拉距离
var _cam_target: Vector3 = Vector3.ZERO
var _cam_pitch: float = 0.0
var _cam_yaw: float = 0.0
var _cam_dist: float = 66.0
var _cam_base_dist: float = 66.0
var _zoom_min: float = 24.0
var _zoom_max: float = 132.0
var _zoom_step: float = 0.88

## 建造交互状态
## 当前放置的建筑 defId（arrow_tower / spike），为空表示普通操作模式
var _place_def: String = ""
## 放置预览：地面光圈（绿=可放，红=不可放）
var _place_preview: MeshInstance3D = null
## 建筑列表签名，避免每帧重建按钮导致点击丢失
var _buildings_signature: String = ""
var building_rows: Dictionary = {}  # 建筑 id -> 行控件

## 方向键 / WASD 持续移动
var _held_move_keys: Dictionary = {}
var _keyboard_moving: bool = false


func _ready() -> void:
	var bus: Node = get_node("/root/Bus")
	var data: Node = get_node("/root/Data")
	game = get_node("/root/Game")

	map_def = data.call("map", MAP_ID)
	if map_def.is_empty():
		push_error("地图 %s 不存在" % MAP_ID)
		return

	_compute_map_extent()

	# 1. 装配逻辑模块（顺序：被依赖的先装）
	#    模块清单来自各模块目录的 module.json，order 小的先装。
	#    新增模块不需要改这里——只要在自己目录放 module.json。
	game.call("bind", bus, data)
	game.call("init_runtime", 20261206)
	game.call("install", ModuleLoader.instantiate_all())

	# 2. 先订阅事件，再放初始诡火——否则放置时的表现回调收不到，
	#    诡火的模型和光圈就不会被创建。
	_bind_events()

	# 3. 走 build 服务放初始诡火（免费），角色站在火旁边
	_place_initial_fire()

	# 4. 构建场景（地形、光照、相机、角色与诡物）
	_build_scene()

	# 4b. 音频表现层：必须在模块装好之后建，才能取到 audio 服务
	audio_view = AudioView.new()
	audio_view.name = "AudioView"
	add_child(audio_view)
	audio_view.setup(game)
	_load_saved_volumes()

	# 4c. 画质表现层：应用画质档位到渲染管线，并采样性能
	quality_view = QualityView.new()
	quality_view.name = "QualityView"
	add_child(quality_view)
	quality_view.setup(game)
	quality_view.bind_lights(sun, _collect_fire_lights())

	# 5. HUD 与结算界面
	_build_hud()
	_build_settlement()
	_refresh_hud()

	# 6. UI 面板层（WP-14）：背包 / 人物属性，独立于 HUD
	ui = UIManager.new()
	ui.name = "UI"
	add_child(ui)
	ui.setup(game)
	# PL-04：新手引导提示接到主场景提示条
	if ui.tutorial != null:
		ui.tutorial.hint.connect(_set_hint)
		ui.tutorial.start_now()


## 集中订阅全部事件；重开时 bus.reset() 后会重新调用这里。
func _bind_events() -> void:
	var bus: Node = get_node("/root/Bus")
	# 特效层先建好再订阅，这样初始放火/早期事件也能接住；重开时复用同一节点重新订阅。
	if fx_view == null or not is_instance_valid(fx_view):
		fx_view = FxView.new()
		fx_view.name = "FxView"
		add_child(fx_view)
	fx_view.setup(bus)
	# 反馈层：只在 UI/Canvas 上做短生命周期反馈，不写回任何游戏数据。
	if feedback_view == null or not is_instance_valid(feedback_view):
		feedback_view = FeedbackView.new()
		feedback_view.name = "FeedbackView"
		add_child(feedback_view)
	feedback_view.setup(bus)
	# IA-05~08：采集粒子层不订阅事件，只由 perform 成功后显式调用；重开复用同一节点。
	if harvest_fx == null or not is_instance_valid(harvest_fx):
		harvest_fx = HarvestFxView.new()
		harvest_fx.name = "HarvestFxView"
		add_child(harvest_fx)
	# 画质档位：用现成 quality 服务初始化降级参数（low 手机默认）。
	var q: Object = game.call("service", Services.QUALITY)
	if q != null:
		var lv := str(q.call("level"))
		feedback_view.set_quality(lv)
		harvest_fx.set_quality(lv)
	bus.call("on", Events.PLAYER_HURT, _on_player_hurt)
	bus.call("on", Events.BUILDING_PLACED, _on_building_placed)
	bus.call("on", Events.BUILDING_UPGRADED, _on_building_upgraded)
	bus.call("on", Events.BUILDING_REMOVED, _on_building_removed)
	bus.call("on", Events.FIRE_RADIUS_CHANGED, _on_fire_radius_changed)
	bus.call("on", Events.FIRE_EXTINGUISHED, _on_fire_extinguished)
	bus.call("on", Events.FIRE_DAMAGED, _on_fire_damaged)
	bus.call("on", Events.FIRE_REPAIRED, _on_fire_repaired)
	bus.call("on", Events.TRAP_THROWN, _on_trap_thrown)
	bus.call("on", Events.TRAP_REELED, _on_trap_reeled)
	bus.call("on", Events.TRAP_CLEARED, _on_trap_cleared)
	bus.call("on", Events.TRAP_EXPIRED, _on_trap_expired)
	bus.call("on", Events.MONSTER_SPAWNED, _on_monster_spawned)
	bus.call("on", Events.MONSTER_KILLED, _on_monster_killed)
	bus.call("on", Events.MONSTER_REMOVED, _on_monster_removed)
	bus.call("on", Events.LOOT_DROPPED, _on_loot_dropped)
	bus.call("on", Events.CROP_READY, _on_crop_ready)
	bus.call("on", Events.CROP_HARVESTED, _on_crop_harvested)
	bus.call("on", Events.WEATHER_CHANGED, _on_weather_changed)
	bus.call("on", Events.WAVE_STARTED, _on_wave_started)
	bus.call("on", Events.WAVE_ENDED, _on_wave_ended)
	bus.call("on", Events.PERK_OFFERED, _on_perk_offered)
	bus.call("on", Events.PERK_CHOSEN, _on_perk_chosen)
	bus.call("on", Events.GAME_OVER, _on_game_over)
	bus.call("on", Events.PLAYER_DIED, _on_player_died)
	bus.call("on", Events.QUALITY_CHANGED, _on_quality_changed)
	bus.call("on", Events.CHAPTER_COMPLETED, _on_chapter_completed)
	# 契约 1.11：防线 / 站点 / 成长 / 势力的表现反馈
	bus.call("on", Events.DEFENSE_GRINDER, func(p: Dictionary) -> void:
		var count := int(p.get("count", 0))
		if count > 0:
			_set_hint("绞肉机绞碎 %d 只诡物" % count)
	)
	bus.call("on", Events.SITE_ARRIVED, func(p: Dictionary) -> void:
		var sites_obj: Object = game.call("service", Services.SITES)
		var reward_mul := float(sites_obj.call("modifier", "guishiMul")) if sites_obj != null else 1.0
		var danger_mul := float(sites_obj.call("modifier", "monsterMul")) if sites_obj != null else 1.0
		_set_hint("抵达 %s：诡石 ×%.1f，来怪 ×%.1f" % [
			str(p.get("name", "")), reward_mul, danger_mul,
		])
	)
	bus.call("on", Events.PROGRESSION_CULTIVATED, func(p: Dictionary) -> void:
		var prog: Object = game.call("service", Services.PROGRESSION)
		var lv := int(prog.call("level_of", str(p.get("stat", "")))) if prog != null else 0
		_set_hint("修行 %s 提升到 %d 级（+%s）" % [
			str(p.get("stat", "")), lv, str(p.get("value", 0)),
		])
	)
	bus.call("on", Events.PROGRESSION_LOOKED_BACK, func(p: Dictionary) -> void:
		_set_hint("向后看：未来两夜诡潮已揭示，寿命 -%.0f（剩余 %d 次）" % [
			float(p.get("hpCost", 0.0)), int(p.get("usesLeft", 0)),
		])
	)
	bus.call("on", Events.PROGRESSION_ROLE_LEARNED, func(p: Dictionary) -> void:
		_set_hint("学会职能：%s" % str(p.get("role", "")))
	)
	bus.call("on", Events.FACTION_TRIBUTE_PAID, func(p: Dictionary) -> void:
		_set_hint("向陈家上缴 %.0f 诡石（第 %d 天）" % [
			float(p.get("amount", 0.0)), int(p.get("day", 0)),
		])
	)
	bus.call("on", Events.FACTION_REPUTATION, func(p: Dictionary) -> void:
		var delta := int(p.get("delta", 0))
		if delta != 0:
			_set_hint("家族声望 %+d（当前 %d）" % [delta, int(p.get("value", 0))])
	)
	bus.call("on", Events.FACTION_INTEL, func(p: Dictionary) -> void:
		_set_hint("花 %.0f 诡石买了两份诡潮情报" % float(p.get("cost", 0.0)))
	)
	bus.call("on", Events.FACTION_BOUNTY, func(p: Dictionary) -> void:
		_set_hint("领取悬赏 %s：+%.0f 诡石" % [
			str(p.get("monsterKind", "")), float(p.get("reward", 0.0)),
		])
	)
	# 契约 1.12：成长 / 理智 / 元素的表现反馈
	bus.call("on", Events.LEVEL_UP, func(p: Dictionary) -> void:
		if str(p.get("who", "")) == "player":
			var points := int(p.get("points", 0))
			_set_hint("升到 %d 级！获得 %d 点属性点（按 C 分配）" % [
				int(p.get("level", 1)), points,
			])
			# UI-24：升级提示落到人物面板，不强制立刻分配
			if ui != null:
				var cp: UIPanelBase = ui.panels.get("character") as UIPanelBase
				if cp != null and cp.has_method("show_level_notice"):
					cp.call("show_level_notice", points)
	)
	bus.call("on", Events.SANITY_THRESHOLD, func(p: Dictionary) -> void:
		if str(p.get("who", "")) == "player":
			_set_hint("理智状态：%s" % str(p.get("band", "")))
	)
	bus.call("on", Events.SANITY_BROKEN, func(_p: Dictionary) -> void:
		_set_hint("理智崩溃！精神永久 -5")
	)
	bus.call("on", Events.LAW_UNLOCKED, func(p: Dictionary) -> void:
		_set_hint("领悟法则 %s 第 %d 序列" % [
			str(p.get("law", "")), int(p.get("sequence", 1)),
		])
	)
	bus.call("on", Events.ELEMENT_REACTED, func(p: Dictionary) -> void:
		_set_hint("元素反应：%s" % str(p.get("reaction", "")))
	)


## 初始诡火走统一的 build 服务；失败时退回直接发事件，保证场景仍能起来。
func _place_initial_fire() -> void:
	var fire_pos: Variant = SceneBuilder.find_cell(map_def, "F")
	if fire_pos == null:
		return
	var pos: Vector3 = fire_pos
	var build: Object = game.call("service", Services.BUILD)
	if build != null and bool(build.call("place_with_id", "fire_main", "fire", pos, 1, false)):
		fire_id = "fire_main"
	else:
		fire_id = "fire_main"
		get_node("/root/Bus").call("emit", Events.BUILDING_PLACED, {
			"id": fire_id, "defId": "fire", "pos": pos, "level": 1,
		})
	var player: Object = game.call("service", Services.PLAYER)
	if player != null:
		# 开局站在火心：亮度够时先撑住，燃料见底才会被诡物扑到
		player.call("place", pos)


func _physics_process(delta: float) -> void:
	_apply_keyboard_move()
	game.call("step", delta)


func _process(delta: float) -> void:
	if _restart_confirm_deadline > 0 and Time.get_ticks_msec() > _restart_confirm_deadline:
		_restart_confirm_deadline = 0
		var btn: Button = hud.get("btn_restart") as Button
		if btn != null:
			btn.text = "重启游戏"
	_update_lighting()
	if audio_view != null:
		audio_view.flush()
	if quality_view != null:
		quality_view.sample(delta)
		var prompt := quality_view.pop_prompt()
		if not prompt.is_empty():
			_set_hint(prompt)
	_refresh_hud()
	if ui != null:
		ui.refresh(delta)
	_update_place_preview()
	actors.sync(
		game.call("service", Services.MONSTERS),
		game.call("service", Services.PLAYER),
		delta
	)
	# 战斗特效：锚点跟着玩家表现节点走，生命周期在本层自行推进。
	if fx_view != null:
		fx_view.set_anchor(actors.player_node() if actors != null else null)
		fx_view.tick(delta)
	# FB-ENG：反馈层生命周期 + 相机震动回位。只走表现帧，不动 _physics_process 的逻辑 tick。
	if feedback_view != null:
		var cam_dirty := feedback_view.tick(delta)
		if cam_dirty:
			_apply_camera_zoom()
	if _hurt_sfx_cd > 0.0:
		_hurt_sfx_cd = maxf(0.0, _hurt_sfx_cd - delta)
	if _hp_pulse_left > 0.0:
		_hp_pulse_left = maxf(0.0, _hp_pulse_left - delta)
		var hp_label: Label = hud.get("hp") as Label
		if hp_label != null:
			var k := clampf(_hp_pulse_left / 0.2, 0.0, 1.0)
			hp_label.scale = Vector2.ONE + Vector2.ONE * (0.25 * k)
			if _hp_pulse_left <= 0.0:
				hp_label.scale = Vector2.ONE
				hp_label.add_theme_color_override("font_color", UITheme.color("text"))
	# 建筑动画（AN-09/AN-11）：驱动弩机/炮管/城门/叶片/火苗
	# 诡火燃料比驱动的抖动加剧通过 actors 的上下文传给玩家节点旁诡火；
	# 建筑火苗用主火燃料比近似（多火场景取最低比，制造紧迫感）。
	var fuel_ratio := 1.0
	var alarm := false
	var fire_svc: Object = game.call("service", Services.FIRE)
	if fire_svc != null and not str(fire_id).is_empty():
		var fuel := float(fire_svc.call("fuel_of", fire_id))
		var cap := float(fire_svc.call("capacity_of", fire_id))
		if cap > 0.0:
			fuel_ratio = clampf(fuel / cap, 0.0, 1.0)
		alarm = fuel_ratio < 0.2
	building_anim.tick(delta, {"fire_fuel_ratio": fuel_ratio, "fire_alarm": alarm})
	actors.set_fire_ctx(fuel_ratio, alarm)
	# 生态净化（WP-16/EC-02）：诡火光圈内侵染归零，扩张光圈=扩张净土
	_purify_timer += delta
	if _purify_timer >= 0.5:
		_purify_timer = 0.0
		var eco_svc: Object = game.call("service", Services.ECOLOGY)
		if eco_svc != null:
			var radius := float(fire_svc.call("radius_of", fire_id)) if fire_svc != null else 0.0
			if radius > 0.0 and not fire_nodes.is_empty():
				var entry: Dictionary = fire_nodes.get(fire_id, {})
				var fp: Vector3 = entry.get("pos", Vector3.ZERO)
				eco_svc.call("purify", fp, radius)


func _unhandled_input(event: InputEvent) -> void:
	# WP-14：UI 面板优先消费快捷键；面板打开时屏蔽场景输入
	if ui != null and ui.handle_input(event):
		get_viewport().set_input_as_handled()
		return
	if ui != null and ui.blocks_game_input():
		return
	if event is InputEventKey:
		var key: InputEventKey = event
		if key.pressed and key.keycode == KEY_ESCAPE and not _place_def.is_empty():
			_cancel_place()
			return
		if key.pressed and (key.keycode == KEY_EQUAL or key.keycode == KEY_KP_ADD):
			_zoom_by(_zoom_step)
			get_viewport().set_input_as_handled()
			return
		if key.pressed and (key.keycode == KEY_MINUS or key.keycode == KEY_KP_SUBTRACT):
			_zoom_by(1.0 / _zoom_step)
			get_viewport().set_input_as_handled()
			return
		if key.pressed and key.keycode == KEY_SPACE:
			_on_player_attack()
			get_viewport().set_input_as_handled()
			return
		# WP-14：1~4 使用背包快捷栏物品
		if key.pressed and key.keycode >= KEY_1 and key.keycode <= KEY_4:
			if ui != null:
				var panel: UIPanelBase = ui.panels.get("inventory") as UIPanelBase
				if panel != null and panel.has_method("use_quick_slot"):
					panel.call("use_quick_slot", key.keycode - KEY_1)
			get_viewport().set_input_as_handled()
			return
		if _is_move_key(key.keycode):
			if key.pressed:
				_held_move_keys[key.keycode] = true
			else:
				_held_move_keys.erase(key.keycode)
			get_viewport().set_input_as_handled()
			return
	if not (event is InputEventMouseButton):
		return
	var mb: InputEventMouseButton = event
	# 滚轮只缩放视野，不当作地面点击（放置模式也不消费）
	if mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
		_zoom_by(_zoom_step)
		get_viewport().set_input_as_handled()
		return
	if mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
		_zoom_by(1.0 / _zoom_step)
		get_viewport().set_input_as_handled()
		return
	if not mb.pressed:
		return
	# 放置模式优先消费左右键：左键落地，右键取消（不抛夹）
	if not _place_def.is_empty():
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			_cancel_place()
			return
		var place_hit: Variant = _pick_ground(mb.position)
		if place_hit != null and mb.button_index == MOUSE_BUTTON_LEFT:
			_try_place(place_hit)
		return
	var hit: Variant = _pick_ground(mb.position)
	if hit == null:
		return
	var p: Vector3 = hit
	if mb.button_index == MOUSE_BUTTON_LEFT:
		# WP-15：左键优先拾取地上的掉落物，未命中才移动
		if not _try_pickup_at(p):
			_on_click_move(p)
	elif mb.button_index == MOUSE_BUTTON_RIGHT:
		_on_click_throw(p)


# ---------- 场景 ----------

func _build_scene() -> void:
	var style := _load_style()

	# 地形（Q-10：同资产 MultiMesh 合批，保留 GLB 多子节点细节）
	var terrain := SceneBuilder.build_terrain_batched(map_def)
	add_child(terrain)

	# WP-21：世界资源点（树/矿/草/废墟）注册为互动目标
	world_resources = WorldResources.new()
	world_resources.name = "WorldResources"
	add_child(world_resources)
	world_resources.setup(game, map_def)
	world_resources.spawn_all()
	# 建筑/NPC 实体互动（WP-21）：farm 收获、祭塔献祭、城门、NPC 对话
	world_resources.register_entity_targets(building_nodes)

	# 光照
	var lighting := SceneBuilder.create_lighting(style)
	sun = lighting["sun"]
	world_env = lighting["env"]
	if world_env != null and world_env.environment != null:
		_fog_base = world_env.environment.fog_density
	add_child(sun)
	add_child(world_env)

	# 相机：角度固定，只记下参数供缩放时重算位置
	cam = SceneBuilder.create_camera(style)
	var cam_cfg: Dictionary = style.get("camera", {})
	var target: Array = cam_cfg.get("target", [0, 0, 0])
	_cam_target = Vector3(float(target[0]), float(target[1]), float(target[2]))
	_cam_pitch = deg_to_rad(float(cam_cfg.get("pitchDeg", 52.0)))
	_cam_yaw = deg_to_rad(float(cam_cfg.get("yawDeg", 0.0)))
	_cam_base_dist = float(cam_cfg.get("distance", 66.0))
	_cam_dist = _cam_base_dist
	_zoom_min = maxf(4.0, float(cam_cfg.get("zoomMin", _cam_base_dist * 0.4)))
	_zoom_max = maxf(_zoom_min + 1.0, float(cam_cfg.get("zoomMax", _cam_base_dist * 2.0)))
	_zoom_step = clampf(float(cam_cfg.get("zoomStep", 0.88)), 0.5, 0.99)
	add_child(cam)
	cam.make_current()

	# 角色与诡物
	actors = ActorView.new()
	actors.name = "Actors"
	add_child(actors)
	actors.setup(get_node("/root/Data"))
	actors.set_threat_visibility(style.get("nightVisibility", {}))
	var player: Object = game.call("service", Services.PLAYER)
	if player != null:
		var asset_id := str(player.call("get_asset_id"))
		var p: Vector3 = player.call("position")
		actors.setup_player(asset_id, p)


## 固定视角缩放：只改沿视线的距离，pitch/yaw 与目标点保持不变。
func _apply_camera_zoom() -> void:
	if cam == null or not is_instance_valid(cam):
		return
	var offset := Vector3(
		sin(_cam_yaw) * cos(_cam_pitch) * _cam_dist,
		sin(_cam_pitch) * _cam_dist,
		cos(_cam_yaw) * cos(_cam_pitch) * _cam_dist
	)
	# FB-ENG 屏幕震动：位置与注视点同量平移，保持 52° 视角/朝向不变；
	# 未震动时 shake 为零，原有缩放行为逐位一致。
	var shake: Vector3 = feedback_view.shake_offset() if feedback_view != null else Vector3.ZERO
	cam.look_at_from_position(_cam_target + offset + shake, _cam_target + shake, Vector3.UP)


## factor < 1 放大（相机靠近），> 1 缩小。范围来自 style.json。
func _zoom_by(factor: float) -> void:
	var next := clampf(_cam_dist * factor, _zoom_min, _zoom_max)
	if is_equal_approx(next, _cam_dist):
		return
	_cam_dist = next
	_apply_camera_zoom()
	var pct := int(round(100.0 * _cam_base_dist / maxf(_cam_dist, 0.01)))
	_set_hint("视野 %d%%（滚轮 / +/- 缩放）" % pct)


func _load_style() -> Dictionary:
	var raw := FileAccess.get_file_as_string("res://assets/style.json")
	if raw.is_empty():
		return {}
	var parsed: Variant = JSON.parse_string(raw)
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	var d: Dictionary = parsed
	return d


## 地图半宽（世界坐标）。与 render/scene_builder.gd 的摆法一致：地图中心在原点。
func _compute_map_extent() -> void:
	var rows: Array = map_def.get("rows", [])
	if rows.is_empty():
		return
	var cell := float(map_def.get("cellSize", 2.0))
	_half_x = (str(rows[0]).length() - 1) * cell * 0.5
	_half_z = (rows.size() - 1) * cell * 0.5


## 屏幕坐标 -> 地面（y=0）上的点。射线平行于地面时返回 null。
func _pick_ground(screen_pos: Vector2) -> Variant:
	if cam == null:
		return null
	var origin := cam.project_ray_origin(screen_pos)
	var dir := cam.project_ray_normal(screen_pos)
	if absf(dir.y) < 0.0001:
		return null
	var t := -origin.y / dir.y
	if t < 0.0:
		return null
	return origin + dir * t


## 把点夹回地图范围内。
func _clamp_to_map(p: Vector3) -> Vector3:
	return Vector3(
		clampf(p.x, -_half_x, _half_x),
		0.0,
		clampf(p.z, -_half_z, _half_z)
	)


# ---------- 事件表现 ----------

func _on_building_placed(payload: Dictionary) -> void:
	var def_id := str(payload.get("defId", ""))
	var id := str(payload.get("id", ""))
	var pos: Vector3 = payload.get("pos", Vector3.ZERO)
	var asset_id := "building_" + def_id
	var node := ProxyFactory.create(asset_id)
	node.position = pos
	add_child(node)
	building_nodes[id] = node
	building_assets[id] = asset_id
	# WP-21：后续建造的建筑补注册互动目标（初始火由 build_scene 批量注册）
	if world_resources != null:
		world_resources.register_building(id, def_id, pos)
	# 建筑运动部件驱动（AN-09）：只有声明了 parts 的资产才会真正建驱动节点
	building_anim.attach(node, asset_id)
	# AN-12：玩家建造动作（初始火放置时 actors 尚未创建，需保护）
	if actors != null and bool(payload.get("byPlayer", false)):
		actors.play_player_action("build")

	if def_id == "fire":
		var light := SceneBuilder.create_fire_light(Color(1.0, 0.7, 0.28))
		light.position = pos + Vector3(0, 1.5, 0)
		add_child(light)
		var ring := SceneBuilder.create_fire_ring(Color(1.0, 0.7, 0.28))
		ring.position = pos + Vector3(0, 0.15, 0)
		add_child(ring)
		fire_nodes[id] = {
			"light": light, "ring": ring, "pos": pos,
			"radius": 0.0, "fade": 1.0, "fadeTarget": 1.0,
		}
		# 新诡火的点光源阴影要按当前画质档位设置
		if quality_view != null:
			quality_view.bind_lights(sun, _collect_fire_lights())


func _collect_fire_lights() -> Array:
	var lights: Array = []
	for entry: Variant in fire_nodes.values():
		if entry is Dictionary:
			var l: Variant = (entry as Dictionary).get("light", null)
			if l != null:
				lights.append(l)
	return lights


## WP-17：升级后按形态表换模型（保持位置与 id，旧节点释放）。
func _on_building_upgraded(payload: Dictionary) -> void:
	var id := str(payload.get("id", ""))
	var def_id := str(payload.get("defId", ""))
	var level := int(payload.get("level", 1))
	var old_asset := str(building_assets.get(id, "building_" + def_id))
	var new_asset := BuildingForms.asset_id_for(def_id, level)
	if new_asset == old_asset or not ProxyFactory.has_asset(new_asset):
		return
	var old_node: Node3D = building_nodes.get(id) as Node3D
	if old_node == null or not is_instance_valid(old_node):
		return
	var pos := old_node.position
	building_anim.detach(old_node)
	old_node.queue_free()
	var node := ProxyFactory.create(new_asset)
	node.position = pos
	add_child(node)
	building_nodes[id] = node
	building_assets[id] = new_asset
	building_anim.attach(node, new_asset)
	# 诡火升级后光要按当前画质重新绑阴影
	if def_id == "fire" and quality_view != null:
		quality_view.bind_lights(sun, _collect_fire_lights())


func _on_building_removed(payload: Dictionary) -> void:
	var id := str(payload.get("id", ""))
	if building_nodes.has(id):
		var node: Variant = building_nodes[id]
		building_nodes.erase(id)
		building_assets.erase(id)
		building_anim.detach(node as Node3D)
		if node != null and is_instance_valid(node):
			(node as Node).queue_free()
	if fire_nodes.has(id):
		var entry: Dictionary = fire_nodes[id]
		for obj: Variant in [entry.get("light"), entry.get("ring")]:
			if obj != null and is_instance_valid(obj):
				(obj as Node).queue_free()
		fire_nodes.erase(id)


func _on_perk_offered(payload: Dictionary) -> void:
	if not hud.has("perk_box"):
		return
	var box: VBoxContainer = hud["perk_box"]
	for child: Node in box.get_children():
		child.queue_free()
	var title := Label.new()
	title.text = "升级三选一："
	box.add_child(title)
	var options: Array = payload.get("options", [])
	for option: Variant in options:
		var entry: Dictionary = option
		var perk_id := str(entry.get("id", ""))
		var text := "%s（%s）" % [str(entry.get("name", perk_id)), str(entry.get("rarity", "common"))]
		var btn := Button.new()
		btn.text = text
		var pick := func() -> void: _choose_perk(perk_id)
		btn.pressed.connect(pick)
		box.add_child(btn)
	box.visible = not options.is_empty()


func _on_perk_chosen(_payload: Dictionary) -> void:
	if not hud.has("perk_box"):
		return
	var box: VBoxContainer = hud["perk_box"]
	for child: Node in box.get_children():
		child.queue_free()
	box.visible = false


func _choose_perk(perk_id: String) -> void:
	var build: Object = game.call("service", Services.BUILD)
	if build != null:
		build.call("choose_perk", perk_id)


func _on_game_over(payload: Dictionary) -> void:
	if settlement.is_empty():
		return
	var go: Object = game.call("service", Services.GAMEOVER)
	var data_report: Dictionary = go.call("summary") if go != null else {}
	var reason := str(payload.get("reason", data_report.get("reason", "")))
	var won := reason == "victory"
	# 黑暗宽限期：reason 演进为 fire_out_after_grace，但结算文案必须是「诡火熄灭」。
	# 白名单同时覆盖老 fire_out 与新 reason，避免新失败被误显示成「角色死亡」。
	var reason_text := "胜利：撑过永夜" if won else (
		"诡火熄灭（黑暗宽限期耗尽）" if reason in ["fire_out", "fire_out_after_grace"] else "角色死亡"
	)
	var label: Label = settlement["label"]
	label.text = "%s\n存活天数：%d\n击杀：%d\n诡石：%.0f" % [
		reason_text,
		int(data_report.get("day", 1)),
		int(data_report.get("kills", 0)),
		float(data_report.get("guishi", 0.0)),
	]
	var layer: CanvasLayer = settlement["layer"]
	layer.visible = true
	_set_hint("游戏结束，可点击重新开始")


func _restart_game() -> void:
	var bus: Node = get_node("/root/Bus")
	var data_node: Node = get_node("/root/Data")
	_restart_confirm_deadline = 0
	var restart_btn: Button = hud.get("btn_restart") as Button
	if restart_btn != null:
		restart_btn.text = "重启游戏"
	var layer: CanvasLayer = settlement.get("layer")
	if layer != null:
		layer.visible = false
	game.call("shutdown")
	bus.call("reset")
	_clear_presentation()
	game.call("bind", bus, data_node)
	game.call("init_runtime", 20261206)
	game.call("install", ModuleLoader.instantiate_all())
	_bind_events()
	# WP-21：bus.reset 清掉了事件订阅，资源层需要重新装配并生成
	if world_resources != null:
		world_resources.clear()
		world_resources.setup(game, map_def)
		world_resources.spawn_all()
	_place_initial_fire()
	# 初始火放好后补注册实体目标（build_scene 时尚未放火）
	if world_resources != null:
		world_resources.register_entity_targets(building_nodes)
	var player: Object = game.call("service", Services.PLAYER)
	if player != null and actors != null:
		var asset_id := str(player.call("get_asset_id"))
		var p: Vector3 = player.call("position")
		actors.setup_player(asset_id, p)
	_refresh_hud()
	_set_hint("新的一局开始")


func _clear_presentation() -> void:
	building_anim.clear()
	if fx_view != null:
		fx_view.clear()
	# IA-05~08：采集粒子一并回收，重开后无残留碎屑。
	if harvest_fx != null and is_instance_valid(harvest_fx):
		harvest_fx.clear()
	# FB-ENG：飘字/泛红/震动全部复位，重开后无残留 UI。
	if feedback_view != null:
		feedback_view.clear()
	_hp_pulse_left = 0.0
	_hurt_sfx_cd = 0.0
	var hp_label: Label = hud.get("hp") as Label
	if hp_label != null:
		hp_label.scale = Vector2.ONE
		hp_label.add_theme_color_override("font_color", UITheme.color("text"))
	if cam != null and is_instance_valid(cam):
		_apply_camera_zoom()
	for id: String in _loot_markers.keys():
		var lm: Variant = _loot_markers[id]
		if lm != null and is_instance_valid(lm):
			(lm as Node).queue_free()
	_loot_markers.clear()
	# LOOT-VIZ：重开时一并清掉光环/光柱/爆开，避免残留到下一局。
	if loot_view != null and is_instance_valid(loot_view):
		loot_view.clear()
	var interact_svc: Object = game.call("service", Services.INTERACT)
	if interact_svc != null:
		for id2: String in interact_svc.call("targets").keys():
			if id2.begins_with(INTERACT_LOOT_PREFIX):
				interact_svc.call("remove_target", id2)
	for id: String in building_nodes.keys():
		var node: Variant = building_nodes[id]
		if node != null and is_instance_valid(node):
			(node as Node).queue_free()
	building_nodes.clear()
	building_assets.clear()
	for id: String in fire_nodes.keys():
		var entry: Dictionary = fire_nodes[id]
		for obj: Variant in [entry.get("light"), entry.get("ring")]:
			if obj != null and is_instance_valid(obj):
				(obj as Node).queue_free()
	fire_nodes.clear()
	# 建造交互状态也随重开复位，否则会残留放置模式/旧按钮
	_place_def = ""
	_clear_preview()
	_buildings_signature = ""
	building_rows.clear()
	_held_move_keys.clear()
	_keyboard_moving = false
	if actors != null:
		actors.call("clear")
	var trap_node := get_node_or_null("TrapPrey")
	if trap_node != null:
		trap_node.queue_free()


func _on_fire_radius_changed(payload: Dictionary) -> void:
	var id := str(payload.get("fireId", ""))
	var radius := float(payload.get("radius", 0.0))
	if not fire_nodes.has(id):
		return
	var entry: Dictionary = fire_nodes[id]
	var light: OmniLight3D = entry["light"]
	var ring: MeshInstance3D = entry["ring"]
	# 光源范围与光环半径直接读逻辑层数值：燃料不足时光圈自动收缩。
	# 亮度用 fade 逐帧趋近目标，熄灭不是"啪"地一下黑，而是 0.5 秒左右渐灭。
	entry["radius"] = radius
	entry["fadeTarget"] = 1.0 if radius > 0.01 else 0.0
	light.omni_range = maxf(radius * 1.6, 0.01)
	ring.scale = Vector3(maxf(radius, 0.01), 0.05, maxf(radius, 0.01))
	ring.visible = radius > 0.01


func _on_fire_extinguished(payload: Dictionary) -> void:
	var id := str(payload.get("fireId", ""))
	if not fire_nodes.has(id):
		return
	var entry: Dictionary = fire_nodes[id]
	entry["fadeTarget"] = 0.0
	# 具体渐灭由 _update_lighting 逐帧做完；事故熄灭的提示由 fire.damaged 发
	if str(payload.get("reason", "")) == "manual":
		_set_hint("诡火已主动熄灭，诡物正聚向旧火位置；布好地刺/箭塔后点“重燃”")


func _on_fire_damaged(payload: Dictionary) -> void:
	var id := str(payload.get("fireId", ""))
	var reason := str(payload.get("reason", ""))
	var fire_svc: Object = game.call("service", Services.FIRE)
	var cost := float(fire_svc.call("repair_cost_of", id)) if fire_svc != null else 0.0
	_set_hint("诡火熄灭（%s），已损坏！花 %d 诡石修复" % [
		_extinguish_reason_label(reason), int(cost),
	])


func _on_fire_repaired(_payload: Dictionary) -> void:
	_set_hint("诡火修复完成，重新亮起")


func _on_trap_thrown(payload: Dictionary) -> void:
	# AN-12/AN-16：抛夹时玩家挥臂动作，音效由 audio 模块订阅 TRAP_THROWN 自动播
	if actors != null:
		actors.play_player_action("throw")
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


func _on_monster_spawned(payload: Dictionary) -> void:
	actors.on_monster_spawned(payload)


func _on_monster_killed(payload: Dictionary) -> void:
	actors.on_monster_killed(payload)
	var reward := float(payload.get("guishi", 0.0))
	if reward > 0.0:
		_set_hint("击杀 %s，+%d 诡石" % [str(payload.get("kind", "")), int(reward)])


func _on_monster_removed(payload: Dictionary) -> void:
	actors.on_monster_removed(payload)


func _on_loot_dropped(payload: Dictionary) -> void:
	var name := str(payload.get("name", "异宝"))
	var grade := str(payload.get("grade", ""))
	_set_hint("掉落 %s（%s 品级）· 左键点击拾取" % [name, grade])
	# WP-15/IA-04：在地上生成可见掉落物，并注册为可拾取目标
	var drop_id := str(payload.get("id", ""))
	if drop_id.is_empty():
		return
	var pos: Vector3 = payload.get("pos", Vector3.ZERO)
	# LOOT-VIZ：按物品挑模型（修旧 S/A/B/C 死映射——实际品级是白绿蓝黄紫红七彩），
	# 认不出的物品按品级强度回落：B 档以上用异宝，C 档用诡石。
	var item_id := str(payload.get("itemId", ""))
	var item_assets := {
		"guishi_shard": "item_guishi",
		"mushroom_seed": "item_seed_monkey_mushroom",
		"ghost_skin": "item_treasure_skin",
		"stone_vein_seed": "item_seed_guishi_vein",
		"wenshanxiang": "item_treasure_wen_tian_xiang",
		"snow_lotus": "item_treasure_snow_lotus",
		"ghost_eye": "item_treasure_eye",
		"mourning_lantern": "item_treasure_lantern",
		"glass_doll": "item_treasure_glass_doll",
		"heaven_stone": "item_treasure_tiandao_stone",
	}
	var grade_asset: String = str(item_assets.get(item_id, ""))
	if grade_asset.is_empty():
		grade_asset = "item_strange_treasure" if LootView.tier_of(grade) >= 1 else "item_guishi"
	var marker := ProxyFactory.create(str(grade_asset))
	marker.name = "Loot_" + drop_id
	marker.position = pos + Vector3(0, 0.15, 0)
	marker.scale = marker.scale * 0.6
	add_child(marker)
	_loot_markers[drop_id] = marker
	# LOOT-VIZ：掉落瞬间爆开 + 品级光环/光柱/浮动（纯表现，不动拾取逻辑）。
	if loot_view == null or not is_instance_valid(loot_view):
		loot_view = LootView.new()
		loot_view.name = "LootView"
		add_child(loot_view)
	loot_view.attach(drop_id, marker, grade)
	loot_view.spawn_burst(pos + Vector3(0, 0.3, 0), grade)
	var interact_svc: Object = game.call("service", Services.INTERACT)
	if interact_svc != null:
		interact_svc.call("register_target", INTERACT_LOOT_PREFIX + drop_id,
			"pickup", pos, "distance", {"consume": true})


## 左键互动（WP-15 拾取 + WP-21 资源）：命中掉落物则拾取，命中资源则采集。
## 返回是否命中并消费了互动，未命中时才应触发移动。
func _try_pickup_at(p: Vector3) -> bool:
	var interact_svc: Object = game.call("service", Services.INTERACT)
	if interact_svc == null:
		return false
	var hit := str(interact_svc.call("hover_at", p, "distance"))
	if hit.begins_with(WorldResources.ENT_PREFIX):
		var info: Dictionary = world_resources.entity_of(hit) if world_resources != null else {}
		var result: Dictionary = interact_svc.call("perform", hit)
		if bool(result.get("ok", false)):
			_dispatch_entity_action(str(info.get("action", "")), info)
		return true
	if hit.begins_with(WorldResources.RES_PREFIX):
		# IA-05~08：meta/kind 必须在 perform 之前取——perform 发 interact.performed，
		# world_resources 会同步 consume(id) 并擦掉 _meta。
		var info: Dictionary = world_resources.info_of(hit) if world_resources != null else {}
		var kind := str(info.get("kind", ""))
		var target: Dictionary = interact_svc.call("target", hit)
		var meta: Dictionary = target.get("meta", {})
		var result: Dictionary = interact_svc.call("perform", hit)
		if bool(result.get("ok", false)):
			var msg := str(result.get("message", "互动完成"))
			_set_hint("%s · %s" % [kind, msg])
			# 差异化一次性动作；未知 kind 回落 pickup，旧行为不回归。
			var action := HarvestFxView.action_for(kind)
			if actors != null:
				actors.play_player_action(action)
			# 粒子从玩家指向资源喷碎屑；不依赖相机/视口，headless 可生成。
			var fx_pos := p + Vector3(0, 0.6, 0)
			var dir := Vector3.RIGHT
			var pnode: Node3D = actors.player_node() if actors != null else null
			if pnode != null and is_instance_valid(pnode):
				var to_res := p - (pnode as Node3D).global_position
				dir = to_res.normalized() if to_res.length_squared() > 0.0001 else Vector3.RIGHT
			if harvest_fx != null and is_instance_valid(harvest_fx):
				harvest_fx.spawn_for(kind, fx_pos, dir)
			# 飘字：数值/物品名来自 perform 回执 reward + 目标 meta.itemId，禁止写死数量。
			var reward: Dictionary = result.get("reward", {})
			var reward_text := HarvestFxView.reward_text(reward, str(meta.get("itemId", "")))
			if not reward_text.is_empty() and feedback_view != null \
					and is_instance_valid(feedback_view) and cam != null \
					and is_instance_valid(cam) and get_viewport() != null:
				feedback_view.spawn_resource_text(reward_text,
					cam.unproject_position(p + Vector3(0, 0.9, 0)),
					HarvestFxView.text_color_key(kind))
		return true
	if not hit.begins_with(INTERACT_LOOT_PREFIX):
		return false
	var result: Dictionary = interact_svc.call("perform", hit)
	if bool(result.get("ok", false)):
		var drop_id := hit.substr(INTERACT_LOOT_PREFIX.length())
		if _loot_markers.has(drop_id):
			var marker: Node = _loot_markers[drop_id]
			_loot_markers.erase(drop_id)
			# LOOT-VIZ：拾取闪光 + 摘掉光环/光柱（标记 queue_free 后下一帧也会自动清扫，
			# 这里主动 detach 让闪光与光环消失同帧，无残留）。
			if loot_view != null and is_instance_valid(loot_view):
				var flash_pos: Vector3 = marker.position if is_instance_valid(marker) else p
				loot_view.spawn_pickup_flash(flash_pos)
				loot_view.detach(drop_id)
			if is_instance_valid(marker):
				marker.queue_free()
		_set_hint("拾取成功")
		if actors != null:
			actors.play_player_action("pickup")
	return true


## WP-21：把互动动作分派到真实服务（按 action 调不同模块）。
func _dispatch_entity_action(action: String, info: Dictionary) -> void:
	var target_id := str(info.get("targetId", ""))
	var meta: Dictionary = info.get("meta", {})
	var msg := ""
	match action:
		"harvest":
			var farm: Object = game.call("service", Services.FARM)
			if farm != null:
				var result: Dictionary = farm.call("harvest", target_id)
				msg = "收获 %d 份作物" % int(result.get("count", 0))
		"plant":
			var farm: Object = game.call("service", Services.FARM)
			if farm != null and bool(farm.call("plant", target_id)):
				msg = "播种完成"
		"sacrifice":
			var ritual: Object = game.call("service", Services.RITUAL)
			if ritual != null:
				var result: Dictionary = ritual.call("sacrifice")
				msg = "献祭：%s ×%d" % [
					str(result.get("kind", "收获")), int(result.get("amount", 0)),
				]
		"gate":
			msg = "城门状态切换（需手动指令）"
		"repair":
			msg = "发出修理请求"
		"talk":
			var npc: Object = game.call("service", Services.NPC)
			if npc != null:
				msg = str(npc.call("talk", target_id))
		_:
			msg = "互动完成"
	if not msg.is_empty():
		_set_hint(msg)
	if actors != null:
		actors.play_player_action("pickup")


func _on_wave_started(payload: Dictionary) -> void:
	_set_hint("第 %d 夜：诡潮来袭，%d 只" % [
		int(payload.get("wave", 0)), int(payload.get("count", 0)),
	])


func _on_wave_ended(payload: Dictionary) -> void:
	if bool(payload.get("survived", false)):
		_set_hint("天亮了，诡潮退去")
	else:
		_set_hint("诡火没能撑过这一夜")


# ---------- 昼夜光照 ----------

func _update_lighting() -> void:
	var clock: Clock = game.get("clock")
	if clock == null:
		return
	var phase := clock.phase()
	# BUG-1：夜间诡物挂微弱自发光轮廓环（听觉提示已由音频 P0 恢复，视觉保持克制）。
	if actors != null:
		actors.set_night(phase == Clock.PHASE_NIGHT)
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
	# 雨天可见度下降：光照与环境光一起按比例压暗
	var weather: Object = game.call("service", Services.WEATHER)
	if weather != null:
		var vis := clampf(float(weather.call("visibility_mul")), 0.1, 1.0)
		target_energy *= vis
		target_ambient *= vis
	# 主动熄火 / 诱敌期间黑雾侵袭：环境压暗 + 雾变浓
	var dark_strength := _darkness_strength()
	target_energy *= 1.0 - 0.35 * dark_strength
	target_ambient *= 1.0 - 0.45 * dark_strength
	# 平滑过渡，避免阶段切换时跳变
	sun.light_energy = lerpf(sun.light_energy, target_energy, 0.05)
	if world_env != null and world_env.environment != null:
		var env: Environment = world_env.environment
		env.ambient_light_energy = lerpf(env.ambient_light_energy, target_ambient, 0.05)
		env.fog_density = lerpf(env.fog_density, _fog_base + 0.035 * dark_strength, 0.05)

	# 每团火的光源/光圈独立渐灭，避免瞬时黑屏
	for id: String in fire_nodes.keys():
		var entry: Dictionary = fire_nodes[id]
		var target_fade := clampf(float(entry.get("fadeTarget", 1.0)), 0.0, 1.0)
		var fade := lerpf(float(entry.get("fade", 1.0)), target_fade, 0.08)
		if absf(fade - target_fade) < 0.01:
			fade = target_fade
		entry["fade"] = fade
		var light: OmniLight3D = entry["light"]
		var ring: MeshInstance3D = entry["ring"]
		if light != null and is_instance_valid(light):
			light.light_energy = 3.0 * fade
		if ring != null and is_instance_valid(ring):
			var r := maxf(float(entry.get("radius", 0.0)) * fade, 0.01)
			ring.scale = Vector3(r, 0.05, r)
			ring.visible = fade > 0.05 and r > 0.01


## 黑雾强度：主火被主动熄火或诱敌点仍生效时，画面压暗、雾加浓。
func _darkness_strength() -> float:
	var strength := 0.0
	var fire: Object = game.call("service", Services.FIRE)
	if fire != null and bool(fire.call("is_quenched", fire_id)):
		strength = 1.0
	var monsters: Object = game.call("service", Services.MONSTERS)
	if monsters != null:
		var combat: Dictionary = game.data().call("cfg", "combat")
		var duration := maxf(float(combat.get("lureDuration", 12.0)), 0.01)
		strength = maxf(strength, clampf(float(monsters.call("lure_left")) / duration, 0.0, 1.0))
	return strength


# ---------- HUD ----------

func _build_hud() -> void:
	var layer := CanvasLayer.new()
	layer.name = "HUD"
	add_child(layer)

	var panel := PanelContainer.new()
	panel.name = "HudPanel"
	panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	panel.offset_left = 16
	panel.offset_top = 16
	layer.add_child(panel)

	# 内容比屏幕高时滚动，保证底部操作按钮永远够得着
	var scroll := ScrollContainer.new()
	scroll.name = "HudScroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.follow_focus = true
	panel.add_child(scroll)
	_hud_scroll = scroll
	hud["hud_scroll"] = scroll

	var vbox := VBoxContainer.new()
	vbox.name = "HudRows"
	vbox.custom_minimum_size = Vector2(260, 0)
	scroll.add_child(vbox)

	hud["day"] = _add_row(vbox, "天数")
	hud["chapter"] = _add_row(vbox, "章节目标")
	hud["phase"] = _add_row(vbox, "时段")
	hud["ecology"] = _add_row(vbox, "生态")
	hud["fuel"] = _add_row(vbox, "燃料")
	hud["radius"] = _add_row(vbox, "安全半径")
	hud["brightness"] = _add_row(vbox, "亮度/威慑")
	hud["guishi"] = _add_row(vbox, "诡石")
	hud["trap"] = _add_row(vbox, "捕兽夹")
	hud["wave"] = _add_row(vbox, "诡潮")
	hud["monsters"] = _add_row(vbox, "诡物")
	hud["boss"] = _add_row(vbox, "诡王")
	hud["player"] = _add_row(vbox, "角色")
	hud["hp"] = _add_row(vbox, "生命")
	hud["loot"] = _add_row(vbox, "异宝")
	hud["equipped"] = _add_row(vbox, "装备")
	hud["farm"] = _add_row(vbox, "农田")
	hud["weather"] = _add_row(vbox, "天气")
	hud["lure"] = _add_row(vbox, "诱敌")
	hud["market"] = _add_row(vbox, "坊市")
	hud["npc"] = _add_row(vbox, "同伴")
	hud["ritual"] = _add_row(vbox, "祭塔")
	hud["quest"] = _add_row(vbox, "任务")
	hud["charm"] = _add_row(vbox, "魅惑")
	hud["site"] = _add_row(vbox, "站点")
	hud["defense"] = _add_row(vbox, "防线")
	hud["growth"] = _add_row(vbox, "修行")
	hud["attrs"] = _add_row(vbox, "属性/境界")
	hud["sanity"] = _add_row(vbox, "理智")
	hud["power"] = _add_row(vbox, "元素/法则")
	hud["faction"] = _add_row(vbox, "家族/商会")
	# 黑暗宽限期倒计时（仅宽限期内有值，其余显示"—"）
	hud["grace"] = _add_row(vbox, "黑暗宽限")

	var sep := HSeparator.new()
	vbox.add_child(sep)

	# 背包/装备入口：原来只有 I/Tab 快捷键，玩家反馈"没看到"，这里补一个显眼按钮。
	hud["btn_inventory"] = _add_button(vbox, "背包 / 装备（I）", _on_open_inventory)
	hud["btn_fuel"] = _add_button(vbox, "投入诡石 +10", _on_add_fuel)
	hud["btn_repair"] = _add_button(vbox, "修复诡火", _on_repair_fire)
	hud["btn_quench"] = _add_button(vbox, "熄火诱敌（免费）", _on_quench_fire)
	hud["btn_relight"] = _add_button(vbox, "重燃诡火（免费）", _on_relight_fire)
	hud["btn_attack"] = _add_button(vbox, "近战攻击（空格）", _on_player_attack)
	hud["btn_throw"] = _add_button(vbox, "抛捕兽夹（免费）", _on_throw_trap)
	hud["btn_replace_trap"] = _add_button(vbox, "换新夹子（免费）", _on_replace_trap)
	hud["btn_reel"] = _add_button(vbox, "拉回", _on_reel)
	hud["btn_finish"] = _add_button(vbox, "补刀刨尸", _on_finish)
	hud["btn_item"] = _add_button(vbox, "装备/使用异宝", _on_use_item)

	var sep2 := HSeparator.new()
	vbox.add_child(sep2)

	# 建造：按钮进入放置模式，下面的列表逐座管理升级/拆除
	hud["btn_build_tower"] = _add_button(
		vbox, "建造箭塔（%d）" % int(_def_cost("arrow_tower")),
		func() -> void: _start_place("arrow_tower")
	)
	hud["btn_build_spike"] = _add_button(
		vbox, "建造地刺（%d）" % int(_def_cost("spike")),
		func() -> void: _start_place("spike")
	)
	hud["btn_build_farm"] = _add_button(
		vbox, "建造农田（%d）" % int(_def_cost("farm")),
		func() -> void: _start_place("farm")
	)
	hud["buildings_box"] = VBoxContainer.new()
	vbox.add_child(hud["buildings_box"])

	# 完整版系统：坊市 / 同伴 / 祭塔 / 任务
	var sep_full := HSeparator.new()
	vbox.add_child(sep_full)
	hud["btn_buy_seed"] = _add_button(vbox, "坊市买猴头菇种子", _on_buy_seed)
	hud["btn_sell_item"] = _add_button(vbox, "卖一件异宝", _on_sell_item)
	hud["btn_appraise"] = _add_button(vbox, "鉴定异宝（1 诡石）", _on_appraise)
	hud["btn_gift"] = _add_button(vbox, "给瘸猴赠礼", _on_gift_npc)
	hud["btn_recruit"] = _add_button(vbox, "招募瘸猴", _on_recruit_npc)
	hud["btn_sacrifice"] = _add_button(vbox, "献祭尸体", _on_sacrifice)
	hud["btn_claim_quest"] = _add_button(vbox, "领取任务奖励", _on_claim_quest)

	# 存档：存 / 读 / 删（槽位 1）
	hud["wood_light"] = _add_row(vbox, "木材照明")
	hud["btn_add_wood"] = _add_button(vbox, "加木材 +10", _on_add_wood)

	hud["save_info"] = _add_row(vbox, "存档")
	hud["btn_save"] = _add_button(vbox, "存档（槽位 1）", _on_save_game)
	hud["btn_load"] = _add_button(vbox, "读档（槽位 1）", _on_load_game)
	hud["btn_delete_save"] = _add_button(vbox, "删除存档", _on_delete_save)

	# 阶段二/三：立体防线 / 多站点 / 修行 / 家族商会
	hud["btn_build_wall"] = _add_button(
		vbox, "建造城墙（%d）" % int(_def_cost("wall")),
		func() -> void: _start_place("wall")
	)
	hud["btn_build_grinder"] = _add_button(
		vbox, "建造绞肉机（%d）" % int(_def_cost("grinder")),
		func() -> void: _start_place("grinder")
	)
	hud["btn_travel"] = _add_button(vbox, "前往下一站点", _on_travel_next)
	hud["btn_cultivate"] = _add_button(vbox, "修行攻击（6 起）", _on_cultivate)
	hud["btn_look_back"] = _add_button(vbox, "向后看（扣 20 生命上限）", _on_look_back)
	hud["btn_learn_role"] = _add_button(vbox, "学职能：夜行者", _on_learn_role)
	hud["btn_allocate"] = _add_button(vbox, "属性点：投体质", _on_allocate_attr)
	hud["btn_meditate"] = _add_button(vbox, "冥想（+15 理智）", _on_meditate)
	hud["btn_unlock_law"] = _add_button(vbox, "解锁燃烧法则", _on_unlock_law)
	hud["btn_pay_tribute"] = _add_button(vbox, "向陈家上缴", _on_pay_tribute)
	hud["btn_buy_intel"] = _add_button(vbox, "买诡潮情报（5）", _on_buy_intel)
	hud["btn_claim_bounty"] = _add_button(vbox, "领取悬赏", _on_claim_bounty)

	var sep3 := HSeparator.new()
	vbox.add_child(sep3)

	hud["perk_box"] = VBoxContainer.new()
	var perk_box: VBoxContainer = hud["perk_box"]
	perk_box.visible = false
	vbox.add_child(perk_box)

	# 剧情对话：触发按钮 + 对话面板（逐句推进 + 选项）
	hud["btn_dialog"] = _add_button(vbox, "剧情对话（瘸猴）", _on_open_dialog)
	hud["dialog_box"] = VBoxContainer.new()
	var dialog_box: VBoxContainer = hud["dialog_box"]
	dialog_box.visible = false
	vbox.add_child(dialog_box)

	# 黑暗宽限期全屏警告横幅：平时隐藏，宽限期内显示倒计时（含文字与颜色冗余）。
	hud["grace_banner"] = Label.new()
	var grace_banner: Label = hud["grace_banner"]
	grace_banner.name = "GraceBanner"
	grace_banner.text = ""
	grace_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	grace_banner.custom_minimum_size = Vector2(280, 0)
	grace_banner.add_theme_font_size_override("font_size", 18)
	grace_banner.set_anchors_preset(Control.PRESET_TOP_WIDE)
	grace_banner.offset_top = 16
	grace_banner.visible = false
	layer.add_child(grace_banner)

	_hint = Label.new()
	_hint.text = "亮度够高诡物进不了光圈；方向键/WASD 移动，右键抛夹"
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint.custom_minimum_size = Vector2(240, 0)
	_hint.add_theme_font_size_override("font_size", 12)
	_hint.modulate = Color(1, 1, 1, 0.75)
	vbox.add_child(_hint)

	# 视野与分辨率：固定角度，只缩放；分辨率预设来自 data/config/display.json
	var sep4 := HSeparator.new()
	vbox.add_child(sep4)
	var view_row := HBoxContainer.new()
	vbox.add_child(view_row)
	var zoom_out := _add_button(view_row, "-", func() -> void: _zoom_by(1.0 / _zoom_step))
	zoom_out.custom_minimum_size = Vector2(34, 0)
	var zoom_in := _add_button(view_row, "+", func() -> void: _zoom_by(_zoom_step))
	zoom_in.custom_minimum_size = Vector2(34, 0)
	var restart_btn := _add_button(view_row, "重启游戏", _on_restart_game)
	restart_btn.custom_minimum_size = Vector2(72, 0)
	hud["btn_restart"] = restart_btn
	_display_cfg = game.data().call("cfg", "display")
	var presets: Array = _display_cfg.get("presets", [])
	_resolution_option = OptionButton.new()
	_resolution_option.custom_minimum_size = Vector2(150, 0)
	for entry: Dictionary in presets:
		_resolution_option.add_item(str(entry.get("label", "?")))
	if not presets.is_empty() and DisplayServer.get_name() != "headless":
		var saved_cfg := ConfigFile.new()
		if saved_cfg.load("user://display.cfg") == OK:
			var saved := int(saved_cfg.get_value("display", "preset", _resolution_index))
			if saved >= 0 and saved < presets.size():
				_resolution_index = saved
	_resolution_option.selected = _resolution_index
	_resolution_option.item_selected.connect(_on_resolution_selected)
	view_row.add_child(_resolution_option)
	hud["resolution"] = _resolution_option
	hud["btn_zoom_in"] = zoom_in
	hud["btn_zoom_out"] = zoom_out

	# 音量滑条：四条总线可调，设置持久化到 user://audio.cfg
	var audio: Object = game.call("service", Services.AUDIO)
	if audio != null:
		var vol_row := HBoxContainer.new()
		vbox.add_child(vol_row)
		for bus_name: String in audio.call("buses"):
			if bus_name == "Master":
				continue
			var label := Label.new()
			label.text = bus_name
			label.custom_minimum_size = Vector2(42, 0)
			vol_row.add_child(label)
			var slider := HSlider.new()
			slider.min_value = 0.0
			slider.max_value = 1.0
			slider.step = 0.05
			slider.value = float(audio.call("volume_of", bus_name))
			slider.custom_minimum_size = Vector2(70, 0)
			slider.value_changed.connect(_on_volume_changed.bind(bus_name))
			vol_row.add_child(slider)
			hud["vol_" + bus_name] = slider

	# 画质档位：四选一，切换立即生效；自动降档只降不升
	var q: Object = game.call("service", Services.QUALITY)
	if q != null:
		var q_row := HBoxContainer.new()
		vbox.add_child(q_row)
		var q_label := Label.new()
		q_label.text = "画质"
		q_label.custom_minimum_size = Vector2(30, 0)
		q_row.add_child(q_label)
		_quality_option = OptionButton.new()
		_quality_levels = q.call("order")
		var q_levels: Dictionary = q.call("levels")
		for lv: String in _quality_levels:
			var lv_name: String = str((q_levels.get(lv, {}) as Dictionary).get("label", lv))
			_quality_option.add_item(lv_name)
		var cur_idx: int = _quality_levels.find(str(q.call("level")))
		_quality_option.selected = maxi(cur_idx, 0)
		_quality_option.item_selected.connect(_on_quality_selected)
		_quality_option.custom_minimum_size = Vector2(120, 0)
		q_row.add_child(_quality_option)
		hud["quality"] = _quality_option
		var auto_btn := _add_button(q_row, "自动降档:" + ("开" if bool(q.call("is_auto")) else "关"), _on_toggle_auto_quality)
		auto_btn.custom_minimum_size = Vector2(96, 0)
		hud["btn_auto_quality"] = auto_btn

	get_viewport().size_changed.connect(_layout_hud)
	_layout_hud()
	if not presets.is_empty() and DisplayServer.get_name() != "headless":
		apply_resolution(_resolution_index)


func _build_settlement() -> void:
	var layer := CanvasLayer.new()
	layer.name = "Settlement"
	layer.visible = false
	add_child(layer)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(center)

	var panel := PanelContainer.new()
	center.add_child(panel)
	var vbox := VBoxContainer.new()
	panel.add_child(vbox)

	var label := Label.new()
	label.text = "游戏结束"
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.custom_minimum_size = Vector2(280, 0)
	vbox.add_child(label)

	var btn := Button.new()
	btn.text = "重新开始"
	btn.pressed.connect(_restart_game)
	vbox.add_child(btn)

	# 读档重来：失败后从槽位 1 读档继续，让存档真正闭环。
	# 走现有 _on_load_game 的读档逻辑，再收起结算层并恢复推进。
	var load_btn := Button.new()
	load_btn.text = "读档重来（槽位 1）"
	load_btn.pressed.connect(_on_settlement_load)
	vbox.add_child(load_btn)

	settlement = {"layer": layer, "label": label, "button": btn, "load_button": load_btn}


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


func _set_hint(text: String) -> void:
	if _hint != null:
		_hint.text = text


## 视口变化时重排：滚动区高度 = 视口高度 - 上下留白，底部按钮不会被挤出去。
func _layout_hud() -> void:
	if _hud_scroll == null:
		return
	var vp: Vector2 = get_viewport().get_visible_rect().size
	var h := maxf(220.0, vp.y - 32.0)
	_hud_scroll.custom_minimum_size = Vector2(292, h)


## 重启游戏：两步确认，避免误触丢进度。
## 首次点击进入确认态（按钮变"确认重启？"），RESTART_CONFIRM_MS 内再点一次才真正重开；
## 超时或在确认态外点击都会复位。结算界面的"重新开始"按钮仍直接调用 _restart_game()。
func _on_restart_game() -> void:
	var btn: Button = hud.get("btn_restart") as Button
	var now: int = Time.get_ticks_msec()
	if _restart_confirm_deadline == 0 or now > _restart_confirm_deadline:
		_restart_confirm_deadline = now + RESTART_CONFIRM_MS
		if btn != null:
			btn.text = "确认重启？"
		_set_hint("再点一次“确认重启？”重开本局，当前进度会丢失")
		return
	# 确认态内二次点击：真正重开
	_restart_confirm_deadline = 0
	if btn != null:
		btn.text = "重启游戏"
	_restart_game()


func _on_resolution_selected(index: int) -> void:
	apply_resolution(index)


## 启动时读回上次保存的音量；没有存档时沿用 audio.json 默认。
func _load_saved_volumes() -> void:
	var audio: Object = game.call("service", Services.AUDIO)
	if audio == null:
		return
	var cfg := ConfigFile.new()
	if cfg.load("user://audio.cfg") != OK:
		return
	for bus_name: String in audio.call("buses"):
		if cfg.has_section_key("volume", bus_name):
			audio.call("set_volume", bus_name, float(cfg.get_value("volume", bus_name, 1.0)))


## 音量滑条：把值写回 audio 服务并持久化。
func _on_volume_changed(value: float, bus_name: String) -> void:
	var audio: Object = game.call("service", Services.AUDIO)
	if audio == null:
		return
	audio.call("set_volume", bus_name, value)
	var cfg := ConfigFile.new()
	for name: String in audio.call("buses"):
		cfg.set_value("volume", name, float(audio.call("volume_of", name)))
	cfg.save("user://audio.cfg")
	_set_hint("%s 音量 %d%%" % [bus_name, int(round(value * 100.0))])


func _on_quality_selected(index: int) -> void:
	var q: Object = game.call("service", Services.QUALITY)
	if q == null or index < 0 or index >= _quality_levels.size():
		return
	var lv := str(_quality_levels[index])
	if bool(q.call("set_level", lv, "manual")):
		_set_hint("画质切换到 %s（立即生效）" % str(q.call("label")))
		_refresh_quality_button()


func _on_toggle_auto_quality() -> void:
	var q: Object = game.call("service", Services.QUALITY)
	if q == null:
		return
	q.call("set_auto", not bool(q.call("is_auto")))
	_set_hint("自动降档已" + ("开启" if bool(q.call("is_auto")) else "关闭"))
	_refresh_quality_button()


func _refresh_quality_button() -> void:
	var q: Object = game.call("service", Services.QUALITY)
	if q == null or not hud.has("btn_auto_quality"):
		return
	var btn := hud["btn_auto_quality"] as Button
	if btn != null:
		btn.text = "自动降档:" + ("开" if bool(q.call("is_auto")) else "关")


func _on_quality_changed(_payload: Dictionary) -> void:
	# 自动降档后同步下拉显示；手动切换时值已一致，这里幂等
	var q: Object = game.call("service", Services.QUALITY)
	if q == null:
		return
	# AN-07：动画 LOD 降频随画质档位。低档相位降频，极致档全速。
	var lv := str(q.call("level"))
	# FB-ENG-FOLLOWUP：反馈层随档位降级（飘字/泛红/震动），文字与图标不降。
	if feedback_view != null:
		feedback_view.set_quality(lv)
	# IA-05~08：采集粒子随档位降级（low 硬门，上限 4 / 数量减半 / TTL 缩短）。
	if harvest_fx != null and is_instance_valid(harvest_fx):
		harvest_fx.set_quality(lv)
	var div := {"low": 3, "medium": 1, "high": 0, "ultra": 0}.get(lv, 0) as int
	if actors != null:
		actors.anim.set_lod_div(div)
	building_anim.set_lod_div(div)
	if _quality_option == null:
		return
	var idx: int = _quality_levels.find(lv)
	if idx >= 0 and _quality_option.selected != idx:
		_quality_option.selected = idx
	_refresh_quality_button()


func _on_chapter_completed(payload: Dictionary) -> void:
	var story: Object = game.call("service", Services.STORY)
	if story == null:
		return
	var ch := int(payload.get("chapter", 0))
	var teaser := str(story.call("next_teaser"))
	_set_hint("第 %d 章完成！%s" % [ch, teaser])


# ---------- 背包 / 装备面板入口 ----------

## HUD「背包 / 装备（I）」按钮：与 I/Tab 快捷键等价，走 UIManager 统一开合。
func _on_open_inventory() -> void:
	if ui == null:
		return
	ui.open("inventory")
	_set_hint("已打开背包 / 装备栏（头 / 手 / 饰三槽）；再按 I 或 Esc 关闭")


# ---------- 剧情对话面板 ----------

func _on_open_dialog() -> void:
	var story: Object = game.call("service", Services.STORY)
	if story == null:
		return
	if bool(story.call("start_dialog", "hou_intro")):
		_render_dialog()


func _render_dialog() -> void:
	var story: Object = game.call("service", Services.STORY)
	if story == null or not hud.has("dialog_box"):
		return
	var box: VBoxContainer = hud["dialog_box"]
	for child: Node in box.get_children():
		child.queue_free()
	if str(story.call("active_dialog")).is_empty():
		box.visible = false
		return
	var line: Dictionary = story.call("current_line")
	if line.is_empty():
		box.visible = false
		return
	var who := str(line.get("who", ""))
	var text := str(line.get("text", ""))
	var speaker := Label.new()
	speaker.text = who
	speaker.add_theme_font_size_override("font_size", 13)
	box.add_child(speaker)
	var body := Label.new()
	body.text = "「%s」" % text
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.custom_minimum_size = Vector2(240, 0)
	box.add_child(body)
	if bool(story.call("dialog_finished")):
		var choices: Array = story.call("dialog_choices")
		for i: int in choices.size():
			var c: Dictionary = choices[i]
			var pick := Callable(self, "_choose_dialog_line").bind(i)
			box.add_child(_add_button(box, str(c.get("text", "…")), pick))
	else:
		box.add_child(_add_button(box, "继续 ▸", _advance_dialog_ui))
	box.visible = true


func _advance_dialog_ui() -> void:
	var story: Object = game.call("service", Services.STORY)
	if story == null:
		return
	story.call("advance_dialog")
	_render_dialog()


func _choose_dialog_line(idx: int) -> void:
	var story: Object = game.call("service", Services.STORY)
	if story == null:
		return
	story.call("choose_dialog", idx)
	if str(story.call("active_dialog")).is_empty():
		hud["dialog_box"].visible = false
	else:
		_render_dialog()


## 运行时切换分辨率；全屏预设的 width/height 为 0。
## headless 下不碰真实窗口，只更新状态，方便自动化断言。
func apply_resolution(index: int) -> void:
	var presets: Array = _display_cfg.get("presets", [])
	if index < 0 or index >= presets.size():
		return
	_resolution_index = index
	var preset: Dictionary = presets[index]
	var w := int(preset.get("width", 0))
	var h := int(preset.get("height", 0))
	if DisplayServer.get_name() != "headless":
		var win := get_window()
		if w <= 0 or h <= 0:
			var screen: Vector2i = DisplayServer.screen_get_size()
			w = maxi(screen.x, 640)
			h = maxi(screen.y, 360)
			win.mode = Window.MODE_FULLSCREEN
		else:
			win.mode = Window.MODE_WINDOWED
			# 编辑器内嵌的 Game 演示窗尺寸由 Godot 面板控制，
			# 强行改 Window.size 只会把面板撑出滚动条；独立运行才改真实窗口。
			if not OS.has_feature("editor"):
				win.size = Vector2i(w, h)
		# 关键：同步内容缩放基准。只改窗口尺寸的话，project.godot 里
		# 写死的 1280×720 会让 canvas_items 把整个 UI 等比放大，
		# 看起来只是"变大"，渲染分辨率其实没换。
		win.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
		win.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
		win.content_scale_size = Vector2i(w, h)
		var saved_cfg := ConfigFile.new()
		saved_cfg.set_value("display", "preset", index)
		saved_cfg.save("user://display.cfg")
	_layout_hud()
	_set_hint(("分辨率 %dx%d" % [w, h]) if int(preset.get("width", 0)) > 0 else "分辨率：全屏")


func _refresh_hud() -> void:
	var clock: Clock = game.get("clock")
	if clock == null or hud.is_empty():
		return

	(hud["day"] as Label).text = str(clock.day)
	# 章节目标（story 模块）：显示当前章标题与完成进度
	var story: Object = game.call("service", Services.STORY)
	if story != null and hud.has("chapter"):
		var ch_title := str(story.call("chapter_title"))
		var ch_prog := float(story.call("chapter_progress"))
		(hud["chapter"] as Label).text = "%s %d%%" % [ch_title, int(round(ch_prog * 100.0))]
	(hud["phase"] as Label).text = _phase_label(clock.phase())
	# 生态：玩家所在位置的侵染档位（WP-16），让玩家理解光圈=生态边界
	if hud.has("ecology"):
		var eco: Object = game.call("service", Services.ECOLOGY)
		if eco != null:
			var pos: Vector3 = Vector3.ZERO
			var player_svc: Object = game.call("service", Services.PLAYER)
			if player_svc != null:
				pos = player_svc.call("position")
			var cval := float(eco.call("corruption_at", pos))
			var cname := str(eco.call("tier_name", cval))
			(hud["ecology"] as Label).text = "%s %d" % [cname, int(round(cval))]
		else:
			(hud["ecology"] as Label).text = "—"

	var fire: Object = game.call("service", Services.FIRE)
	if fire != null:
		var damaged := bool(fire.call("is_damaged", fire_id))
		var quenched := bool(fire.call("is_quenched", fire_id))
		var alive := bool(fire.call("is_alive", fire_id))
		var reason := str(fire.call("damage_reason_of", fire_id))
		var fuel_text := "%.1f / %.0f" % [
			float(fire.call("fuel_of", fire_id)), float(fire.call("capacity_of", fire_id)),
		]
		if damaged:
			fuel_text = "已损坏（%s）· %s" % [_extinguish_reason_label(reason), fuel_text]
		elif quenched:
			fuel_text = "已熄火（燃料保留）· %s" % fuel_text
		(hud["fuel"] as Label).text = fuel_text
		(hud["radius"] as Label).text = "%.1f 米%s" % [
			float(fire.call("radius_of", fire_id)),
			"（损坏）" if damaged else ("（熄火）" if quenched else ""),
		]
		var bright := float(fire.call("brightness_of", fire_id))
		(hud["brightness"] as Label).text = "%.1f（挡 %d 阶）" % [bright, int(floorf(bright))]
		# 修复按钮：只在事故损坏时亮起；熄火是战术，走免费的"重燃"
		var repair_btn := hud["btn_repair"] as Button
		var repair_cost := int(fire.call("repair_cost_of", fire_id))
		repair_btn.text = "修复诡火（%d 诡石）" % repair_cost
		repair_btn.disabled = not damaged
		(hud["btn_fuel"] as Button).disabled = damaged
		(hud["btn_quench"] as Button).disabled = not alive
		(hud["btn_relight"] as Button).disabled = not quenched

	var eco: Object = game.call("service", Services.ECONOMY)
	if eco != null:
		(hud["guishi"] as Label).text = "%.0f" % float(eco.call("get_guishi"))
		(hud["trap"] as Label).text = "%s（免费·耐久 %d）" % [
			_state_label(str(eco.call("state"))),
			int(eco.call("durability")),
		]
		# 按钮可用性跟着状态走
		(hud["btn_throw"] as Button).disabled = str(eco.call("state")) != "idle"
		(hud["btn_reel"] as Button).disabled = str(eco.call("state")) != "sprung"
		(hud["btn_finish"] as Button).disabled = str(eco.call("state")) != "reeled"

	var waves: Object = game.call("service", Services.WAVES)
	if waves != null:
		if bool(waves.call("is_active")):
			var extra := "波间休整" if bool(waves.call("resting")) else ""
			(hud["wave"] as Label).text = "第 %d 夜 %d/%d 波（待出 %d/%d）%s" % [
				int(waves.call("current_wave")),
				int(waves.call("sub_wave")),
				int(waves.call("sub_wave_count")),
				int(waves.call("pending_count")),
				int(waves.call("total_count")),
				extra,
			]
		else:
			(hud["wave"] as Label).text = "平静"

	var monsters: Object = game.call("service", Services.MONSTERS)
	if monsters != null:
		var repelled := int(monsters.call("repelled_count"))
		(hud["monsters"] as Label).text = "%d 只（挡在圈外 %d）" % [
			int(monsters.call("count")), repelled,
		]

	var boss: Object = game.call("service", Services.BOSS)
	if boss != null:
		(hud["boss"] as Label).text = "%d 只（第 %d 夜）" % [
			int(boss.call("alive_count")), int(boss.call("current_night")),
		]

	var player: Object = game.call("service", Services.PLAYER)
	if player != null:
		var safe := bool(player.call("is_safe"))
		(hud["player"] as Label).text = "在光圈内" if safe else "在圈外！"
		(hud["player"] as Label).modulate = Color(1, 1, 1) if safe else Color(1.0, 0.45, 0.4)
		var hp_now := float(player.call("hp"))
		var hp_max := maxf(float(player.call("max_hp")), 0.01)
		var hp_text := "%.0f / %.0f" % [hp_now, hp_max]
		# D6：低血态不只靠红色数字，补 "[!]危险" 形状+文字通道（ASCII 图标避缺字）。
		if hp_now < hp_max * 0.3:
			hp_text += "  [!]危险"
		(hud["hp"] as Label).text = hp_text

	var loot: Object = game.call("service", Services.LOOT)
	if loot != null:
		var best := str(loot.call("best_grade"))
		(hud["loot"] as Label).text = "%d 件%s" % [
			int(loot.call("count")),
			"（最高 %s）" % best if not best.is_empty() else "",
		]

	var items: Object = game.call("service", Services.ITEMS)
	if items != null:
		var parts: Array[String] = []
		for slot: String in items.call("slots"):
			var item_id := str(items.call("equipped", slot))
			if not item_id.is_empty():
				parts.append("%s:%s" % [slot, item_id])
		var text := ""
		for part: String in parts:
			if not text.is_empty():
				text += " "
			text += part
		(hud["equipped"] as Label).text = text if not text.is_empty() else "无"
		(hud["btn_item"] as Button).disabled = (items.call("inventory") as Array).is_empty()

	var weather: Object = game.call("service", Services.WEATHER)
	if weather != null:
		var w: Vector2 = weather.call("wind")
		(hud["weather"] as Label).text = "%s（风 %.1f,%.1f）" % [
			"雨" if str(weather.call("kind_of")) == "rain" else "晴", w.x, w.y,
		]

	if monsters != null:
		var left := float(monsters.call("lure_left"))
		(hud["lure"] as Label).text = ("%.1f 秒（诡物聚向旧火）" % left) if left > 0.0 else "无"

	# 完整版系统：坊市 / 同伴 / 祭塔 / 任务 / 魅惑
	var market_svc: Object = game.call("service", Services.MARKET)
	if market_svc != null:
		(hud["market"] as Label).text = "声望 %d" % int(market_svc.call("reputation"))
		var seed_price := float(market_svc.call("price_of", "mushroom_seed"))
		var seed_count := 0
		for entry: Dictionary in market_svc.call("stock"):
			if str(entry.get("itemId", "")) == "mushroom_seed":
				seed_count = int(entry.get("count", 0))
		(hud["btn_buy_seed"] as Button).disabled = seed_count <= 0 or seed_price <= 0.0 \
			 or eco == null or float(eco.call("get_guishi")) < seed_price
		var inv: Array = items.call("inventory") if items != null else []
		(hud["btn_sell_item"] as Button).disabled = inv.is_empty()
		(hud["btn_appraise"] as Button).disabled = inv.is_empty() or eco == null \
			or float(eco.call("get_guishi")) < 1.0

	var npc_svc: Object = game.call("service", Services.NPC)
	if npc_svc != null:
		var comps: Array = npc_svc.call("companions")
		var aff := int(npc_svc.call("affinity_of", "hou"))
		var npc_text := "同伴 %d（瘸猴好感 %d）" % [comps.size(), aff]
		var pop_svc: Object = game.call("service", Services.POPULATION)
		if pop_svc != null:
			npc_text += "｜人口 %d/%d 领主%d 士气%d" % [
				int(pop_svc.call("population")), int(pop_svc.call("capacity")),
				int(pop_svc.call("lord_level")), int(pop_svc.call("morale")),
			]
		(hud["npc"] as Label).text = npc_text
		(hud["btn_gift"] as Button).disabled = items == null \
			or int(items.call("count_of", "mushroom_seed")) <= 0
		(hud["btn_recruit"] as Button).disabled = bool(npc_svc.call("recruited", "hou")) \
			or aff < 3

	var ritual_svc: Object = game.call("service", Services.RITUAL)
	if ritual_svc != null:
		(hud["ritual"] as Label).text = "尸体 %d · 铜管 %d" % [
			int(ritual_svc.call("corpses")), int(ritual_svc.call("copper_pipe_count")),
		]
		(hud["btn_sacrifice"] as Button).disabled = int(ritual_svc.call("corpses")) <= 0

	var quest_svc: Object = game.call("service", Services.QUEST)
	if quest_svc != null:
		var active: Array = quest_svc.call("active")
		if active.is_empty():
			(hud["quest"] as Label).text = "全部完成"
			(hud["btn_claim_quest"] as Button).disabled = true
		else:
			var q: Dictionary = active[0]
			(hud["quest"] as Label).text = "%s %d/%d" % [
				str(q.get("title", "")), int(q.get("count", 0)), int(q.get("target", 0)),
			]
			(hud["btn_claim_quest"] as Button).disabled = not bool(
				quest_svc.call("is_complete", str(q.get("id", "")))
			)

	if player != null:
		(hud["charm"] as Label).text = ("魅惑 %.1f 秒" % float(player.call("charm_left"))) \
			if bool(player.call("is_charmed")) else "无"

	var farm: Object = game.call("service", Services.FARM)
	if farm != null:
		var farms_ready := 0
		var build_obj: Object = game.call("service", Services.BUILD)
		if build_obj != null:
			for bid: Variant in build_obj.call("ids"):
				if str(build_obj.call("def_of", str(bid))) == "farm":
					farms_ready += int(farm.call("ready_count", str(bid)))
		(hud["farm"] as Label).text = "熟 %d，尸体 %d" % [
			farms_ready, int(farm.call("corpse_count")),
		]

	# 阶段二/三状态：站点 / 防线 / 修行 / 家族
	var sites_svc: Object = game.call("service", Services.SITES)
	if sites_svc != null:
		var info: Dictionary = sites_svc.call("current_info")
		(hud["site"] as Label).text = "%s（诡石×%.1f 怪量×%.1f）冷却 %d 天" % [
			str(info.get("name", "")),
			float(sites_svc.call("modifier", "guishiMul")),
			float(sites_svc.call("modifier", "monsterMul")),
			int(sites_svc.call("cooldown_left")),
		]

	var defense_svc: Object = game.call("service", Services.DEFENSE)
	if defense_svc != null:
		(hud["defense"] as Label).text = "墙 %d · 绞肉机 %d" % [
			int(defense_svc.call("wall_count")), int(defense_svc.call("grinder_count")),
		]

	var prog_svc: Object = game.call("service", Services.PROGRESSION)
	if prog_svc != null:
		var atk_lv := int(prog_svc.call("level_of", "attackDamage"))
		var atk_max := int(prog_svc.call("max_level_of", "attackDamage"))
		(hud["growth"] as Label).text = "攻击 %d/%d · 向后看 %d 次 · 职能 %d" % [
			atk_lv, atk_max,
			int(prog_svc.call("uses_left")),
			(prog_svc.call("roles") as Array).size(),
		]
		(hud["btn_cultivate"] as Button).disabled = atk_lv >= atk_max \
			or eco == null or float(eco.call("get_guishi")) < float(prog_svc.call("cost_of", "attackDamage"))
		(hud["btn_look_back"] as Button).disabled = int(prog_svc.call("uses_left")) <= 0
		(hud["btn_learn_role"] as Button).disabled = bool(prog_svc.call("has_role", "nightwalker")) \
			or eco == null or float(eco.call("get_guishi")) < 10.0

	var growth_svc: Object = game.call("service", Services.GROWTH)
	if growth_svc != null:
		var a: Dictionary = growth_svc.call("attrs_of", "player")
		(hud["attrs"] as Label).text = "Lv%d %s · 体%d 力%d 敏%d 感%d 精%d · 点%d" % [
			int(growth_svc.call("level_of", "player")),
			str(growth_svc.call("realm_of", "player")),
			int(float(a.get("vit", 0.0))), int(float(a.get("str", 0.0))),
			int(float(a.get("agi", 0.0))), int(float(a.get("per", 0.0))),
			int(float(a.get("spi", 0.0))), int(growth_svc.call("points_left", "player")),
		]
		(hud["btn_allocate"] as Button).disabled = int(growth_svc.call("points_left", "player")) <= 0

	var mind_svc: Object = game.call("service", Services.MIND)
	if mind_svc != null:
		var san := float(mind_svc.call("san", "player"))
		var san_max := float(mind_svc.call("san_max", "player"))
		(hud["sanity"] as Label).text = "%.0f / %.0f %s · 士气 %.0f" % [
			san, san_max, str(mind_svc.call("band_of", "player")),
			float(mind_svc.call("morale", "site")),
		]
		(hud["btn_meditate"] as Button).disabled = san >= san_max - 0.01

	var power_svc: Object = game.call("service", Services.POWER)
	if power_svc != null:
		var fire_aff := float(power_svc.call("affinity", "player", "fire"))
		var seq := int(power_svc.call("law_sequence", "player", "burning"))
		(hud["power"] as Label).text = "火亲和 %.0f · 燃烧法则 %d 序列 · 容量 %d" % [
			fire_aff, seq, int(power_svc.call("law_capacity", "player")),
		]
		(hud["btn_unlock_law"] as Button).disabled = seq >= 1 \
			or fire_aff < 100.0 or int(power_svc.call("law_capacity", "player")) < 1

	var faction_svc: Object = game.call("service", Services.FACTION)
	if faction_svc != null:
		(hud["faction"] as Label).text = "声望 %d · 上缴 %d 天 · 漏 %d" % [
			int(faction_svc.call("reputation")),
			int(faction_svc.call("days_to_tribute")),
			int(faction_svc.call("tribute_missed")),
		]
		(hud["btn_pay_tribute"] as Button).disabled = not bool(faction_svc.call("tribute_due")) \
			or eco == null or float(eco.call("get_guishi")) < 12.0
		(hud["btn_buy_intel"] as Button).disabled = eco == null \
			or float(eco.call("get_guishi")) < 5.0
		(hud["btn_claim_bounty"] as Button).disabled = _claimable_bounty(faction_svc).is_empty()

	var vision: Object = game.call("service", Services.VISION)
	if vision != null and hud.has("wood_light"):
		(hud["wood_light"] as Label).text = "照明 %.1f 米（木材 %.0f）" % [
			float(vision.call("light_radius")), float(vision.call("wood_fuel")),
		]

	var save_svc := _save_service()
	if save_svc != null and hud.has("save_info"):
		var meta: Dictionary = save_svc.call("meta_of", "slot1")
		if meta.is_empty():
			(hud["save_info"] as Label).text = "无存档"
		else:
			(hud["save_info"] as Label).text = "第 %d 天 · %d 诡石 · %d 杀" % [
				int(meta.get("day", 1)), int(meta.get("guishi", 0)), int(meta.get("kills", 0)),
			]

	# 建造按钮：放置模式中锁住，游戏结束后也不能再建
	var can_build := bool(game.get("running")) and _place_def.is_empty()
	(hud["btn_build_tower"] as Button).disabled = not can_build
	(hud["btn_build_spike"] as Button).disabled = not can_build
	(hud["btn_build_farm"] as Button).disabled = not can_build
	(hud["btn_build_wall"] as Button).disabled = not can_build
	(hud["btn_build_grinder"] as Button).disabled = not can_build
	_refresh_building_list()
	_refresh_building_labels()

	# 黑暗宽限期倒计时（读 gameover 服务，表现层只读）：文字 + 颜色阈值冗余。
	var go_svc: Object = game.call("service", Services.GAMEOVER)
	var grace_row: Label = hud.get("grace") as Label
	var grace_banner: Label = hud.get("grace_banner") as Label
	var grace_on := go_svc != null and bool(go_svc.call("grace_active"))
	if grace_on:
		var remain := float(go_svc.call("grace_remaining"))
		var warn := "诡火已熄 · 黑暗中 %.1fs（快修复或重燃！）" % remain
		if grace_row != null:
			grace_row.text = "%.1f 秒" % remain
		if grace_banner != null:
			grace_banner.text = warn
			grace_banner.visible = true
			# >10s 琥珀；5~10s 橙红；≤5s 红（颜色之外的文字与倒计时提供冗余）。
			if remain <= 5.0:
				grace_banner.modulate = Color(1.0, 0.3, 0.3)
			elif remain <= 10.0:
				grace_banner.modulate = Color(1.0, 0.55, 0.2)
			else:
				grace_banner.modulate = Color(1.0, 0.85, 0.25)
	else:
		if grace_row != null:
			grace_row.text = "—"
		if grace_banner != null:
			grace_banner.text = ""
			grace_banner.visible = false


## 从配置里找第一个已完成且没领过的悬赏；没有返回空串。
func _claimable_bounty(faction_svc: Object) -> String:
	var cfg: Dictionary = game.data().call("cfg", "faction")
	for entry: Variant in cfg.get("bounties", []):
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var def: Dictionary = entry
		var kind := str(def.get("monsterKind", ""))
		if kind.is_empty() or bool(faction_svc.call("claimed", kind)):
			continue
		if int(faction_svc.call("bounty_progress", kind)) >= int(def.get("required", 0)):
			return kind
	return ""


func _phase_label(phase: String) -> String:
	match phase:
		Clock.PHASE_DAY:
			return "白昼"
		Clock.PHASE_DUSK:
			return "黄昏"
		Clock.PHASE_NIGHT:
			return "永夜"
	return phase


func _extinguish_reason_label(reason: String) -> String:
	match reason:
		"burnt_out":
			return "燃料烧尽"
		"drained":
			return "被诡物抽干"
		"pounced":
			return "被诡物扑灭"
		"drowned":
			return "被暴雨浇灭"
		"bolted":
			return "被诡王击灭"
		"manual":
			return "主动熄火（诱敌）"
	return reason if not reason.is_empty() else "原因不明"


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


# ---------- 建造交互 ----------

func _def_of_building(def_id: String) -> Dictionary:
	return game.data().call("building", def_id)


func _def_name(def_id: String) -> String:
	return str(_def_of_building(def_id).get("name", def_id))


func _def_cost(def_id: String) -> float:
	var levels: Array = _def_of_building(def_id).get("levels", [])
	if levels.is_empty():
		return 0.0
	return float((levels[0] as Dictionary).get("cost", 0.0))


func _def_max_level(def_id: String) -> int:
	return maxi(1, (_def_of_building(def_id).get("levels", []) as Array).size())


## 点"建造"按钮：进入放置模式并创建地面预览光圈。
func _start_place(def_id: String) -> void:
	if not bool(game.get("running")):
		return
	if _def_of_building(def_id).is_empty():
		return
	_place_def = def_id
	_clear_preview()
	_place_preview = SceneBuilder.create_fire_ring(Color(0.3, 1.0, 0.45))
	_place_preview.name = "PlacePreview"
	_place_preview.scale = Vector3(1.2, 0.05, 1.2)
	add_child(_place_preview)
	_set_hint("放置%s：左键点地面确认，右键/Esc 取消" % _def_name(def_id))
	_update_place_preview()


func _cancel_place() -> void:
	if _place_def.is_empty():
		return
	_place_def = ""
	_clear_preview()
	_set_hint("左键点地面移动，右键点地面抛夹")


func _clear_preview() -> void:
	if _place_preview != null and is_instance_valid(_place_preview):
		_place_preview.queue_free()
	_place_preview = null


## 预览跟着鼠标走，绿=可放，红=不可放。
func _update_place_preview() -> void:
	if _place_preview == null or _place_def.is_empty():
		return
	var hit: Variant = _pick_ground(get_viewport().get_mouse_position())
	if hit == null:
		return
	var pos := _clamp_to_map(hit)
	_place_preview.position = pos + Vector3(0, 0.12, 0)
	var build: Object = game.call("service", Services.BUILD)
	var ok := build != null and bool(build.call("can_place", _place_def, pos, 1))
	var color := Color(0.3, 1.0, 0.45) if ok else Color(1.0, 0.3, 0.3)
	var mat: StandardMaterial3D = _place_preview.material_override as StandardMaterial3D
	if mat != null:
		mat.albedo_color = color
		mat.emission = color


## 放置模式下左键落点：服务端校验通过后建造，成功即退出放置模式。
func _try_place(raw_pos: Vector3) -> void:
	if _place_def.is_empty():
		return
	var build: Object = game.call("service", Services.BUILD)
	if build == null:
		return
	var pos := _clamp_to_map(raw_pos)
	if not bool(build.call("can_place", _place_def, pos, 1)):
		_set_hint("这里放不下：格子被占/不可通行，或诡石不够")
		return
	var id := str(build.call("place", _place_def, pos, 1))
	if id.is_empty():
		_set_hint("建造失败")
		return
	var name := _def_name(_place_def)
	_cancel_place()
	_set_hint("建好%s（%s）" % [name, id])
	_refresh_building_list()


func _on_upgrade_building(building_id: String) -> void:
	var build: Object = game.call("service", Services.BUILD)
	if build == null:
		return
	var next := int(build.call("level_of", building_id)) + 1
	if bool(build.call("upgrade", building_id, next)):
		_set_hint("%s 升级：选一个词条" % _def_name(str(build.call("def_of", building_id))))
	else:
		_set_hint("升不了：诡石不够或已是满级")


func _on_refuel_building(building_id: String) -> void:
	var build: Object = game.call("service", Services.BUILD)
	if build != null and bool(build.call("refuel", building_id)):
		_set_hint("箭塔供能补满")
	else:
		_set_hint("诡石不够，补不了供能")


func _on_plant_building(building_id: String) -> void:
	var farm: Object = game.call("service", Services.FARM)
	if farm == null:
		return
	if bool(farm.call("plant", building_id)):
		_set_hint("种下作物，等它长大")
	else:
		_set_hint("种不了：没有空地或诡石不够")


func _on_harvest_building(building_id: String) -> void:
	var farm: Object = game.call("service", Services.FARM)
	if farm == null:
		return
	var result: Dictionary = farm.call("harvest", building_id)
	if result.is_empty():
		_set_hint("还没有成熟的作物")
	else:
		_set_hint("收获 +%.0f 诡石" % float(result.get("yield", 0.0)))


func _on_fertilize_building(building_id: String) -> void:
	var farm: Object = game.call("service", Services.FARM)
	if farm != null and bool(farm.call("fertilize", building_id)):
		_set_hint("尸体施肥，作物长得更快了")
	else:
		_set_hint("没有尸体，或这块地没有生长中的作物")


func _on_weather_changed(payload: Dictionary) -> void:
	var rain := str(payload.get("kind", "")) == "rain"
	_set_hint("今天是%s天，诡物%s" % [
		"雨" if rain else "晴", "更躁动，火也烧得更快" if rain else "安分些",
	])


func _on_crop_ready(payload: Dictionary) -> void:
	_set_hint("农田熟了：%s" % str(payload.get("cropId", "")))


func _on_crop_harvested(_payload: Dictionary) -> void:
	_refresh_building_labels()


func _on_remove_building(building_id: String) -> void:
	var build: Object = game.call("service", Services.BUILD)
	if build != null and bool(build.call("remove", building_id)):
		_set_hint("已拆除 %s" % building_id)
		_refresh_building_list()


## 只在建筑集合/等级/升级等待状态变化时重建列表。
func _refresh_building_list() -> void:
	if not hud.has("buildings_box"):
		return
	var build: Object = game.call("service", Services.BUILD)
	if build == null:
		return
	var ids: Array = build.call("ids")
	var pending: Dictionary = build.call("pending_perks")
	var sig := ""
	for id: Variant in ids:
		var bid := str(id)
		sig += "%s:%s:%d:%s," % [
			bid, str(build.call("def_of", bid)), int(build.call("level_of", bid)),
			"p" if pending.has(bid) else "-",
		]
	if sig == _buildings_signature:
		return
	_buildings_signature = sig
	var box: VBoxContainer = hud["buildings_box"]
	for child: Node in box.get_children():
		child.queue_free()
	building_rows.clear()
	for id: Variant in ids:
		var bid := str(id)
		var def_id := str(build.call("def_of", bid))
		var level := int(build.call("level_of", bid))
		var row := HBoxContainer.new()

		var label := Label.new()
		label.text = "%s Lv%d" % [_def_name(def_id), level]
		label.custom_minimum_size = Vector2(96, 0)
		row.add_child(label)

		if def_id == "arrow_tower":
			var fuel := Button.new()
			fuel.text = "供能"
			fuel.pressed.connect(func() -> void: _on_refuel_building(bid))
			row.add_child(fuel)
		elif def_id == "farm":
			var plant_btn := Button.new()
			plant_btn.text = "种植"
			plant_btn.pressed.connect(func() -> void: _on_plant_building(bid))
			row.add_child(plant_btn)
			var harvest_btn := Button.new()
			harvest_btn.text = "收获"
			harvest_btn.pressed.connect(func() -> void: _on_harvest_building(bid))
			row.add_child(harvest_btn)
			var fertilize_btn := Button.new()
			fertilize_btn.text = "施肥"
			fertilize_btn.pressed.connect(func() -> void: _on_fertilize_building(bid))
			row.add_child(fertilize_btn)

		var up := Button.new()
		var full := level >= _def_max_level(def_id)
		up.text = "满级" if full else "升级"
		up.disabled = full or pending.has(bid) or not bool(game.get("running"))
		up.pressed.connect(func() -> void: _on_upgrade_building(bid))
		row.add_child(up)

		var rm := Button.new()
		rm.text = "拆除"
		rm.pressed.connect(func() -> void: _on_remove_building(bid))
		row.add_child(rm)

		box.add_child(row)
		var entry: Dictionary = {
			"row": row, "label": label, "upgrade": up, "remove": rm,
			"defId": def_id, "level": level,
		}
		if def_id == "farm":
			entry["plant"] = row.get_child(1)
			entry["harvest"] = row.get_child(2)
			entry["fertilize"] = row.get_child(3)
		building_rows[bid] = entry
	_refresh_building_labels()


## 供能数字每帧跟着弹药变，但不重建按钮（避免吃掉点击）。
func _refresh_building_labels() -> void:
	var build: Object = game.call("service", Services.BUILD)
	if build == null:
		return
	for bid: String in building_rows.keys():
		var entry: Dictionary = building_rows[bid]
		var label: Label = entry["label"]
		var def_id := str(entry["defId"])
		var text := "%s Lv%d" % [_def_name(def_id), int(entry["level"])]
		if def_id == "arrow_tower":
			text += " 供能%d" % int(build.call("ammo_of", bid))
		elif def_id == "farm":
			var farm: Object = game.call("service", Services.FARM)
			if farm != null:
				text += " 熟%d" % int(farm.call("ready_count", bid))
		label.text = text


# ---------- 输入与按钮 ----------

func _is_move_key(code: int) -> bool:
	return (
		code == KEY_UP or code == KEY_DOWN or code == KEY_LEFT or code == KEY_RIGHT
		or code == KEY_W or code == KEY_A or code == KEY_S or code == KEY_D
	)


## 屏幕方向 → 世界方向：相机在 +Z 侧俯视，屏幕上方是 -Z。
func _keyboard_direction() -> Vector3:
	var x := 0.0
	var z := 0.0
	if _held_move_keys.has(KEY_LEFT) or _held_move_keys.has(KEY_A):
		x -= 1.0
	if _held_move_keys.has(KEY_RIGHT) or _held_move_keys.has(KEY_D):
		x += 1.0
	if _held_move_keys.has(KEY_UP) or _held_move_keys.has(KEY_W):
		z -= 1.0
	if _held_move_keys.has(KEY_DOWN) or _held_move_keys.has(KEY_S):
		z += 1.0
	return Vector3(x, 0.0, z).normalized()


## 每个物理步刷新一次目标点：按住就一直往前走，松开立刻停。
func _apply_keyboard_move() -> void:
	if not bool(game.get("running")):
		return
	var player: Object = game.call("service", Services.PLAYER)
	if player == null:
		return
	var dir := _keyboard_direction()
	if dir == Vector3.ZERO:
		if _keyboard_moving:
			player.call("stop")
			_keyboard_moving = false
		return
	var from: Vector3 = player.call("position")
	player.call("move_to", _clamp_to_map(from + dir * 2.5))
	_keyboard_moving = true


func _on_click_move(p: Vector3) -> void:
	var player: Object = game.call("service", Services.PLAYER)
	if player == null:
		return
	player.call("move_to", _clamp_to_map(p))


func _on_click_throw(p: Vector3) -> void:
	var player: Object = game.call("service", Services.PLAYER)
	if player == null:
		return
	var from: Vector3 = player.call("position")
	_throw_trap(from, _clamp_to_map(p))


func _on_add_wood() -> void:
	var vis: Object = game.call("service", Services.VISION)
	if vis == null:
		_set_hint("视野模块未装")
		return
	var added := float(vis.call("add_wood", 10.0))
	_set_hint("加木材 +%.0f，照明半径 %.1f 米" % [added, float(vis.call("light_radius"))])


func _save_service() -> Object:
	return game.call("service", Services.SAVEGAME)


func _on_save_game() -> void:
	var sg := _save_service()
	if sg == null:
		_set_hint("存档模块未装")
		return
	if bool(sg.call("save", "slot1")):
		_set_hint("已存档到槽位 1")
	else:
		_set_hint("存档失败")


func _on_load_game() -> void:
	var sg := _save_service()
	if sg == null:
		_set_hint("存档模块未装")
		return
	if bool(sg.call("load", "slot1")):
		_set_hint("读档成功，状态已恢复")
	else:
		_set_hint("没有存档或存档损坏")


## 失败界面「读档重来」：复用 _on_load_game 的读档逻辑，成功后收起结算层并恢复推进。
## _finish() 把 game.running 置了 false，load_state() 只还原模块状态不还原运行标志，
## 这里必须显式恢复，否则读档后画面停住。无存档时保持结算界面不动。
func _on_settlement_load() -> void:
	var sg := _save_service()
	if sg == null:
		_set_hint("存档模块未装")
		return
	if not bool(sg.call("has", "slot1")):
		_set_hint("没有槽位 1 存档可重来")
		return
	_on_load_game()  # 走现有读档逻辑：load_state + 提示
	var layer: CanvasLayer = settlement.get("layer") if not settlement.is_empty() else null
	if layer != null:
		layer.visible = false
	game.running = true
	_refresh_hud()
	_set_hint("读档重来：已回到槽位 1，本局继续")


func _on_delete_save() -> void:
	var sg := _save_service()
	if sg == null:
		_set_hint("存档模块未装")
		return
	if bool(sg.call("delete", "slot1")):
		_set_hint("存档已删除")
	else:
		_set_hint("没有可删除的存档")


func _on_add_fuel() -> void:
	var eco: Object = game.call("service", Services.ECONOMY)
	var fire: Object = game.call("service", Services.FIRE)
	if eco == null or fire == null:
		return
	if bool(eco.call("spend", 1.0)):
		fire.call("add_fuel", fire_id, 10.0)
		_set_hint("投入 1 诡石，燃料 +10")
	else:
		_set_hint("诡石不够了")


## 近战自卫：空格或按钮，打贴身最近的诡物。
func _on_player_attack() -> void:
	var player: Object = game.call("service", Services.PLAYER)
	if player == null:
		return
	if not bool(player.call("attack")):
		_set_hint("攻击落空（冷却中或附近没诡物）")
	else:
		# FX-ENG：命中后播一次性挥击动作 + 命中火花；动作播完自动回落 idle/walk。
		if actors != null:
			actors.play_player_action("attack", 0.35)
		# 玩家前方 attackRange 处估算命中点；朝向取表现节点的 +X 基向量。
		var pnode: Node3D = actors.player_node() if actors != null else null
		var dir := Vector3.RIGHT
		if pnode != null and is_instance_valid(pnode):
			dir = pnode.global_transform.basis.x.normalized()
		var cfg: Dictionary = get_node("/root/Data").call("cfg", "player")
		var reach := maxf(float(cfg.get("attackRange", 2.0)), 0.5)
		var hit_pos: Vector3 = (player.call("position") as Vector3) + dir * reach
		if fx_view != null:
			fx_view.spawn("fx_hit_spark", hit_pos + Vector3(0, 0.6, 0), 0.18)
		# FB-ENG：伤害飘字 + 目标闪白/击退/顿帧（纯表现，不改逻辑位置）。
		if feedback_view != null:
			var dmg := maxf(float(cfg.get("attackDamage", 8.0)), 0.0)
			if player.has_method("bonus_of"):
				dmg += float(player.call("bonus_of", "attackDamage"))
			# 无相机/视口时静默跳过投影，headless 不产生 SCRIPT ERROR。
			# 飘字锚点 hit_pos + (0,0.9,0)，与 fx_hit_spark 同点略高（美术规格 A.1）。
			if dmg > 0.0 and cam != null and is_instance_valid(cam) and get_viewport() != null:
				var screen_pos := cam.unproject_position(hit_pos + Vector3(0, 0.9, 0))
				feedback_view.on_attack_hit(dmg, screen_pos)
		if actors != null:
			actors.flash_hit_at(hit_pos, dir, maxf(reach * 0.6, 0.8))
		_set_hint("挥出一击")


## 玩家受击：血条数值走现有 _refresh_hud，这里只做瞬时闪色 + 复用 arrow_hit 音效。
## 边缘泛红 / 文字+图标双通道 / 屏幕震动由 FeedbackView 自行订阅 PLAYER_HURT 完成。
func _on_player_hurt(payload: Dictionary) -> void:
	var amount := float(payload.get("amount", 0.0))
	if amount <= 0.0:
		return
	var hp_label: Label = hud.get("hp") as Label
	if hp_label != null:
		hp_label.add_theme_color_override("font_color", UITheme.color("danger"))
		# B.3 数字弹：1.25→1.0（200ms），等宽/即时数值由 _refresh_hud 负责。
		hp_label.pivot_offset = hp_label.size * 0.5
		hp_label.scale = Vector2(1.25, 1.25)
		_hp_pulse_left = 0.2
	if _hurt_sfx_cd <= 0.0:
		var audio_svc: Object = game.call("service", Services.AUDIO)
		if audio_svc != null:
			# 缺口 G-3：无 player_hurt.wav，临时复用已登记的 arrow_hit.wav（−6dB 由音量滑条统一控制）。
			audio_svc.call("play_sfx", "arrow_hit")
		_hurt_sfx_cd = 0.15


## 玩家死亡：只驱动表现层倒地；逻辑层 gameover 订阅保持不变。
## 血雾由 FxView 自己订阅 PLAYER_DIED 生成，这里不重复。
func _on_player_died(payload: Dictionary) -> void:
	if actors != null:
		actors.on_player_died(payload)
	if feedback_view != null:
		feedback_view.clear()


## 修复损坏的诡火：fire 模块内部走 economy.spend 扣费，这里只反馈结果。
func _on_repair_fire() -> void:
	var fire: Object = game.call("service", Services.FIRE)
	if fire == null:
		return
	if not bool(fire.call("is_damaged", fire_id)):
		_set_hint("诡火没坏，不用修")
		return
	var cost := int(fire.call("repair_cost_of", fire_id))
	if not bool(fire.call("repair_fire", fire_id)):
		_set_hint("诡石不足，修复要 %d 诡石" % cost)
		return
	_set_hint("花 %d 诡石修复了诡火，重新亮起" % cost)


## 主动熄火：不花钱、不损坏，但会失去安全圈。诡物会暂时聚向旧火位置，
## 在地刺/箭塔射程里布好防线再重燃，是这个按钮的战术价值。
func _on_quench_fire() -> void:
	var fire: Object = game.call("service", Services.FIRE)
	if fire == null:
		return
	if not bool(fire.call("quench", fire_id)):
		_set_hint("这团火已经灭了，没法再熄")
		return
	_set_hint("已熄火诱敌：光圈消失，诡物正聚向旧火；布防后点“重燃”")


## 免费重燃：只对主动熄火有效；事故损坏的火仍必须花钱修。
func _on_relight_fire() -> void:
	var fire: Object = game.call("service", Services.FIRE)
	if fire == null:
		return
	if not bool(fire.call("relight", fire_id)):
		_set_hint("重燃失败：只有主动熄的火能免费重燃，损坏的要修")
		return
	_set_hint("诡火重新亮起，安全圈恢复")


## 坊市：买种子（农田与赠礼都要用）。
func _on_buy_seed() -> void:
	var market_svc: Object = game.call("service", Services.MARKET)
	if market_svc == null:
		return
	if bool(market_svc.call("buy", "mushroom_seed")):
		_set_hint("坊市买到猴头菇种子（声望 %d）" % int(market_svc.call("reputation")))
	else:
		_set_hint("买不了：钱不够或今天卖完了")


## 坊市：卖掉背包里第一件东西换诡石。
func _on_sell_item() -> void:
	var market_svc: Object = game.call("service", Services.MARKET)
	var items_svc: Object = game.call("service", Services.ITEMS)
	if market_svc == null or items_svc == null:
		return
	var inv: Array = items_svc.call("inventory")
	if inv.is_empty():
		_set_hint("背包是空的，卖不了")
		return
	var item_id := str((inv[0] as Dictionary).get("itemId", ""))
	if bool(market_svc.call("sell", item_id)):
		_set_hint("卖掉 %s，换回诡石" % item_id)
	else:
		_set_hint("这件东西卖不掉")


## 坊市鉴定师：揭示第一件物品品级。
func _on_appraise() -> void:
	var market_svc: Object = game.call("service", Services.MARKET)
	var items_svc: Object = game.call("service", Services.ITEMS)
	if market_svc == null or items_svc == null:
		return
	var inv: Array = items_svc.call("inventory")
	if inv.is_empty():
		_set_hint("背包是空的，鉴定不了")
		return
	var item_id := str((inv[0] as Dictionary).get("itemId", ""))
	var grade := str(market_svc.call("appraise", item_id))
	_set_hint(("鉴定 %s：%s 品级" % [item_id, grade]) if not grade.is_empty() else "诡石不够，鉴定要 1 诡石")


## 站点 NPC：给瘸猴送猴头菇种子，攒好感才能招募。
func _on_gift_npc() -> void:
	var npc_svc: Object = game.call("service", Services.NPC)
	var items_svc: Object = game.call("service", Services.ITEMS)
	if npc_svc == null or items_svc == null:
		return
	if bool(npc_svc.call("gift", "hou", "mushroom_seed")):
		_set_hint("瘸猴收下种子，好感 %d" % int(npc_svc.call("affinity_of", "hou")))
	else:
		_set_hint("没有猴头菇种子，瘸猴不搭理你")


func _on_recruit_npc() -> void:
	var npc_svc: Object = game.call("service", Services.NPC)
	if npc_svc == null:
		return
	if bool(npc_svc.call("recruit", "hou")):
		_set_hint("瘸猴入队：击杀额外获得诡石")
	else:
		_set_hint("好感不够（需要 3），先送种子")


## 祭塔：把尸体换成诡石 / 异宝 / 蓝图。
func _on_sacrifice() -> void:
	var ritual_svc: Object = game.call("service", Services.RITUAL)
	if ritual_svc == null:
		return
	var reward: Dictionary = ritual_svc.call("sacrifice")
	if reward.is_empty():
		_set_hint("没有尸体可献祭，先去杀诡物")
		return
	_set_hint("献祭得到 %s ×%d" % [
		str(reward.get("reward", "东西")), int(reward.get("amount", 1)),
	])


## 任务节点：完成后手动领奖，链式开启下一节点。
func _on_claim_quest() -> void:
	var quest_svc: Object = game.call("service", Services.QUEST)
	if quest_svc == null:
		return
	var active: Array = quest_svc.call("active")
	if active.is_empty():
		_set_hint("没有待办任务")
		return
	var id := str((active[0] as Dictionary).get("id", ""))
	if bool(quest_svc.call("claim", id)):
		_set_hint("任务完成，奖励已入账")
	else:
		_set_hint("任务还没完成，继续推进")


## 多站点：按配置顺序轮换到下一个站点；钱够且冷却结束才走。
func _on_travel_next() -> void:
	var sites_svc: Object = game.call("service", Services.SITES)
	if sites_svc == null:
		return
	var list: Array = sites_svc.call("sites")
	if list.is_empty():
		return
	var current_id := str(sites_svc.call("current"))
	var start := 0
	for i: int in range(list.size()):
		if str((list[i] as Dictionary).get("id", "")) == current_id:
			start = i + 1
			break
	for step: int in range(1, list.size() + 1):
		var def: Dictionary = list[(start + step - 1) % list.size()]
		if bool(sites_svc.call("travel_to", str(def.get("id", "")))):
			return
	_set_hint("去不了：旅行冷却中或诡石不够")


## 修行：把诡石换成永久攻击力；成功提示由事件统一给。
func _on_cultivate() -> void:
	var prog: Object = game.call("service", Services.PROGRESSION)
	if prog == null:
		return
	if int(prog.call("level_of", "attackDamage")) >= int(prog.call("max_level_of", "attackDamage")):
		_set_hint("攻击修行已满级")
		return
	if not bool(prog.call("cultivate", "attackDamage")):
		_set_hint("诡石不够，修不了")


## 守夜人向后看：用 20 点 HP 上限换未来两夜诡潮构成。
func _on_look_back() -> void:
	var prog: Object = game.call("service", Services.PROGRESSION)
	if prog == null or int(prog.call("uses_left")) <= 0:
		_set_hint("向后看次数用完了")
		return
	var preview: Array = prog.call("look_back")
	if preview.is_empty():
		_set_hint("向后看失败：诡潮情报不可用，寿命没扣")


## 学职能：夜行者给视野加成，后续可继续学炼丹师/炼器师。
func _on_learn_role() -> void:
	var prog: Object = game.call("service", Services.PROGRESSION)
	if prog == null:
		return
	if bool(prog.call("has_role", "nightwalker")):
		_set_hint("已经学会夜行者了")
		return
	if not bool(prog.call("learn_role", "nightwalker")):
		_set_hint("诡石不够，学不了夜行者")


## 契约 1.12：花自由属性点投体质（HP 上限 +2/点，职业成长倍率另算）。
func _on_allocate_attr() -> void:
	var growth: Object = game.call("service", Services.GROWTH)
	if growth == null:
		return
	if not bool(growth.call("allocate", "player", "vit")):
		_set_hint("没有可用属性点：先升级")
		return
	_set_hint("体质 +%d，生命上限提高" % int(growth.call("attr_of", "player", "vit")))


## 冥想：花体力换理智（当前饱食/体力系统尚未接入，直接用新心智服务恢复）。
func _on_meditate() -> void:
	var mind: Object = game.call("service", Services.MIND)
	if mind == null:
		return
	if not bool(mind.call("restore_san", "player", 15.0, "meditate")):
		_set_hint("理智已满，无需冥想")


## 法则：火亲和满 100 且境界有容量时，扣 15 理智领悟燃烧第一序列。
func _on_unlock_law() -> void:
	var power: Object = game.call("service", Services.POWER)
	if power == null:
		return
	if not bool(power.call("unlock_law", "player", "burning")):
		_set_hint("法则条件不足：需要火亲和 100、法则容量与 15 理智")


## 家族上缴：到期那天才能缴，漏缴会掉声望。
func _on_pay_tribute() -> void:
	var faction_svc: Object = game.call("service", Services.FACTION)
	if faction_svc == null:
		return
	if not bool(faction_svc.call("tribute_due")):
		_set_hint("还没到上缴的日子")
		return
	if not bool(faction_svc.call("pay_tribute")):
		_set_hint("诡石不够，缴不上；监军记了一笔")
		faction_svc.call("witness", "neglect")


## 商会情报：花诡石看未来两夜诡潮；成功提示由事件统一给。
func _on_buy_intel() -> void:
	var faction_svc: Object = game.call("service", Services.FACTION)
	if faction_svc == null:
		return
	var preview: Array = faction_svc.call("buy_intel")
	if preview.is_empty():
		_set_hint("买不到情报：钱不够或没有诡潮消息")


## 悬赏：领掉第一项已达标且没领过的。
func _on_claim_bounty() -> void:
	var faction_svc: Object = game.call("service", Services.FACTION)
	if faction_svc == null:
		return
	var kind := _claimable_bounty(faction_svc)
	if kind.is_empty():
		_set_hint("悬赏还没达标")
		return
	if not bool(faction_svc.call("claim_bounty", kind)):
		_set_hint("这项悬赏领不了")


## 免费换新捕兽夹：只在 idle 时能换（用完的夹子本来就会自动换，这里给玩家主动权）
func _on_replace_trap() -> void:
	var eco: Object = game.call("service", Services.ECONOMY)
	if eco == null or str(eco.call("state")) != "idle":
		_set_hint("先收好当前夹子再换新")
		return
	eco.call("replace")
	_set_hint("换好了新夹子（免费）")


## 按钮抛夹：从角色位置朝"远离诡火"的方向抛到圈外。
func _on_throw_trap() -> void:
	var player: Object = game.call("service", Services.PLAYER)
	var fire: Object = game.call("service", Services.FIRE)
	if player == null or fire == null:
		return
	var from: Vector3 = player.call("position")
	var center: Vector3 = fire.call("pos_of", fire_id)
	var radius := float(fire.call("radius_of", fire_id))
	var offset := Vector3(from.x - center.x, 0.0, from.z - center.z)
	var d := offset.length()
	var out := Vector3(1, 0, 0)
	if d > 0.01:
		out = offset / d
	# 抛到刚好出圈（留 1 米余量），受最大抛掷距离 8 米限制
	var need := radius + 1.0 - d
	var dist := clampf(need, 1.0, 8.0)
	_throw_trap(from, from + out * dist)


func _throw_trap(from: Vector3, to: Vector3) -> void:
	var eco: Object = game.call("service", Services.ECONOMY)
	if eco == null:
		return
	var ok := bool(eco.call("throw_trap", from, to))
	if ok:
		_set_hint("夹子抛出去了，等咬钩")
	else:
		_set_hint("抛不了：人要在光圈内、落点在圈外、距离 1~8 米")


func _on_reel() -> void:
	var eco: Object = game.call("service", Services.ECONOMY)
	if eco != null and bool(eco.call("reel")):
		_set_hint("往回拉……")


func _on_finish() -> void:
	var eco: Object = game.call("service", Services.ECONOMY)
	if eco != null and not bool(eco.call("finish")):
		_set_hint("还没拉回手边，补不了刀")


## 库存第一件：装备就装上，消耗品就使用，材料/蓝图只提示。
func _on_use_item() -> void:
	var items: Object = game.call("service", Services.ITEMS)
	if items == null:
		return
	var inv: Array = items.call("inventory")
	if inv.is_empty():
		_set_hint("背包是空的")
		return
	var item_id := str((inv[0] as Dictionary).get("itemId", ""))
	var def: Dictionary = items.call("def_of", item_id)
	var kind := str(def.get("kind", ""))
	var ok := false
	if kind == "equipment":
		ok = bool(items.call("equip", item_id))
		_set_hint(("已装备 %s" % item_id) if ok else "这件装备已在身上")
	elif kind == "consumable":
		ok = bool(items.call("use", item_id))
		_set_hint(("已使用 %s" % item_id) if ok else "用不了")
	else:
		_set_hint("%s 是%s，暂不能直接使用" % [item_id, kind])
