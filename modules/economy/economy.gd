class_name EconomyModule
extends Module
## 经济模块：诡石账本 + 捕兽夹循环。
##
## 捕兽夹完整操作链（来自原著）：
##   idle → 抛夹 → 等待咬钩 →(绳动) sprung →(拉回光圈) reeled →(补刀刨尸) idle
##
## 规则要点：
##   - 抛夹要求人站在光圈内、落点在光圈外（往圈里抛没意义）
##   - 补刀必须等拉回完成（拖到手边），与光圈无关
##   - 落空不损耐久，咬钩后补刀才损耐久，耐久耗尽夹子损坏
##   - 捕兽夹是免费的人力机械（小说设定）：抛夹不花诡石，损坏后自动换新
##
## 对外服务：
##   - economy: get / add / spend / can_afford
##   - trap: state / durability / throw_trap / reel / finish / replace
##
## 数值来自 `data/config/economy.json` 与 `data/monsters/*.json` 的 guishi。

const STATE_IDLE := "idle"
const STATE_WAITING := "waiting"
const STATE_SPRUNG := "sprung"
const STATE_REELED := "reeled"

## 诡石数量
var guishi: float = 0.0

## 捕兽夹状态
var trap_state: String = STATE_IDLE
var trap_durability: int = 0
var trap_max_durability: int = 0
## 抛夹起点（人在光圈内的位置）
var trap_from: Vector3 = Vector3.ZERO
## 抛夹落点
var trap_to: Vector3 = Vector3.ZERO
## 咬钩后诡物当前位置（拉回过程中移动）
var trap_monster_pos: Vector3 = Vector3.ZERO
## 咬钩的诡物种类
var trap_monster_kind: String = ""
## 距离咬钩还要等多久
var _bite_timer: float = 0.0
## 从抛夹起已经等了多久（用于 maxWait 超时判定）
var _wait_elapsed: float = 0.0
## 拉回进度 0~1
var _reel_progress: float = 0.0


func _init() -> void:
	module_name = Services.ECONOMY


func setup(game: Object) -> void:
	super.setup(game)
	game.register_service(Services.ECONOMY, self)
	game.register_service(Services.TRAP, self)
	var eco: Dictionary = game.data().call("cfg", "economy")
	guishi = float(eco.get("startGuishi", 10.0))
	var trap_cfg: Dictionary = eco.get("trap", {})
	trap_max_durability = int(trap_cfg.get("durability", 5))
	trap_durability = trap_max_durability
	game.bus().call("on", Events.MONSTER_KILLED, _on_monster_killed)


func tick(dt: float) -> void:
	match trap_state:
		STATE_WAITING:
			_tick_waiting(dt)
		STATE_SPRUNG:
			_tick_sprung(dt)
		STATE_REELED:
			_tick_reeled(dt)


# ---------- 诡石账本 ----------

## 当前诡石数量。
func get_guishi() -> float:
	return guishi


## 增加诡石。
func add(amount: float) -> void:
	if amount <= 0.0:
		return
	guishi += amount
	game.bus().call("emit", Events.RESOURCE_CHANGED, {"key": "guishi", "value": guishi, "delta": amount})


## 花费诡石。余额不足返回 false 且不扣。
func spend(amount: float) -> bool:
	if amount < 0.0:
		return false
	if guishi < amount:
		return false
	guishi -= amount
	game.bus().call("emit", Events.RESOURCE_CHANGED, {"key": "guishi", "value": guishi, "delta": -amount})
	return true


## 是否买得起。
func can_afford(amount: float) -> bool:
	return guishi >= amount


# ---------- 捕兽夹 ----------

## 当前状态：idle / waiting / sprung / reeled
func state() -> String:
	return trap_state


## 剩余耐久。
func durability() -> int:
	return trap_durability


## 抛夹。from 是人所在位置（须在光圈内），to 是落点（须在光圈外）。
## 成功返回 true。
func throw_trap(from: Vector3, to: Vector3) -> bool:
	if trap_state != STATE_IDLE:
		return false
	if trap_durability <= 0:
		return false

	var eco: Dictionary = game.data().call("cfg", "economy")
	var trap_cfg: Dictionary = eco.get("trap", {})

	# 规则：人必须在光圈内
	var fire: Object = game.service(Services.FIRE)
	if fire == null:
		return false
	if not bool(fire.call("is_safe", from)):
		return false
	# 规则：落点必须在光圈外（往圈里抛没意义）
	if bool(fire.call("is_safe", to)):
		return false

	# 抛掷距离限制
	var dist := Vector2(to.x - from.x, to.z - from.z).length()
	var min_d := float(trap_cfg.get("minThrowDistance", 1.0))
	var max_d := float(trap_cfg.get("maxThrowDistance", 8.0))
	if dist < min_d or dist > max_d:
		return false

	# 捕兽夹是免费工具，不花诡石
	trap_from = from
	trap_to = to
	trap_state = STATE_WAITING
	_wait_elapsed = 0.0
	_bite_timer = game.rng.range_f(
		float(trap_cfg.get("minBiteDelay", 6.0)),
		float(trap_cfg.get("maxBiteDelay", 14.0))
	)
	game.bus().call("emit", Events.TRAP_THROWN, {"id": "trap", "from": from, "to": to})
	return true


## 拉回。只能在咬钩后调用。诡物会被拖向光圈。
func reel() -> bool:
	if trap_state != STATE_SPRUNG:
		return false
	trap_state = STATE_REELED
	_reel_progress = 0.0
	return true


## 补刀刨尸。只能在拉回完成后调用。获得诡石。
func finish() -> bool:
	if trap_state != STATE_REELED:
		return false
	# 规则：必须已拉回到手边。补刀与光圈无关，只看拉回进度。
	if _reel_progress < 1.0:
		return false

	var monster_def: Dictionary = game.data().call("monster", trap_monster_kind)
	var reward := float(monster_def.get("guishi", 0.0))
	# 先入账，再发击杀事件。事件只用于通知其他模块（表现层、统计），
	# 入账由这里负责——否则 _on_monster_killed 会因 id 是 trap_prey 而跳过，
	# 导致补刀拿不到诡石。
	add(reward)
	game.bus().call("emit", Events.MONSTER_KILLED, {
		"id": "trap_prey",
		"kind": trap_monster_kind,
		"pos": trap_monster_pos,
		"guishi": reward,
	})
	game.bus().call("emit", Events.TRAP_CLEARED, {"id": "trap", "guishi": reward})

	# 咬钩后补刀才损耐久；夹子免费，坏了立刻换新，不让玩家卡死
	trap_durability -= 1
	if trap_durability <= 0:
		game.bus().call("emit", Events.TRAP_EXPIRED, {"id": "trap", "reason": "worn"})
		replace()
	_reset_trap()
	return true


## 换新捕兽夹（免费）。损坏或手动点击时补满耐久。
func replace() -> void:
	trap_durability = trap_max_durability


# ---------- 内部 ----------

func _tick_waiting(dt: float) -> void:
	_bite_timer -= dt
	_wait_elapsed += dt
	var eco: Dictionary = game.data().call("cfg", "economy")
	var trap_cfg: Dictionary = eco.get("trap", {})
	var max_wait := float(trap_cfg.get("maxWait", 30.0))

	# 超时落空：从抛夹起算，超过 maxWait 还没咬钩。
	# 这个判断必须在咬钩延迟之前——否则延迟走完时必然咬钩，超时永远不会触发。
	if _wait_elapsed >= max_wait:
		game.bus().call("emit", Events.TRAP_EXPIRED, {"id": "trap", "reason": "timeout"})
		_reset_trap()
		return

	if _bite_timer > 0.0:
		return

	# 随机挑一个可捕获的诡物
	var trappable: Array = eco.get("trappable", [])
	if trappable.is_empty():
		game.bus().call("emit", Events.TRAP_EXPIRED, {"id": "trap", "reason": "empty"})
		_reset_trap()
		return
	trap_monster_kind = str(game.rng.pick(trappable))
	trap_monster_pos = trap_to
	trap_state = STATE_SPRUNG
	game.bus().call("emit", Events.TRAP_SPRUNG, {"id": "trap", "monsterKind": trap_monster_kind})


func _tick_sprung(_dt: float) -> void:
	# 咬钩后等着玩家拉回；超时不处理（保持 sprung，由玩家决定）
	pass


func _tick_reeled(dt: float) -> void:
	var eco: Dictionary = game.data().call("cfg", "economy")
	var trap_cfg: Dictionary = eco.get("trap", {})
	var reel_time := float(trap_cfg.get("reelTime", 1.5))
	if reel_time <= 0.0:
		_reel_progress = 1.0
	else:
		_reel_progress = minf(_reel_progress + dt / reel_time, 1.0)
	# 沿直线把诡物从落点拖向起点（人在光圈内）
	trap_monster_pos = trap_to.lerp(trap_from, _reel_progress)
	game.bus().call("emit", Events.TRAP_REELED, {"id": "trap", "pos": trap_monster_pos})


func _reset_trap() -> void:
	trap_state = STATE_IDLE
	trap_monster_kind = ""
	trap_monster_pos = Vector3.ZERO
	_bite_timer = 0.0
	_wait_elapsed = 0.0
	_reel_progress = 0.0


func _on_monster_killed(payload: Dictionary) -> void:
	# 捕兽夹自己发的击杀已在 finish 里结算，避免重复入账
	if str(payload.get("id", "")) == "trap_prey":
		return
	var reward := float(payload.get("guishi", 0.0))
	var sites: Object = game.call("service", Services.SITES)
	if sites != null:
		reward *= maxf(float(sites.call("modifier", "guishiMul")), 0.1)
	if reward > 0.0:
		add(reward)
