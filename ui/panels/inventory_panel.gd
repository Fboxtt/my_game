class_name InventoryPanel
extends UIPanelBase
## 背包与装备面板（UI-10~18）。
##
## UI-10 24 格网格 + 分类页签
## UI-11 物品详情（名称/品级色/描述/效果）
## UI-12 三个装备槽 + 已装备显示
## UI-13 装备/卸下交互（走 items.equip/unequip 服务）
## UI-14 装备加成汇总
## UI-15 消耗品使用 + 1~4 快捷栏
## UI-16 出售 + 坊市联动
## UI-17 鉴定（读 market 品级）
## UI-18 蓝图册

const KINDS := ["material", "consumable", "equipment", "blueprint"]
const KIND_NAMES := {"material": "材料", "consumable": "消耗品", "equipment": "装备", "blueprint": "蓝图"}
const SLOT_NAMES := {"head": "头", "hand": "手", "trinket": "饰"}

var _kind: String = "material"
var _selected: String = ""
var _tabs: Dictionary = {}
var _grid: GridContainer
var _detail: VBoxContainer
var _slots_box: HBoxContainer
var _bonus_label: Label
var _quick_bar: HBoxContainer
var _quick_items: Array[String] = ["", "", "", ""]


func _build_content(vbox: VBoxContainer) -> void:
	# 分类页签
	var tabs := HBoxContainer.new()
	vbox.add_child(tabs)
	for kind: String in KINDS:
		var btn := UITheme.button(KIND_NAMES[kind], func() -> void: _select_kind(kind))
		btn.custom_minimum_size = Vector2(72, 32)
		_tabs[kind] = btn
		tabs.add_child(btn)

	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(body)

	# 左：24 格网格
	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(230, 0)
	body.add_child(left)
	_grid = GridContainer.new()
	_grid.columns = 6
	_grid.add_theme_constant_override("h_separation", UITheme.GAP)
	_grid.add_theme_constant_override("v_separation", UITheme.GAP)
	left.add_child(_grid)

	# 右：详情 + 操作
	_detail = VBoxContainer.new()
	_detail.custom_minimum_size = Vector2(240, 0)
	body.add_child(_detail)

	# 装备槽
	vbox.add_child(UITheme.label("装备槽", UITheme.BODY_SIZE, "gold"))
	_slots_box = HBoxContainer.new()
	vbox.add_child(_slots_box)

	# 加成汇总
	_bonus_label = UITheme.label("加成：-", UITheme.NOTE_SIZE, "muted")
	_bonus_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_bonus_label)

	# 快捷栏
	vbox.add_child(UITheme.label("快捷栏（1~4 使用）", UITheme.NOTE_SIZE, "gold"))
	_quick_bar = HBoxContainer.new()
	vbox.add_child(_quick_bar)
	_build_quick_bar()


func _build_quick_bar() -> void:
	for child: Node in _quick_bar.get_children():
		child.queue_free()
	var items: Object = service(Services.ITEMS)
	if items == null:
		return
	for i: int in range(4):
		var id := _quick_items[i]
		var name := id if not id.is_empty() else "空"
		var btn := UITheme.button("%d:%s" % [i + 1, name], func() -> void: _use_quick(i))
		btn.custom_minimum_size = Vector2(96, 32)
		_quick_bar.add_child(btn)


func _select_kind(kind: String) -> void:
	_kind = kind
	_selected = ""
	refresh()


func _select_item(id: String) -> void:
	_selected = id
	refresh()


func _clear(node: Node) -> void:
	for child: Node in node.get_children():
		child.queue_free()


func _on_refresh() -> void:
	var items: Object = service(Services.ITEMS)
	if items == null:
		return
	# 页签高亮
	for kind: String in _tabs.keys():
		var btn: Button = _tabs[kind]
		btn.modulate = UITheme.color("highlight") if kind == _kind else UITheme.color("text")

	# 24 格：先填物品，再补空格
	_clear(_grid)
	var entries: Array[Dictionary] = items.call("items_by_kind", _kind)
	var shown: Dictionary = {}
	for entry: Dictionary in entries:
		var id := str(entry.get("itemId", ""))
		shown[id] = true
		var text := str(entry.get("name", id))
		if int(entry.get("count", 0)) > 1:
			text += "×%d" % int(entry.get("count", 0))
		var btn := UITheme.button(text, func() -> void: _select_item(id))
		btn.custom_minimum_size = Vector2(72, 40)
		btn.tooltip_text = str(entry.get("desc", ""))
		_grid.add_child(btn)
	for i: int in range(24 - mini(entries.size(), 24)):
		var empty := UITheme.label("·", UITheme.NOTE_SIZE, "muted")
		empty.custom_minimum_size = Vector2(72, 40)
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_grid.add_child(empty)

	_refresh_detail(items)
	_refresh_slots(items)
	_refresh_bonus(items)
	_build_quick_bar()


func _refresh_detail(items: Object) -> void:
	_clear(_detail)
	if _selected.is_empty():
		_detail.add_child(UITheme.label("选中物品查看详情", UITheme.NOTE_SIZE, "muted"))
		return
	var def: Dictionary = items.call("def_of", _selected)
	var market: Object = service(Services.MARKET)
	var grade := ""
	if market != null:
		grade = str(market.call("grade_of", _selected))
	var grade_key := UITheme.grade_color_key(grade)
	_detail.add_child(UITheme.label("名称：%s" % str(def.get("name", _selected)), UITheme.BODY_SIZE, grade_key))
	_detail.add_child(UITheme.label("品级：%s" % (grade if not grade.is_empty() else "未鉴定"), UITheme.NOTE_SIZE, grade_key))
	var desc := UITheme.label(str(def.get("desc", "")), UITheme.NOTE_SIZE, "muted")
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.custom_minimum_size = Vector2(230, 48)
	_detail.add_child(desc)
	var effects: Dictionary = def.get("effects", {})
	if not effects.is_empty():
		var parts: Array[String] = []
		for key: String in effects.keys():
			parts.append("%s=%s" % [key, str(effects[key])])
		_detail.add_child(UITheme.label("效果：" + ", ".join(parts), UITheme.NOTE_SIZE, "gold"))

	var kind := str(items.call("kind_of", _selected))
	# 装备 / 卸下
	var slot := str(def.get("slot", ""))
	if kind == "equipment" and not slot.is_empty():
		_detail.add_child(UITheme.button("装备", func() -> void: _do_equip(_selected)))
		var cur := str(items.call("equipped", slot))
		if cur == _selected:
			_detail.add_child(UITheme.button("卸下", func() -> void: _do_unequip(slot)))
	# 使用
	if kind == "consumable":
		_detail.add_child(UITheme.button("使用", func() -> void: _do_use(_selected)))
		var quick := UITheme.button("绑到快捷栏", func() -> void: _bind_quick(_selected))
		_detail.add_child(quick)
	# 出售
	_detail.add_child(UITheme.button("出售", func() -> void: _do_sell(_selected)))
	# 鉴定
	if market != null and grade.is_empty():
		_detail.add_child(UITheme.button("鉴定", func() -> void: _do_appraise(_selected)))


func _refresh_slots(items: Object) -> void:
	_clear(_slots_box)
	for slot: String in items.call("slots"):
		var id := str(items.call("equipped", slot))
		var text := "%s：%s" % [SLOT_NAMES.get(slot, slot), id if not id.is_empty() else "空"]
		var btn := UITheme.button(text, func() -> void: _do_unequip(slot))
		btn.disabled = id.is_empty()
		_slots_box.add_child(btn)


func _refresh_bonus(items: Object) -> void:
	var bonuses: Dictionary = items.call("bonuses")
	if bonuses.is_empty():
		_bonus_label.text = "加成：无"
		return
	var parts: Array[String] = []
	for key: String in bonuses.keys():
		parts.append("%s ×%.2f" % [key, float(bonuses[key])])
	_bonus_label.text = "加成：" + ", ".join(parts)


func _do_equip(id: String) -> void:
	var items: Object = service(Services.ITEMS)
	if items == null:
		return
	var ok := bool(items.call("equip", id, "player"))
	set_hint("装备 %s：%s" % [id, "成功" if ok else "失败（需先拥有该装备）"])
	refresh()


func _do_unequip(slot: String) -> void:
	var items: Object = service(Services.ITEMS)
	if items == null:
		return
	var ok := bool(items.call("unequip", slot))
	set_hint("卸下 %s：%s" % [slot, "成功" if ok else "槽位为空"])
	refresh()


func _do_use(id: String) -> void:
	var items: Object = service(Services.ITEMS)
	if items == null:
		return
	var ok := bool(items.call("use", id))
	set_hint("使用 %s：%s" % [id, "成功" if ok else "失败"])
	refresh()


func _do_sell(id: String) -> void:
	var market: Object = service(Services.MARKET)
	if market == null:
		return
	var ok := bool(market.call("sell", id))
	if not ok:
		var loot: Object = service(Services.LOOT)
		if loot != null:
			ok = bool(loot.call("sell", id))
	set_hint("出售 %s：%s" % [id, "成功" if ok else "失败（无报价或库存不足）"])
	if ok:
		_selected = ""
	refresh()


func _do_appraise(id: String) -> void:
	var market: Object = service(Services.MARKET)
	if market == null:
		return
	var grade := str(market.call("appraise", id))
	set_hint("鉴定 %s：%s" % [id, grade if not grade.is_empty() else "失败（诡石不足或未登记）"])
	refresh()


func _bind_quick(id: String) -> void:
	for i: int in range(4):
		if _quick_items[i].is_empty():
			_quick_items[i] = id
			set_hint("已绑到快捷栏 %d" % (i + 1))
			refresh()
			return
	set_hint("快捷栏已满，先清空再绑定")


func _use_quick(index: int) -> void:
	var id := _quick_items[index]
	if id.is_empty():
		set_hint("快捷栏 %d 为空" % (index + 1))
		return
	_do_use(id)


## 供 main.gd 转发数字键 1~4。
func use_quick_slot(index: int) -> bool:
	if index < 0 or index >= 4 or _quick_items[index].is_empty():
		return false
	_do_use(_quick_items[index])
	return true
