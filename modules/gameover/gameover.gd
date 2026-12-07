class_name GameOverModule
extends Module
## 胜负条件与结算数据。
##
## 失败判定放逻辑层：入夜时没有任何诡火亮着 → fire_out；玩家死亡 → player_died。
## 胜利判定：撑到 winDay（data/config/gameover.json，默认 8）→ victory。
## 白天火灭不算失败（可以重新点燃）。game.over 只发一次。
##
## 对外能力（服务名见 core/services.gd）：is_over / won / reason / summary
## 订阅事件：fire.extinguished / phase.changed / player.died / monster.killed / day.started

var _over: bool = false
var _reason: String = ""
var _kills: int = 0
var _phase: String = Clock.PHASE_DAY
var _win_day: int = 8


func _init() -> void:
	module_name = Services.GAMEOVER


func setup(game: Object) -> void:
	super.setup(game)
	game.register_service(Services.GAMEOVER, self)
	_phase = game.phase()
	var cfg: Dictionary = game.data().call("cfg", "gameover")
	_win_day = maxi(int(cfg.get("winDay", 8)), 1)
	game.bus().call("on", Events.FIRE_EXTINGUISHED, _on_fire_extinguished)
	game.bus().call("on", Events.PHASE_CHANGED, _on_phase_changed)
	game.bus().call("on", Events.PLAYER_DIED, _on_player_died)
	game.bus().call("on", Events.MONSTER_KILLED, _on_monster_killed)
	game.bus().call("on", Events.DAY_STARTED, _on_day_started)


func is_over() -> bool:
	return _over


## 是否胜利结算（而非失败）。
func won() -> bool:
	return _over and _reason == "victory"


func reason() -> String:
	return _reason


## 结算数据从现有模块读，不另起账本。
func summary() -> Dictionary:
	var day := 1
	if game.clock != null:
		day = int(game.clock.day)
	var guishi := 0.0
	var eco: Object = game.call("service", Services.ECONOMY)
	if eco != null:
		guishi = float(eco.call("get_guishi"))
	return {"day": day, "kills": _kills, "guishi": guishi, "reason": _reason}


# ---------- 内部 ----------

func _on_phase_changed(payload: Dictionary) -> void:
	_phase = str(payload.get("phase", _phase))
	if _phase == Clock.PHASE_NIGHT:
		_check_fire_out()


func _on_fire_extinguished(_payload: Dictionary) -> void:
	_check_fire_out()


func _check_fire_out() -> void:
	if _over or _phase != Clock.PHASE_NIGHT:
		return
	var fire: Object = game.call("service", Services.FIRE)
	if fire == null:
		return
	for id: String in fire.call("fire_ids"):
		if bool(fire.call("is_alive", id)):
			return
	_finish("fire_out")


func _on_player_died(_payload: Dictionary) -> void:
	_finish("player_dead")


func _on_monster_killed(_payload: Dictionary) -> void:
	if not _over:
		_kills += 1


## 撑到目标天数即胜利。
func _on_day_started(payload: Dictionary) -> void:
	if _over:
		return
	var day := int(payload.get("day", 1))
	if day >= _win_day:
		_finish("victory")


func _finish(reason: String) -> void:
	if _over:
		return
	_over = true
	_reason = reason
	game.running = false
	game.bus().call("emit", Events.GAME_OVER, {"reason": reason})
