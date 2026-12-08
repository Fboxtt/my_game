class_name AchievementPanel
extends UIPanelBase
## 成就与统计面板（PL-15）：接 story 的 30 个成就，显示解锁状态与进度。
## 统计 Leben：章节完成数、解锁数、进度条。

var _list: VBoxContainer
var _summary: Label


func _build_content(vbox: VBoxContainer) -> void:
	_summary = UITheme.label("成就：0 / 0", UITheme.BODY_SIZE, "gold")
	vbox.add_child(_summary)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vbox.add_child(scroll)
	_list = VBoxContainer.new()
	_list.add_theme_constant_override("separation", UITheme.GAP)
	scroll.add_child(_list)


func _clear(node: Node) -> void:
	for child: Node in node.get_children():
		child.queue_free()


func _on_refresh() -> void:
	var story: Object = service(Services.STORY)
	if story == null:
		_summary.text = "剧情模块未装配"
		return
	var all: Array = story.call("achievements")
	var unlocked: int = int(story.call("unlock_count"))
	var chapters_ok: int = int(story.call("chapter_completed_count"))
	_summary.text = "成就 %d / %d  ·  章节 %d / %d" % [
		unlocked, all.size(), chapters_ok, int(story.call("chapter_count")),
	]
	_clear(_list)
	for entry: Variant in all:
		var def: Dictionary = entry
		var id := str(def.get("id", ""))
		var is_unlocked := bool(def.get("unlocked", false))
		var title := str(def.get("title", id))
		var desc := str(def.get("desc", ""))
		var target := int(def.get("target", 1))
		var progress: int = int(def.get("progress", 0))
		var row := HBoxContainer.new()
		_list.add_child(row)
		var mark := UITheme.label("✓" if is_unlocked else "○", UITheme.BODY_SIZE,
			"positive" if is_unlocked else "muted")
		mark.custom_minimum_size = Vector2(24, 0)
		row.add_child(mark)
		var text := "%s" % title
		if not is_unlocked and target > 1:
			text += "  %d/%d" % [mini(progress, target), target]
		var label := UITheme.label(text, UITheme.BODY_SIZE,
			"gold" if is_unlocked else "text")
		label.custom_minimum_size = Vector2(200, 0)
		label.tooltip_text = desc
		row.add_child(label)
		var description := UITheme.label(desc, UITheme.NOTE_SIZE,
			"muted" if not is_unlocked else "text")
		description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row.add_child(description)
