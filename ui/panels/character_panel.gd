class_name CharacterPanel
extends UIPanelBase
## 人物面板（UI-20~29）。
##
## UI-20 五属性 + 派生值 + 状态量（基础 + 加成 = 最终）
## UI-21 自由加点
## UI-22 HP / 理智 / 饱食 / 体力 四条状态量
## UI-23 理智指示器（阈值变色）
## UI-24 升级提示（监听 level.up，不强制分配）
## UI-25 经验与等级显示
## UI-26 职业分页
## UI-27 元素分页
## UI-28 法则分页
## UI-29 社交分页

const ATTR_NAMES := {"vit": "体质", "str": "力量", "agi": "敏捷", "per": "感知", "spi": "精神"}
const TABS := ["属性", "职业", "元素", "法则", "社交"]
const BAR_KEYS := ["maxHp", "maxSanity", "satiety", "stamina"]

var _tab: int = 0
var _tab_buttons: Array[Button] = []
var _body: VBoxContainer
var _level_label: Label
var _exp_label: Label
var _points_label: Label
## 升级路线视图（只读数据 + 研习入口），不替代现有五分页。
var _route_box: VBoxContainer
var _route_position_label: Label
var _route_next_label: Label
var _route_stage_label: Label
var _route_realm_bar: ProgressBar
var _route_total_bar: ProgressBar
var _route_study_label: Label
var _study_button: Button
var _route_points_label: Label
var _bars_box: VBoxContainer
var _notice_label: Label


func _build_content(vbox: VBoxContainer) -> void:
	_level_label = UITheme.label("等级：-", UITheme.BODY_SIZE, "gold")
	vbox.add_child(_level_label)
	_exp_label = UITheme.label("经验：-", UITheme.NOTE_SIZE, "muted")
	vbox.add_child(_exp_label)
	_points_label = UITheme.label("未分配点数：-", UITheme.NOTE_SIZE, "positive")
	vbox.add_child(_points_label)

	_route_box = VBoxContainer.new()
	vbox.add_child(_route_box)
	_route_position_label = UITheme.label("升级路线：-", UITheme.BODY_SIZE, "gold")
	_route_box.add_child(_route_position_label)
	_route_next_label = UITheme.label("下一境界：-", UITheme.NOTE_SIZE, "highlight")
	_route_box.add_child(_route_next_label)
	_route_stage_label = UITheme.label("阶段目标：-", UITheme.NOTE_SIZE, "muted")
	_route_stage_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_route_box.add_child(_route_stage_label)
	_route_realm_bar = _route_add_bar("境界内进度", "gold")
	_route_total_bar = _route_add_bar("总路线进度", "highlight")
	_route_study_label = UITheme.label("今日研习：-", UITheme.NOTE_SIZE, "muted")
	_route_box.add_child(_route_study_label)
	_study_button = UITheme.button("研习", _on_daily_study)
	_study_button.custom_minimum_size = Vector2(240, 32)
	_route_box.add_child(_study_button)
	_route_points_label = UITheme.label("未分配：-", UITheme.NOTE_SIZE, "positive")
	_route_box.add_child(_route_points_label)

	_bars_box = VBoxContainer.new()
	vbox.add_child(_bars_box)

	var tabs := HBoxContainer.new()
	vbox.add_child(tabs)
	for i: int in range(TABS.size()):
		var tab_name: String = str(TABS[i])
		var btn := UITheme.button(tab_name, func() -> void: _select_tab(i))
		btn.custom_minimum_size = Vector2(64, 32)
		_tab_buttons.append(btn)
		tabs.add_child(btn)

	_body = VBoxContainer.new()
	_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(_body)

	_notice_label = UITheme.label("", UITheme.NOTE_SIZE, "muted")
	_notice_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_notice_label)


func _select_tab(index: int) -> void:
	_tab = index
	refresh()


func _clear(node: Node) -> void:
	for child: Node in node.get_children():
		child.queue_free()


func _on_refresh() -> void:
	var growth: Object = service(Services.GROWTH)
	if growth == null:
		return
	var lv := int(growth.call("level_of", "player"))
	var need := float(growth.call("exp_needed", lv))
	_level_label.text = "Lv.%d  %s" % [lv, str(growth.call("realm_of", "player"))]
	_exp_label.text = "经验：%.0f / %.0f" % [float(growth.call("exp_of", "player")), need]
	_points_label.text = "未分配点数：%d（属性）/ %d（技能）" % [
		int(growth.call("points_left", "player")), int(growth.call("skill_points_left", "player")),
	]

	_refresh_route(growth)
	_refresh_bars(growth)
	for i: int in range(_tab_buttons.size()):
		_tab_buttons[i].modulate = UITheme.color("highlight") if i == _tab else UITheme.color("text")

	_clear(_body)
	match _tab:
		0: _build_attrs_tab(growth)
		1: _build_class_tab(growth)
		2: _build_elements_tab()
		3: _build_laws_tab()
		4: _build_social_tab(growth)


## 路线视图：只消费 GrowthModule.route_view_data()，UI 不另算数值与文案。
func _refresh_route(growth: Object) -> void:
	var view: Dictionary = growth.call("route_view_data", "player")
	_route_position_label.text = str(view.get("position_text", ""))
	_route_next_label.text = str(view.get("next_text", ""))
	_route_stage_label.text = str(view.get("stage_line", ""))
	_route_realm_bar.value = float(view.get("realm_progress", 0.0))
	_route_total_bar.value = float(view.get("route_progress", 0.0))
	_route_study_label.text = str(view.get("study_text", ""))
	_study_button.text = str(view.get("study_button_text", ""))
	_study_button.disabled = not bool(view.get("study_enabled", false))
	_study_button.visible = bool(view.get("study_visible", true))
	_route_points_label.text = str(view.get("points_text", ""))


func _on_daily_study() -> void:
	var growth: Object = service(Services.GROWTH)
	if growth == null:
		return
	var ok := bool(growth.call("daily_study", "player"))
	set_hint("每日研习：%s" % ("成功" if ok else "失败（已研习 / 诡石不足 / 已满级）"))
	refresh()


func _refresh_bars(growth: Object) -> void:
	_clear(_bars_box)
	var mind: Object = service(Services.MIND)
	var player: Object = service(Services.PLAYER)
	var pop: Object = service(Services.POPULATION)
	var max_hp := float(growth.call("derived_of", "player", "maxHp"))
	var max_san := float(growth.call("derived_of", "player", "maxSanity"))
	var hp := max_hp
	var san := max_san
	if player != null:
		hp = clampf(float(player.call("hp")), 0.0, max_hp)
	if mind != null:
		san = clampf(float(mind.call("san", "player")), 0.0, max_san)
	var satiety := 100.0
	if pop != null:
		satiety = clampf(float(pop.call("satiety", "player")), 0.0, 100.0)
	# 体力无独立服务字段：用饱食度近似展示，避免显示假数值
	var stamina := satiety

	_add_bar("生命", hp, max_hp, "danger")
	var band := "清醒"
	if mind != null:
		band = str(mind.call("band_of", "player"))
	var san_key := "positive"
	if band.contains("恐慌") or band.contains("幻觉"):
		san_key = "danger"
	elif band.contains("动摇"):
		san_key = "gold"
	_add_bar("理智（%s）" % band, san, max_san, san_key)
	_add_bar("饱食", satiety, 100.0, "gold")
	_add_bar("体力", stamina, 100.0, "rare")


## 路线区专用 0~1 进度条；不碰 _add_bar / _refresh_bars 的状态量条。
func _route_add_bar(title: String, color_key: String) -> ProgressBar:
	var row := HBoxContainer.new()
	_route_box.add_child(row)
	row.add_child(UITheme.label(title, UITheme.NOTE_SIZE, color_key))
	var bar := ProgressBar.new()
	bar.min_value = 0.0
	bar.max_value = 1.0
	bar.step = 0.01
	bar.value = 0.0
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(200, 16)
	bar.add_theme_stylebox_override("fill", _flat_box(color_key))
	row.add_child(bar)
	return bar


func _add_bar(title: String, value: float, max_value: float, color_key: String) -> void:
	var row := HBoxContainer.new()
	_bars_box.add_child(row)
	var label := UITheme.label("%s %.0f/%.0f" % [title, value, max_value], UITheme.NOTE_SIZE, color_key)
	label.custom_minimum_size = Vector2(150, 0)
	row.add_child(label)
	var bar := ProgressBar.new()
	bar.min_value = 0.0
	bar.max_value = maxf(max_value, 0.01)
	bar.value = clampf(value, 0.0, max_value)
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(200, 16)
	bar.add_theme_stylebox_override("fill", _flat_box(color_key))
	row.add_child(bar)


func _flat_box(color_key: String) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = UITheme.color(color_key)
	return box


func _build_attrs_tab(growth: Object) -> void:
	var items: Object = service(Services.ITEMS)
	var equip_bonuses: Dictionary = items.call("bonuses") if items != null else {}
	var attr_bonus: Dictionary = {}
	for key: String in equip_bonuses.keys():
		if key.begins_with("attrs."):
			attr_bonus[key.substr(6)] = equip_bonuses[key]

	_body.add_child(UITheme.label("成长属性（基础 + 装备 = 最终）", UITheme.BODY_SIZE, "gold"))
	var grid := GridContainer.new()
	grid.columns = 4
	_body.add_child(grid)
	for attr: String in growth.call("attr_ids"):
		var base := float(growth.call("attr_of", "player", attr))
		var bonus := float(attr_bonus.get(attr, 0.0))
		var name := str(ATTR_NAMES.get(attr, attr))
		grid.add_child(UITheme.label("%s %.0f" % [name, base], UITheme.BODY_SIZE))
		var bonus_label := UITheme.label("+%d" % int(bonus), UITheme.NOTE_SIZE, "positive" if bonus > 0.0 else "muted")
		grid.add_child(bonus_label)
		var final_label := UITheme.label("= %.0f" % (base + bonus), UITheme.BODY_SIZE, "highlight")
		grid.add_child(final_label)
		var add_btn := UITheme.button("+", func() -> void: _allocate(attr))
		add_btn.custom_minimum_size = Vector2(32, 32)
		add_btn.disabled = int(growth.call("points_left", "player")) <= 0
		grid.add_child(add_btn)

	_body.add_child(UITheme.label("派生值（基础 × 属性 × 装备）", UITheme.BODY_SIZE, "gold"))
	var derived_keys := ["maxHp", "attackDamage", "moveSpeed", "attackCooldown", "crit", "vision", "maxSanity", "sanityResist", "ailmentResist"]
	var dgrid := GridContainer.new()
	dgrid.columns = 3
	_body.add_child(dgrid)
	var vis_mul := float(equip_bonuses.get("visibilityMul", 1.0))
	if vis_mul <= 0.0:
		vis_mul = 1.0
	for key: String in derived_keys:
		var base := float(growth.call("derived_of", "player", key))
		var final := base
		var bonus_text := ""
		if key == "vision" and not is_equal_approx(vis_mul, 1.0):
			final = base * vis_mul
			bonus_text = " ×%.2f(装备)" % vis_mul
		dgrid.add_child(UITheme.label(key, UITheme.NOTE_SIZE, "muted"))
		dgrid.add_child(UITheme.label("%.2f" % base, UITheme.BODY_SIZE))
		dgrid.add_child(UITheme.label("= %.2f%s" % [final, bonus_text], UITheme.BODY_SIZE, "highlight" if not bonus_text.is_empty() else "text"))


func _allocate(attr: String) -> void:
	var growth: Object = service(Services.GROWTH)
	if growth == null:
		return
	var ok := bool(growth.call("allocate", "player", attr))
	set_hint("加点 %s：%s" % [attr, "成功" if ok else "失败（点数不足）"])
	refresh()


func _build_class_tab(growth: Object) -> void:
	var main_class := str(growth.call("main_class", "player"))
	var sub_class := str(growth.call("sub_class", "player"))
	_body.add_child(UITheme.label("主职业：%s" % main_class, UITheme.BODY_SIZE, "gold"))
	_body.add_child(UITheme.label("副职业：%s" % (sub_class if not sub_class.is_empty() else "无"), UITheme.BODY_SIZE))
	_body.add_child(UITheme.label("成长倍率与技能树（来自 data/config/classes.json）", UITheme.NOTE_SIZE, "muted"))
	var cfg: Dictionary = _game.call("data").call("cfg", "classes")
	var classes: Dictionary = cfg.get("classes", {})
	for class_id: String in classes.keys():
		var def: Dictionary = classes[class_id]
		var growths: Dictionary = def.get("growth", {})
		var parts: Array[String] = []
		for attr: Variant in growths.keys():
			parts.append("%s×%.2f" % [str(attr), float(growths[attr])])
		_body.add_child(UITheme.label("%s：%s" % [str(def.get("name", class_id)), ", ".join(parts)], UITheme.NOTE_SIZE))

	# 技能点出口：只列当前主/副职业的 skillDefs，加点仍走 GrowthModule。
	_body.add_child(UITheme.label(
		"技能专精（未分配技能点：%d）" % int(growth.call("skill_points_left", "player")),
		UITheme.BODY_SIZE, "positive"
	))
	var lv := int(growth.call("level_of", "player"))
	for class_id: String in [main_class, sub_class]:
		if class_id.is_empty():
			continue
		var def: Dictionary = classes.get(class_id, {})
		var skill_defs: Dictionary = def.get("skillDefs", {})
		if skill_defs.is_empty():
			continue
		_body.add_child(UITheme.label("%s · 技能专精" % str(def.get("name", class_id)), UITheme.NOTE_SIZE, "gold"))
		for skill_id: Variant in skill_defs.keys():
			var id := str(skill_id)
			var skill_def: Dictionary = skill_defs[skill_id]
			var attr := str(skill_def.get("attr", ""))
			var attr_name := str(ATTR_NAMES.get(attr, attr))
			var rank := int(growth.call("skill_rank_of", "player", id))
			var max_rank := int(skill_def.get("maxRank", 3))
			var req := int(skill_def.get("reqLevel", 1))
			var row := HBoxContainer.new()
			row.add_child(UITheme.label("%s Lv.%d/%d · %s +%.0f/级 · 需 Lv.%d" % [
				id, rank, max_rank, attr_name, float(skill_def.get("perRank", 2.0)), req,
			], UITheme.NOTE_SIZE))
			var plus := UITheme.button("+", func() -> void: _spend_skill_point(id))
			plus.custom_minimum_size = Vector2(32, 32)
			plus.disabled = rank >= max_rank or lv < req or int(growth.call("skill_points_left", "player")) <= 0
			row.add_child(plus)
			_body.add_child(row)


func _spend_skill_point(skill_id: String) -> void:
	var growth: Object = service(Services.GROWTH)
	if growth == null:
		return
	var ok := bool(growth.call("spend_skill_point", "player", skill_id))
	set_hint("技能专精 %s：%s" % [skill_id, "成功" if ok else "失败（点数/等级/上限）"])
	refresh()


func _build_elements_tab() -> void:
	var power: Object = service(Services.POWER)
	if power == null:
		return
	var elements: Array = power.call("elements")
	for element: String in elements:
		var aff := float(power.call("affinity", "player", element))
		var res := float(power.call("resist", "player", element))
		_body.add_child(UITheme.label("%s：亲和 %.1f / 抗性 %.0f%%" % [
			str(power.call("element_name", element)), aff, res * 100.0,
		], UITheme.BODY_SIZE))
	_body.add_child(UITheme.label("已解锁反应：见元素配置", UITheme.NOTE_SIZE, "muted"))


func _build_laws_tab() -> void:
	var power: Object = service(Services.POWER)
	if power == null:
		return
	var growth: Object = service(Services.GROWTH)
	var cap := int(growth.call("law_capacity_of", "player")) if growth != null else 0
	_body.add_child(UITheme.label("序列容量：%d" % cap, UITheme.BODY_SIZE, "gold"))
	var cfg: Dictionary = _game.call("data").call("cfg", "power")
	var laws: Dictionary = cfg.get("laws", {})
	for law: String in laws.keys():
		var def: Dictionary = laws[law]
		var seq := int(power.call("law_sequence", "player", law))
		var effects: Array = def.get("effects", [])
		var cost_text := "序列 %d 层" % maxi(effects.size(), 1)
		_body.add_child(UITheme.label("%s：序列 %d/5  %s" % [
			str(power.call("law_name", law)), seq, cost_text,
		], UITheme.BODY_SIZE))


func _build_social_tab(growth: Object) -> void:
	var faction: Object = service(Services.FACTION)
	var mind: Object = service(Services.MIND)
	var pop: Object = service(Services.POPULATION)
	var charm := float(growth.call("derived_of", "player", "charm"))
	var lead := float(growth.call("derived_of", "player", "leadership"))
	_body.add_child(UITheme.label("魅力 %.1f / 领导力 %.1f" % [charm, lead], UITheme.BODY_SIZE, "gold"))
	if faction != null:
		_body.add_child(UITheme.label("声望：%d" % int(faction.call("reputation")), UITheme.BODY_SIZE))
		_body.add_child(UITheme.label("陈家 / 商会评价（详见家族面板）", UITheme.NOTE_SIZE, "muted"))
	if pop != null:
		_body.add_child(UITheme.label("领主等级：%d" % int(pop.call("lord_level")), UITheme.BODY_SIZE))
		var morale := 0.0
		if mind != null:
			morale = float(mind.call("morale", "player"))
		_body.add_child(UITheme.label("士气：%.0f" % morale, UITheme.BODY_SIZE))
	_body.add_child(UITheme.label("印象标签可冲突共存（如 恩人 / 血仇）", UITheme.NOTE_SIZE, "muted"))


## 供 main.gd 转发升级提示。
func show_level_notice(points: int) -> void:
	_notice_label.text = "获得 %d 点属性点，按 C 打开人物面板分配" % points
