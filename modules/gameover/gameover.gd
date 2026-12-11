class_name GameOverModule
extends Module
## 胜负条件与结算数据。
##
## 失败判定放逻辑层（黑暗宽限期，见 storyline/feedback-loop/design/FIRE-GRACE-PERIOD-DESIGN.md）：
##   - 夜间全场诡火熄灭 → 进入 DARK_GRACE，不立即判负，怪物压制自然解除；
##   - 宽限期耗尽仍在夜间 → fire_out_after_grace；
##   - 玩家死亡 → player_dead（绝对优先，即使同帧计时归零）。
##   - 宽限期内任一火复燃 / 撑到天亮 → 清宽限期，不发 game.over。
## 胜利判定：撑到 winDay（data/config/gameover.json，默认 8）→ victory。
## 白天火灭不算失败（可以重新点燃）。game.over 只发一次。
##
## 失败 reason 演进：新 reason 为 fire_out_after_grace，payload 与 summary() 同时附
## legacyReason="fire_out" 供老消费者读，避免语义丢失。graceEnabled=false 时走老分支立即判负。
##
## 对外能力（服务名见 core/services.gd）：
##   is_over / won / reason / summary
##   grace_active() / grace_remaining() / grace_seconds() 供表现层读倒计时
## 订阅事件：fire.extinguished / phase.changed / player.died / monster.killed / day.started

## 结局原因常量（稳定字符串，写入存档载荷）。
const REASON_FIRE_OUT := "fire_out"
const REASON_FIRE_OUT_AFTER_GRACE := "fire_out_after_grace"
const REASON_PLAYER_DEAD := "player_dead"
const REASON_VICTORY := "victory"

var _over: bool = false
var _reason: String = ""
var _kills: int = 0
var _phase: String = Clock.PHASE_DAY
var _win_day: int = 8

# ---------- DARK_GRACE 宽限期状态 ----------
# 全部是普通字段，由 Module.snapshot()/restore() 反射自动纳入存档，读档后不丢状态。
var _grace_enabled: bool = true
var _grace_seconds: float = 25.0
var _grace_active: bool = false
var _grace_remaining: float = 0.0
## 进入来源：burnt_out / drained / manual / night_start
var _grace_source: String = ""
## 复燃后再次进入宽限期的次数（经济自限的观测量，不做硬上限）。
var _grace_restarts: int = 0


func _init() -> void:
	module_name = Services.GAMEOVER


func setup(game: Object) -> void:
	super.setup(game)
	game.register_service(Services.GAMEOVER, self)
	_phase = game.phase()
	var cfg: Dictionary = game.data().call("cfg", "gameover")
	_win_day = maxi(int(cfg.get("winDay", 8)), 1)
	_grace_enabled = bool(cfg.get("graceEnabled", true))
	_grace_seconds = maxf(float(cfg.get("graceSeconds", 25.0)), 0.0)
	game.bus().call("on", Events.FIRE_EXTINGUISHED, _on_fire_extinguished)
	game.bus().call("on", Events.PHASE_CHANGED, _on_phase_changed)
	game.bus().call("on", Events.PLAYER_DIED, _on_player_died)
	game.bus().call("on", Events.MONSTER_KILLED, _on_monster_killed)
	game.bus().call("on", Events.DAY_STARTED, _on_day_started)


## 宽限期推进：仅在未结算且宽限期激活时递减。倒计时归零且仍在夜间才判负。
## gameover 装配顺序（70）在 monsters（50）之后，同帧玩家死亡事件先到，P1 自然优先。
func tick(dt: float) -> void:
	if _over or not _grace_active:
		return
	# P3：任一火复燃（repair_fire / relight / add_fuel / auto_repair 都会置 alive）→ 清宽限期。
	# 用 tick 轮询而非订阅 fire.repaired：后者在 fire.gd 里先于 alive=true 发出，事件里查不到活火。
	if _any_fire_alive():
		_clear_grace()
		return
	_grace_remaining = maxf(_grace_remaining - dt, 0.0)
	if _grace_remaining <= 0.0 and _phase == Clock.PHASE_NIGHT:
		# P5：宽限期耗尽仍在夜间 → 此时才失败
		_finish(REASON_FIRE_OUT_AFTER_GRACE, {
			"legacyReason": REASON_FIRE_OUT,
			"graceSeconds": _grace_seconds,
			"graceExpired": true,
		})


func is_over() -> bool:
	return _over


## 是否胜利结算（而非失败）。
func won() -> bool:
	return _over and _reason == REASON_VICTORY


func reason() -> String:
	return _reason


# ---------- 宽限期查询（表现层只读） ----------
func grace_active() -> bool:
	return _grace_active


func grace_remaining() -> float:
	return maxf(_grace_remaining, 0.0)


func grace_seconds() -> float:
	return _grace_seconds


## 结算数据从现有模块读，不另起账本。
## reason 与 game.over payload 一致；宽限期失败另附 legacyReason/graceExpired。
func summary() -> Dictionary:
	var day := 1
	if game.clock != null:
		day = int(game.clock.day)
	var guishi := 0.0
	var eco: Object = game.call("service", Services.ECONOMY)
	if eco != null:
		guishi = float(eco.call("get_guishi"))
	var result: Dictionary = {"day": day, "kills": _kills, "guishi": guishi, "reason": _reason}
	if _reason == REASON_FIRE_OUT_AFTER_GRACE:
		result["legacyReason"] = REASON_FIRE_OUT
		result["graceExpired"] = true
		result["graceSeconds"] = _grace_seconds
	return result


# ---------- 内部 ----------

func _on_phase_changed(payload: Dictionary) -> void:
	_phase = str(payload.get("phase", _phase))
	if _over:
		return
	if _phase == Clock.PHASE_NIGHT:
		_check_fire_out("night_start")
	elif _phase == Clock.PHASE_DAY and _grace_active:
		# P4：撑到天亮 → 按幸存清除宽限期，不发 game.over。
		# 火保持 damaged，白天可从容修复。
		_clear_grace()


func _on_fire_extinguished(payload: Dictionary) -> void:
	_check_fire_out(str(payload.get("reason", "")))


func _any_fire_alive() -> bool:
	var fire: Object = game.call("service", Services.FIRE)
	if fire == null:
		return false
	for id: String in fire.call("fire_ids"):
		if bool(fire.call("is_alive", id)):
			return true
	return false


## 夜间判负入口。有火亮着则清宽限期；否则进入宽限期（或回归开关下立即判负）。
func _check_fire_out(source: String) -> void:
	if _over or _phase != Clock.PHASE_NIGHT:
		return
	if _any_fire_alive():
		if _grace_active:
			_clear_grace()
		return
	if not _grace_enabled or _grace_seconds <= 0.0:
		# 回归开关：老行为立即判负，用于旧行为对照。
		_finish(REASON_FIRE_OUT, {"legacyReason": REASON_FIRE_OUT})
		return
	if _grace_active:
		return  # 已在宽限期，不重置倒计时
	# 进入 DARK_GRACE：不置 game.running=false，怪物压制自然解除。
	_grace_active = true
	_grace_source = source if not source.is_empty() else "night_start"
	_grace_remaining = _grace_seconds
	_grace_restarts += 1


func _clear_grace() -> void:
	if not _grace_active:
		return
	_grace_active = false
	_grace_remaining = 0.0
	_grace_source = ""


func _on_player_died(_payload: Dictionary) -> void:
	# P1：绝对优先。_finish 的 _over 幂等保证同帧后续事件不会覆盖。
	_finish(REASON_PLAYER_DEAD)


func _on_monster_killed(_payload: Dictionary) -> void:
	if not _over:
		_kills += 1


## 撑到目标天数即胜利。
func _on_day_started(payload: Dictionary) -> void:
	if _over:
		return
	var day := int(payload.get("day", 1))
	if day >= _win_day:
		# P2：胜利取消宽限期，优先于「宽限期耗尽」。
		_clear_grace()
		_finish(REASON_VICTORY)


func _finish(reason: String, extra: Dictionary = {}) -> void:
	if _over:
		return
	_over = true
	_reason = reason
	_grace_active = false
	_grace_remaining = 0.0
	game.running = false
	var payload: Dictionary = {"reason": reason}
	for key: Variant in extra.keys():
		payload[str(key)] = extra[key]
	game.bus().call("emit", Events.GAME_OVER, payload)
