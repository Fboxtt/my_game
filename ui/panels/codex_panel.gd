class_name CodexPanel
extends UIPanelBase
## 诡物图鉴（UI-30）：显示属性、元素、抗性、弱点；未遇到的显示剪影。
## 遭遇记录由 game.data() 之外维护——UI 只订阅 monster.spawned 记录已见诡物。

var _seen: Dictionary = {}
var _selected: String = ""
var _list: VBoxContainer
var _detail: VBoxContainer


func _build_content(vbox: VBoxContainer) -> void:
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(body)
	_list = VBoxContainer.new()
	_list.custom_minimum_size = Vector2(180, 0)
	body.add_child(_list)
	_detail = VBoxContainer.new()
	_detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(_detail)

	var bus: Node = _game.call("bus")
	bus.call("on", Events.MONSTER_SPAWNED, func(payload: Dictionary) -> void:
		_seen[str(payload.get("kind", ""))] = true
	)


func _select(id: String) -> void:
	_selected = id
	refresh()


func _clear(node: Node) -> void:
	for child: Node in node.get_children():
		child.queue_free()


func _on_refresh() -> void:
	var data_obj: Object = _game.call("data")
	var ids: Array = data_obj.call("ids_of", "monsters")
	_clear(_list)
	_clear(_detail)

	if ids.is_empty():
		_detail.add_child(UITheme.label("没有诡物数据", UITheme.NOTE_SIZE, "muted"))
		return

	for id: Variant in ids:
		var mid := str(id)
		var def: Dictionary = data_obj.call("monster", mid)
		var seen := bool(_seen.get(mid, false))
		var label_text := str(def.get("name", mid)) if seen else "？？？（未遭遇）"
		var btn := UITheme.button(label_text, func() -> void: _select(mid))
		btn.custom_minimum_size = Vector2(168, 32)
		btn.modulate = UITheme.color("text") if seen else UITheme.color("muted")
		_list.add_child(btn)

	if _selected.is_empty() or not ids.has(_selected):
		_selected = str(ids[0])
	var shown: Dictionary = data_obj.call("monster", _selected)
	if not bool(_seen.get(_selected, false)):
		_detail.add_child(UITheme.label("未遭遇的诡物——只显示剪影", UITheme.BODY_SIZE, "muted"))
		return

	var power: Object = service(Services.POWER)
	_detail.add_child(UITheme.label(str(shown.get("name", _selected)), UITheme.BODY_SIZE, "gold"))
	_detail.add_child(UITheme.label("生命 %.0f / 攻击 %.0f / 阶 %s" % [
		float(shown.get("hp", 0)), float(shown.get("attack", 0)), str(shown.get("tier", 1)),
	], UITheme.BODY_SIZE))
	var element := str(shown.get("element", ""))
	if not element.is_empty() and power != null:
		_detail.add_child(UITheme.label("元素：%s" % str(power.call("element_name", element)), UITheme.BODY_SIZE))
	var resist: Dictionary = shown.get("resist", {})
	var weak: Dictionary = shown.get("weakness", {})
	if not resist.is_empty():
		var parts: Array[String] = []
		for key: String in resist.keys():
			parts.append("%s %.0f%%" % [key, float(resist[key]) * 100.0])
		_detail.add_child(UITheme.label("抗性：" + ", ".join(parts), UITheme.NOTE_SIZE, "muted"))
	if not weak.is_empty():
		var parts2: Array[String] = []
		for key: String in weak.keys():
			parts2.append("%s %.0f%%" % [key, float(weak[key]) * 100.0])
		_detail.add_child(UITheme.label("弱点：" + ", ".join(parts2), UITheme.NOTE_SIZE, "positive"))
	var drops: Array = shown.get("drops", [])
	if not drops.is_empty():
		_detail.add_child(UITheme.label("掉落：%d 种" % drops.size(), UITheme.NOTE_SIZE, "muted"))
	var tags: Array = shown.get("tags", [])
	if not tags.is_empty():
		var tag_names: Array[String] = []
		for tag: Variant in tags:
			tag_names.append(str(tag))
		_detail.add_child(UITheme.label("标签：" + ", ".join(tag_names), UITheme.NOTE_SIZE, "muted"))
