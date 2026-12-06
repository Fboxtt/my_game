class_name Clock
extends RefCounted
## 游戏时钟。
##
## 逻辑按固定步长推进（见 project.godot 的 physics_ticks_per_second），
## 和渲染帧率解耦。这样模拟是确定性的：无头测试能复现，AI 改完能自己
## 跑几十个夜晚验证数值，不用截图看。

## 一整天的秒数
var day_length: float = 120.0
## 当前是第几天（从 1 开始）
var day: int = 1
## 一天内的进度 0~1
var progress: float = 0.0

## 阶段分界点（一天内的进度）
var dusk_start: float = 0.5
var night_start: float = 0.6
var dawn_start: float = 0.95

const PHASE_DAY := "day"
const PHASE_DUSK := "dusk"
const PHASE_NIGHT := "night"


func _init(config: Dictionary = {}) -> void:
	day_length = float(config.get("dayLength", 120.0))
	dusk_start = float(config.get("duskStart", 0.5))
	night_start = float(config.get("nightStart", 0.6))
	dawn_start = float(config.get("dawnStart", 0.95))
	day = 1
	progress = 0.0


## 推进 dt 秒。跨天时返回 true。
func advance(dt: float) -> bool:
	if day_length <= 0.0:
		return false
	progress += dt / day_length
	if progress >= 1.0:
		progress -= 1.0
		day += 1
		return true
	return false


## 当前阶段：day / dusk / night。
func phase() -> String:
	if progress < dusk_start:
		return PHASE_DAY
	if progress < night_start:
		return PHASE_DUSK
	if progress < dawn_start:
		return PHASE_NIGHT
	# 黎明到下一个白天之间算白天
	return PHASE_DAY


## 是否处于夜晚。
func is_night() -> bool:
	return phase() == PHASE_NIGHT


## 距离进入夜晚还有多少秒（白天时有效）。
func seconds_until_night() -> float:
	if progress >= night_start:
		return 0.0
	return (night_start - progress) * day_length


## 距离天亮还有多少秒（夜晚时有效）。
func seconds_until_dawn() -> float:
	if progress < dawn_start:
		return (dawn_start - progress) * day_length
	return (1.0 - progress + dawn_start) * day_length


## 一天内的时刻（0~24 小时制，方便显示）。
func hour() -> float:
	return progress * 24.0
