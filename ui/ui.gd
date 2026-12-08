class_name UIManager
extends CanvasLayer
## UI 根：装配面板、路由快捷键、统一刷新、输入屏蔽。
##
## 接入方式（main.gd）：
##   ui = UIManager.new()
##   add_child(ui)
##   ui.setup(game)
##   # 在 _process 里：ui.refresh()
##   # 在 _unhandled_input 开头：if ui.handle_input(event): return
##
## 边界：UI 只读 game 服务，不 preload modules/，不写 game 数据。

signal panel_opened(id: String)
signal panel_closed(id: String)

var game: Object
var panels: Dictionary = {}
var _current_id: String = ""
## PL-04：第一天新手引导（提示经信号转给主场景）
var tutorial: TutorialGuide


func setup(game_obj: Object) -> void:
	game = game_obj
	layer = 10

	tutorial = TutorialGuide.new()
	tutorial.name = "Tutorial"
	add_child(tutorial)
	tutorial.setup(game_obj)

	_register(InventoryPanel.new(), "inventory", [KEY_I, KEY_TAB])
	_register(CharacterPanel.new(), "character", [KEY_C])
	_register(CodexPanel.new(), "codex", [KEY_G])
	_register(AchievementPanel.new(), "achievement", [KEY_H])


func _register(panel: UIPanelBase, id: String, keys: Array) -> void:
	panel.setup(game, id, _title_of(id))
	add_child(panel)
	panels[id] = panel
	panel.closed.connect(func() -> void: _on_panel_closed(id))
	panel.set_meta("keys", keys)


func _title_of(id: String) -> String:
	match id:
		"inventory": return "背包与装备"
		"character": return "人物属性"
		"codex": return "诡物图鉴"
		"achievement": return "成就与统计"
		_: return id


func handle_input(event: InputEvent) -> bool:
	if not (event is InputEventKey):
		return false
	var key: InputEventKey = event
	if not key.pressed or key.echo:
		return false
	if key.keycode == KEY_ESCAPE:
		if not _current_id.is_empty():
			close_current()
			return true
		return false
	for id: String in panels.keys():
		var panel: UIPanelBase = panels[id]
		var keys: Array = panel.get_meta("keys", [])
		for code: Variant in keys:
			if key.keycode == int(code):
				if _current_id == id:
					close_current()
				else:
					open(id)
				return true
	return false


func open(id: String) -> void:
	if not panels.has(id):
		return
	if not _current_id.is_empty() and _current_id != id:
		var old: UIPanelBase = panels[_current_id]
		old.close_panel()
	var panel: UIPanelBase = panels[id]
	panel.open_panel()
	_current_id = id
	panel_opened.emit(id)


func close_current() -> void:
	if _current_id.is_empty():
		return
	var panel: UIPanelBase = panels[_current_id]
	panel.close_panel()


func _on_panel_closed(id: String) -> void:
	if _current_id == id:
		_current_id = ""
	panel_closed.emit(id)


## 面板打开时屏蔽场景输入（点面板不让角色移动）。
func blocks_game_input() -> bool:
	return not _current_id.is_empty()


func current_id() -> String:
	return _current_id


func refresh(delta: float = 0.0) -> void:
	if tutorial != null:
		tutorial.process_tick(delta)
	if _current_id.is_empty():
		return
	var panel: UIPanelBase = panels[_current_id]
	panel.refresh()
