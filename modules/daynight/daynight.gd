class_name DayNightModule
extends Module
## 昼夜模块：推进时钟，切换阶段。
##
## 发出事件：phase.changed / day.started / night.started
## 不提供对外服务（其他模块通过 Bus 订阅或直接读 game.clock）。
##
## 数值来自 `data/config/daynight.json`。

var _last_phase: String = Clock.PHASE_DAY
var _last_day: int = 1


func _init() -> void:
	module_name = "daynight"


func setup(game: Object) -> void:
	super.setup(game)
	_last_phase = game.clock.phase()
	_last_day = game.clock.day


func tick(dt: float) -> void:
	var clock: Clock = game.clock
	var wrapped := clock.advance(dt)
	if wrapped:
		_last_day = clock.day
		game.bus().call("emit", Events.DAY_STARTED, {"day": clock.day})
	var phase := clock.phase()
	if phase != _last_phase:
		_last_phase = phase
		game.bus().call("emit", Events.PHASE_CHANGED, {"phase": phase, "day": clock.day})
		if phase == Clock.PHASE_NIGHT:
			game.bus().call("emit", Events.NIGHT_STARTED, {"day": clock.day})


## 当前阶段。
func current_phase() -> String:
	var clock: Clock = game.clock
	return clock.phase()


## 是否夜晚。
func is_night() -> bool:
	return current_phase() == Clock.PHASE_NIGHT
