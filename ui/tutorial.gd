class_name TutorialGuide
extends Node
## 第一天新手引导（PL-04）：开局逐步显示教学提示。
##
## 由 UIManager 装配，提示通过 `hint(text)` 信号交给主场景的提示条。
## 推进规则：定时 intervalSec 自动到下一条；对应操作事件提前推进；最后一条停留。
## 不写任何 game 数据，只订阅事件 + 读 data/config/tutorial.json。

signal hint(text: String)

var _game: Object
var _steps: Array[Dictionary] = []
var _index: int = -1
var _timer: float = 0.0
var _interval: float = 14.0
var _started: bool = false
var _bus: Node


func setup(game_obj: Object) -> void:
	_game = game_obj
	var cfg: Dictionary = game_obj.call("data").call("cfg", "tutorial")
	_interval = maxf(float(cfg.get("intervalSec", 14.0)), 1.0)
	for entry: Variant in cfg.get("steps", []):
		if entry is Dictionary:
			_steps.append(entry)
	_bus = game_obj.call("bus")
	_bus.call("on", Events.GAME_STARTED, func(_p: Dictionary) -> void: _restart())
	# 操作事件提前推进：任意一条的 advanceOn 命中就前进
	for step: Dictionary in _steps:
		var ev := str(step.get("advanceOn", ""))
		if ev.is_empty():
			continue
		_bus.call("on", ev, func(_p: Dictionary) -> void: _try_advance(ev))


## 重开时从第 1 条重新教。
func _restart() -> void:
	_started = false
	_index = -1
	_timer = 0.0
	_begin()


## 供主场景在接好 hint 信号后手动启动（game.started 早于 UI 装配）。
func start_now() -> void:
	_begin()


func _begin() -> void:
	if _started or _steps.is_empty():
		return
	_started = true
	_index = 0
	_timer = 0.0
	_show_current()


func _show_current() -> void:
	if _index < 0 or _index >= _steps.size():
		return
	hint.emit(str(_steps[_index].get("hint", "")))


func _try_advance(event: String) -> void:
	if not _started or _index < 0 or _index >= _steps.size():
		return
	if str(_steps[_index].get("advanceOn", "")) != event:
		return
	_advance()


func _advance() -> void:
	if _index >= _steps.size() - 1:
		return
	_index += 1
	_timer = 0.0
	_show_current()


func process_tick(delta: float) -> void:
	if not _started or _index >= _steps.size() - 1:
		return
	_timer += delta
	if _timer >= _interval:
		_advance()
