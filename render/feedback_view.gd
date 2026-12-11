class_name FeedbackView
extends CanvasLayer
## 攻击/受击反馈表现层（FB-ENG）。
##
## 只订阅事件、只生成短生命周期 UI 节点，绝不写回游戏数据。
## 屏幕震动只暴露偏移量，由主场景叠加到相机；逻辑 tick 与 Engine.time_scale 不受影响。
## headless / 无视口：本层不读视口，投影由主场景判空后调用，缺相机就静默跳过。

## 同时存在的伤害飘字硬上限（FEEDBACK-VISUAL-SPEC A.1：≤6，独立于 fx_view 的 24）。
const MAX_FLOATERS := 6
## 飘字存活时长 / 暴击时长（秒）。
const FLOAT_TTL := 0.65
const FLOAT_CRIT_TTL := 0.8
## 飘字每秒上浮像素。
const FLOAT_RISE := 42.0
## 受击边缘泛红：50ms 冲峰 + 350ms 回落。
const HURT_FLASH_TTL := 0.4
const HURT_FLASH_UP := 0.05
## 全屏闪白 60ms（禁纯白爆闪）。
const WHITE_FLASH_TTL := 0.06
## 边缘带占屏比例（每边 15%，中心 70% 全透明，RC-5）。
const VIGNETTE_FRACTION := 0.15
## 相机震动：18Hz 阻尼正弦、XZ 平面、250ms、指数衰减。
const SHAKE_TTL := 0.25
const SHAKE_AMP := 0.25
const SHAKE_HEAVY_AMP := 0.45
const SHAKE_FREQ := 18.0
const SHAKE_DECAY := 0.12
const SHAKE_COOLDOWN := 0.12
const TAU := 6.28318530718

var _bus: Node = null
var _overlay: Control = null
var _vignette: Array[ColorRect] = []
var _white_flash: ColorRect = null
var _hurt_icon: Label = null
var _hurt_text: Label = null
var _floater_root: Control = null
## 飘字节点 -> { left, life, color }
var _floaters: Dictionary = {}
var _float_seq: int = 0

var _hurt_left: float = 0.0
var _hurt_alpha: float = 0.0
var _white_left: float = 0.0
var _shake_left: float = 0.0
var _shake_amp: float = 0.0
var _shake_phase: float = 0.0
var _shake_cd: float = 0.0
var _last_hp: float = 0.0
var _time: float = 0.0
## 自检计数。
var _hurt_count: int = 0
var _float_spawned: int = 0
## 最近一次资源飘字（自检用，供 QA 核对文案数值 == reward）。
var _last_resource_text: String = ""
var _last_resource_size: int = 0
var _last_resource_color: Color = Color(0, 0, 0, 0)

## 画质档位参数（FEEDBACK-VISUAL-SPEC §6）：low 降强度/时长/并发，文字与图标不降。
var _quality: String = "high"
var _max_floaters: int = MAX_FLOATERS
var _dmg_size: int = UITheme.DMG_SIZE
var _dmg_crit_size: int = UITheme.DMG_CRIT_SIZE
## IA-05~08 资源飘字：暖金色、字号/时长随档位降级（low 硬门）。
var _res_size: int = UITheme.DMG_SIZE
var _res_ttl: float = FLOAT_TTL
var _shake_scale: float = 1.0
var _shake_ttl: float = SHAKE_TTL
var _vignette_cap: float = UITheme.VIGNETTE_ALPHA_MAX
var _white_alpha: float = UITheme.HURT_FLASH_ALPHA


## 由主场景在 setup 与 QUALITY_CHANGED 回调中调用；无设置面板也能按档降级。
func set_quality(lv: String) -> void:
	_quality = lv
	match lv:
		"low":
			_max_floaters = 3
			_dmg_size = 16
			_dmg_crit_size = 18
			_res_size = 16 # §7：low 只缩字号，文字/符号/色相不降
			_res_ttl = FLOAT_TTL
			_shake_scale = 0.4
			_shake_ttl = 0.12
			_vignette_cap = 0.25
			_white_alpha = 0.0
		"medium":
			_max_floaters = 4
			_dmg_size = UITheme.DMG_SIZE
			_dmg_crit_size = UITheme.DMG_CRIT_SIZE
			_res_size = UITheme.DMG_SIZE
			_res_ttl = FLOAT_TTL
			_shake_scale = 0.72
			_shake_ttl = 0.18
			_vignette_cap = 0.4
			_white_alpha = 0.16
		_:
			_max_floaters = MAX_FLOATERS
			_dmg_size = UITheme.DMG_SIZE
			_dmg_crit_size = UITheme.DMG_CRIT_SIZE
			_res_size = UITheme.DMG_SIZE
			_res_ttl = FLOAT_TTL
			_shake_scale = 1.0
			_shake_ttl = SHAKE_TTL
			_vignette_cap = UITheme.VIGNETTE_ALPHA_MAX
			_white_alpha = UITheme.HURT_FLASH_ALPHA


## 注入总线并订阅事件。Bus.reset() 后重开由主场景再调一次即可。
func setup(bus: Node) -> void:
	if bus == null:
		return
	_bus = bus
	_bus.call("on", Events.PLAYER_HURT, _on_player_hurt)
	_bus.call("on", Events.PLAYER_DIED, _on_player_died)


## 惰性创建覆盖层。Control / ColorRect 的锚点属性不依赖视口，headless 可安全构建。
func _ensure_ui() -> void:
	if _overlay != null and is_instance_valid(_overlay):
		return
	var overlay := Control.new()
	overlay.name = "FeedbackOverlay"
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(overlay)
	_overlay = overlay

	_vignette.clear()
	for i in 4:
		var r := ColorRect.new()
		r.name = "HurtVignette_%d" % i
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var c: Color = UITheme.color("danger")
		c.a = 0.0
		r.color = c
		_layout_vignette_rect(r, i)
		overlay.add_child(r)
		_vignette.append(r)

	# 全屏暖金闪白：alpha 0.22 / 60ms，禁纯白爆闪（RC-6）。
	_white_flash = ColorRect.new()
	_white_flash.name = "HurtWhiteFlash"
	_white_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_white_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	var wc: Color = UITheme.color("highlight")
	wc.a = 0.0
	_white_flash.color = wc
	_white_flash.visible = false
	overlay.add_child(_white_flash)

	# 可访问性双通道：ASCII "[!]" 图标（形状通道，避免 ⚠ 字形缺失）+ 中文文字（语义通道），
	# 即使色觉受限也能靠形状与文字识别受击，绝不只靠泛红。
	_hurt_icon = UITheme.label("[!]", UITheme.TITLE_SIZE + 8, "white")
	_hurt_icon.name = "HurtIcon"
	_hurt_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hurt_icon.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_hurt_icon.offset_left = -132.0
	_hurt_icon.offset_top = -132.0
	_hurt_icon.offset_right = -64.0
	_hurt_icon.offset_bottom = -96.0
	_hurt_icon.visible = false
	overlay.add_child(_hurt_icon)

	_hurt_text = UITheme.label("", UITheme.BODY_SIZE, "danger")
	_hurt_text.name = "HurtText"
	_hurt_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hurt_text.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_hurt_text.offset_left = -64.0
	_hurt_text.offset_top = -132.0
	_hurt_text.offset_right = 176.0
	_hurt_text.offset_bottom = -96.0
	_hurt_text.visible = false
	overlay.add_child(_hurt_text)

	var float_root := Control.new()
	float_root.name = "Floaters"
	float_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	float_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.add_child(float_root)
	_floater_root = float_root


func _layout_vignette_rect(r: ColorRect, i: int) -> void:
	# 用锚点比例而不是固定像素：任意分辨率下都只染外圈 15%，中心 70% 全透明。
	var inner := 1.0 - VIGNETTE_FRACTION
	match i:
		0: # 上
			r.anchor_left = 0.0
			r.anchor_right = 1.0
			r.anchor_top = 0.0
			r.anchor_bottom = VIGNETTE_FRACTION
		1: # 下
			r.anchor_left = 0.0
			r.anchor_right = 1.0
			r.anchor_top = inner
			r.anchor_bottom = 1.0
		2: # 左
			r.anchor_left = 0.0
			r.anchor_right = VIGNETTE_FRACTION
			r.anchor_top = 0.0
			r.anchor_bottom = 1.0
		3: # 右
			r.anchor_left = inner
			r.anchor_right = 1.0
			r.anchor_top = 0.0
			r.anchor_bottom = 1.0
	r.offset_left = 0.0
	r.offset_right = 0.0
	r.offset_top = 0.0
	r.offset_bottom = 0.0


## 生成一个伤害飘字。screen_pos 由主场景在相机/视口可用时投影得到。
## amount <= 0 或超出上限时静默返回 null。
func spawn_damage_text(amount: float, screen_pos: Vector2,
		crit: bool = false) -> Label:
	if amount <= 0.0:
		return null
	_ensure_ui()
	if _floater_root == null or not is_instance_valid(_floater_root):
		return null
	if _floaters.size() >= _max_floaters:
		_drop_oldest_floater()
	# RC-3：我方命中数字用暖金 highlight，禁红；暴击才用 gold + "!" 形状通道。
	var key := "gold" if crit else "highlight"
	var size: int = _dmg_crit_size if crit else _dmg_size
	var life: float = FLOAT_CRIT_TTL if crit else FLOAT_TTL
	var base: Color = UITheme.color(key)
	var label := UITheme.label("%d%s" % [int(round(amount)), "!" if crit else ""], size, key)
	label.name = "Floater_%d" % int(round(amount))
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# 固定错落（不用随机数），保证 headless 测试可复现。
	label.position = screen_pos + Vector2(float(_float_seq % 3) * 6.0 - 6.0, 0.0)
	_floater_root.add_child(label)
	_floaters[label] = {"left": life, "life": life, "color": base}
	_float_seq += 1
	_float_spawned += 1
	return label


## IA-05~08：资源采集飘字。与伤害字共用同一个飘字池/上限/TTL 推进，
## 但只用暖金语义色（highlight/gold），禁 danger 红与 rare 蓝。
## text 由 HarvestFxView.reward_text 从 perform 回执生成，本函数不拼数值。
func spawn_resource_text(text: String, screen_pos: Vector2,
		color_key: String = "highlight") -> Label:
	if text.is_empty():
		return null
	_ensure_ui()
	if _floater_root == null or not is_instance_valid(_floater_root):
		return null
	if _floaters.size() >= _max_floaters:
		_drop_oldest_floater()
	var key := color_key if color_key == "gold" else "highlight"
	var base: Color = UITheme.color(key)
	var label := UITheme.label(text, _res_size, key)
	label.name = "ResourceFloater_%d" % _float_seq
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.position = screen_pos + Vector2(float(_float_seq % 3) * 6.0 - 6.0, 0.0)
	_floater_root.add_child(label)
	_floaters[label] = {"left": _res_ttl, "life": _res_ttl, "color": base}
	_float_seq += 1
	_float_spawned += 1
	_last_resource_text = text
	_last_resource_size = _res_size
	_last_resource_color = base
	return label


## 攻击命中分支的唯一入口（main.gd 仅在 player.attack() 成功时调用）。
## amount<=0 视为无效命中，静默不生成——供 QA AC-1 的负向断言证伪。
func on_attack_hit(amount: float, screen_pos: Vector2, crit: bool = false) -> Label:
	return spawn_damage_text(amount, screen_pos, crit)


# ---------- 事件 -> 反馈 ----------

func _on_player_hurt(p: Dictionary) -> void:
	var amount := float(p.get("amount", 0.0))
	if amount <= 0.0:
		return
	_hurt_count += 1
	_last_hp = float(p.get("hp", 0.0))
	_ensure_ui()
	# 泛红峰值按伤害占比映射：0.18 + clamp(amount/maxHp, 0.05, 0.35)。
	var max_hp := maxf(float(p.get("maxHp", 1.0)), 0.01)
	var ratio := clampf(amount / max_hp, 0.05, 0.35)
	_hurt_alpha = clampf(UITheme.VIGNETTE_ALPHA_MIN + ratio,
		UITheme.VIGNETTE_ALPHA_MIN, _vignette_cap)
	_hurt_left = HURT_FLASH_TTL
	# low 档闪白关闭（文字/图标/泛红保留，可访问性不降）。
	if _white_alpha > 0.0:
		_white_left = WHITE_FLASH_TTL
		if _white_flash != null and is_instance_valid(_white_flash):
			_white_flash.visible = true
	if _hurt_icon != null and is_instance_valid(_hurt_icon):
		_hurt_icon.visible = true
	if _hurt_text != null and is_instance_valid(_hurt_text):
		_hurt_text.text = "受击 -%d" % int(round(amount))
		_hurt_text.visible = true
	_apply_vignette(1.0)
	_apply_white_flash(1.0)
	# 震动：max 不累加 + 120ms 冷却；重击 amount>=20% maxHp 用 0.45m。
	if _shake_cd <= 0.0:
		var amp := SHAKE_HEAVY_AMP if amount >= max_hp * 0.2 else SHAKE_AMP
		if _shake_left <= 0.0 or amp >= _shake_amp:
			_shake_amp = amp * _shake_scale
			_shake_left = _shake_ttl
			# 相位由计数推导，固定方向、可复现（不用随机数）。
			_shake_phase = fmod(float(_hurt_count) * 2.39996, TAU)
			_shake_cd = SHAKE_COOLDOWN


func _on_player_died(_p: Dictionary) -> void:
	# 死亡时清掉所有短期反馈，避免结算面板叠上一层残影。
	clear()


# ---------- 每帧推进 ----------

## 返回本帧相机是否需要重算（震动刚开始/进行中/刚结束）。
func tick(delta: float) -> bool:
	var was_shaking := _shake_left > 0.0
	if delta <= 0.0:
		return was_shaking
	_time += delta
	if _shake_cd > 0.0:
		_shake_cd = maxf(0.0, _shake_cd - delta)
	if _hurt_left > 0.0:
		_hurt_left = maxf(0.0, _hurt_left - delta)
		# 50ms 线性冲峰 + 350ms 线性回落。
		var elapsed := HURT_FLASH_TTL - _hurt_left
		var k := elapsed / HURT_FLASH_UP if elapsed < HURT_FLASH_UP \
			else _hurt_left / (HURT_FLASH_TTL - HURT_FLASH_UP)
		_apply_vignette(clampf(k, 0.0, 1.0))
		if _hurt_left <= 0.0:
			_hide_hurt()
	if _white_left > 0.0:
		_white_left = maxf(0.0, _white_left - delta)
		_apply_white_flash(_white_left / WHITE_FLASH_TTL)
		if _white_left <= 0.0:
			_apply_white_flash(0.0)
			if _white_flash != null and is_instance_valid(_white_flash):
				_white_flash.visible = false
	if _shake_left > 0.0:
		_shake_left = maxf(0.0, _shake_left - delta)
	for label: Variant in _floaters.keys().duplicate():
		var e: Variant = _floaters.get(label, null)
		if e == null:
			continue
		if not is_instance_valid(label):
			_floaters.erase(label)
			continue
		var left := float(e["left"]) - delta
		if left <= 0.0:
			_drop_floater(label as Label)
			continue
		e["left"] = left
		var l := label as Label
		l.position.y -= FLOAT_RISE * delta
		var c: Color = e["color"]
		c.a = clampf(left / maxf(float(e["life"]), 0.001), 0.0, 1.0)
		l.add_theme_color_override("font_color", c)
	return was_shaking


func _apply_vignette(k: float) -> void:
	for r: ColorRect in _vignette:
		if r == null or not is_instance_valid(r):
			continue
		var c: Color = UITheme.color("danger")
		c.a = clampf(k, 0.0, 1.0) * _hurt_alpha
		r.color = c


func _apply_white_flash(k: float) -> void:
	if _white_flash == null or not is_instance_valid(_white_flash):
		return
	var c: Color = UITheme.color("highlight")
	c.a = clampf(k, 0.0, 1.0) * _white_alpha
	_white_flash.color = c


func _hide_hurt() -> void:
	_apply_vignette(0.0)
	if _hurt_icon != null and is_instance_valid(_hurt_icon):
		_hurt_icon.visible = false
	if _hurt_text != null and is_instance_valid(_hurt_text):
		_hurt_text.visible = false


## 相机震动偏移；未震动时严格返回零向量，主场景可无条件叠加。
## 只做 XZ 阻尼正弦（无滚转/无 Y），18Hz、exp(-t/0.12) 衰减，250ms 归零。
func shake_offset() -> Vector3:
	if _shake_left <= 0.0:
		return Vector3.ZERO
	var t := _shake_ttl - _shake_left
	var env := exp(-t / SHAKE_DECAY)
	var tail := clampf(_shake_left / maxf(_shake_ttl, 0.001), 0.0, 1.0)
	var phase := t * TAU * SHAKE_FREQ + _shake_phase
	return Vector3(
		sin(phase) * _shake_amp,
		0.0,
		cos(phase) * _shake_amp * 0.6
	) * (env * tail)


func clear() -> void:
	for label: Variant in _floaters.keys().duplicate():
		_drop_floater(label as Label)
	_floaters.clear()
	_hurt_left = 0.0
	_hurt_alpha = 0.0
	_white_left = 0.0
	_shake_left = 0.0
	_shake_amp = 0.0
	_shake_cd = 0.0
	_apply_white_flash(0.0)
	if _white_flash != null and is_instance_valid(_white_flash):
		_white_flash.visible = false
	_hide_hurt()


func _drop_floater(label: Label) -> void:
	if label == null:
		return
	_floaters.erase(label)
	if is_instance_valid(label):
		(label as Node).queue_free()


func _drop_oldest_floater() -> void:
	for key: Variant in _floaters.keys():
		_drop_floater(key as Label)
		return


# ---------- 自检 API ----------

func float_text_count() -> int:
	return _floaters.size()


func hurt_event_count() -> int:
	return _hurt_count


func float_spawned_count() -> int:
	return _float_spawned


## 当前所有飘字文案（自检用，QA 核对资源飘字数值 == reward）。
func floater_texts() -> Array[String]:
	var out: Array[String] = []
	for key: Variant in _floaters.keys():
		if key != null and is_instance_valid(key):
			out.append((key as Label).text)
	return out


func last_resource_text() -> String:
	return _last_resource_text


func last_resource_size() -> int:
	return _last_resource_size


func last_resource_color() -> Color:
	return _last_resource_color


func hurt_flash_left() -> float:
	return _hurt_left


func shake_active() -> bool:
	return _shake_left > 0.0


## 泛红当前 alpha（QA AC-2 可观测通道）。
func vignette_alpha() -> float:
	if _vignette.is_empty() or not is_instance_valid(_vignette[0]):
		return 0.0
	return (_vignette[0] as ColorRect).color.a


## 闪白当前 alpha（QA AC-2 可观测通道）。
func white_flash_alpha() -> float:
	if _white_flash == null or not is_instance_valid(_white_flash):
		return 0.0
	return (_white_flash as ColorRect).color.a


func hurt_icon_visible() -> bool:
	return _hurt_icon != null and is_instance_valid(_hurt_icon) and _hurt_icon.visible


func hurt_text_visible() -> bool:
	return _hurt_text != null and is_instance_valid(_hurt_text) and _hurt_text.visible


func hurt_text() -> String:
	return _hurt_text.text if _hurt_text != null and is_instance_valid(_hurt_text) else ""


## 最近一次 PLAYER_HURT 的 hp 载荷（血条同步可观测）。
func last_hp() -> float:
	return _last_hp


func quality_level() -> String:
	return _quality


func max_floaters() -> int:
	return _max_floaters
