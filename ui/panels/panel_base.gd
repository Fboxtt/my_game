class_name UIPanelBase
extends PanelContainer
## 面板基类：统一样式、标题栏、开合、刷新钩子。
##
## 子类覆写 `_build_content(vbox)` 与可选 `_on_refresh()`。
## 面板不直接改 game 数据——写操作全部通过服务方法。

signal closed

var panel_id: String = ""
var panel_title: String = ""
var content: VBoxContainer
var hint_label: Label

var _game: Object = null
var _open: bool = false


func setup(game: Object, id: String, title: String) -> void:
	_game = game
	panel_id = id
	panel_title = title
	name = "Panel_" + id
	visible = false
	UITheme.style_panel(self)
	set_anchors_preset(Control.PRESET_CENTER)
	custom_minimum_size = Vector2(520, 420)

	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", UITheme.GAP)
	add_child(outer)

	var head := HBoxContainer.new()
	outer.add_child(head)
	head.add_child(UITheme.section(title))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(spacer)
	var close := UITheme.button("关闭 (Esc)", func() -> void: close_panel())
	close.custom_minimum_size = Vector2(96, 32)
	head.add_child(close)

	content = VBoxContainer.new()
	content.add_theme_constant_override("separation", UITheme.GAP)
	outer.add_child(content)

	hint_label = UITheme.label("", UITheme.NOTE_SIZE, "muted")
	hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	outer.add_child(hint_label)

	_build_content(content)


func _build_content(_vbox: VBoxContainer) -> void:
	pass


func _on_refresh() -> void:
	pass


func open_panel() -> void:
	_open = true
	visible = true
	refresh()


func close_panel() -> void:
	_open = false
	visible = false
	closed.emit()


func is_open() -> bool:
	return _open


func refresh() -> void:
	if not _open or _game == null:
		return
	_on_refresh()


func service(name: String) -> Object:
	return _game.call("service", name) as Object


func set_hint(text: String) -> void:
	if hint_label != null:
		hint_label.text = text
