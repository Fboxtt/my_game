class_name MindModule
extends Module
## 理智与士气：个体看理智，群体看士气。
##
## 设计依据 docs/CHARACTER_STATS.md 第 3 节与 8.3 节：
##   - 理智是状态量，上限由精神决定（growth.derived_of(who, "maxSanity")）
##   - 黑暗 -1.5/秒、光圈内 +2/秒；阈值清醒/动摇/幻觉/恐慌，归零疯狂
##   - 疯狂永久扣 5 点精神；士气是群体的理智
##
## 对外服务：Services.MIND
## 取用服务：player（安全圈/死亡判定）、growth（理智上限、疯狂扣精神）
## 发出事件：sanity.changed / sanity.threshold / sanity.broken / morale.changed
## 订阅事件：player.charmed / monster.killed / player.hurt

## tick 的事件节流粒度：累计到 0.25 理智才落一次变化。
const TICK_QUANTUM: float = 0.25

var _cfg: Dictionary = {}
## who -> 当前理智
var _san: Dictionary = {}
## who -> 当前阈值档名
var _bands: Dictionary = {}
## who -> 本次归零是否已经发过疯狂（恢复到 resetAfterBreak 后清除）
var _broken: Dictionary = {}
## who -> tick 累计的未落地理智变化
var _tick_accum: Dictionary = {}
## group -> 当前士气
var _morale: Dictionary = {}


func _init() -> void:
	module_name = Services.MIND


func setup(game_obj: Object) -> void:
	super.setup(game_obj)
	game.register_service(Services.MIND, self)
	_cfg = game.data().call("cfg", "mind")
	_san.clear()
	_bands.clear()
	_broken.clear()
	_tick_accum.clear()
	_morale.clear()
	var bus: Node = game.bus()
	bus.call("on", Events.PLAYER_CHARMED, _on_player_charmed)
	bus.call("on", Events.MONSTER_KILLED, _on_monster_killed)
	bus.call("on", Events.PLAYER_HURT, _on_player_hurt)


# ---------- 理智 ----------

func san(who: String) -> float:
	if not _san.has(who):
		_san[who] = san_max(who)
	return float(_san[who])


## 上限优先取成长模块的派生值；没有成长服务或派生值为 0 时用配置默认。
func san_max(who: String) -> float:
	var growth: Object = game.call("service", Services.GROWTH)
	if growth != null and growth.has_method("derived_of"):
		var derived := float(growth.call("derived_of", who, "maxSanity"))
		if derived > 0.0:
			return derived
	return float(_cfg.get("sanityMaxDefault", 100.0))


## 直接设置理智（带原因），只有数值真的变了才发事件。
func set_san(who: String, value: float, reason: String) -> void:
	_ensure(who)
	var next := clampf(value, 0.0, san_max(who))
	var old := float(_san[who])
	if is_equal_approx(old, next):
		return
	_san[who] = next
	game.bus().call("emit", Events.SANITY_CHANGED, {
		"who": who, "delta": next - old, "san": next, "reason": reason,
	})
	var band := _compute_band(who)
	var prev := str(_bands[who])
	if band != prev:
		_bands[who] = band
		game.bus().call("emit", Events.SANITY_THRESHOLD, {
			"who": who, "band": band, "prev": prev,
		})
	if next <= 0.0:
		_break_sanity(who)
	elif bool(_broken[who]) and next >= float(_cfg.get("resetAfterBreak", 20.0)):
		_broken[who] = false


func drain(who: String, amount: float, reason: String) -> bool:
	if amount <= 0.0:
		return false
	var before := san(who)
	var next := maxf(0.0, before - amount)
	if is_equal_approx(before, next):
		return false
	set_san(who, next, reason)
	return true


## 恢复理智。基类 Module.restore(Dictionary) -> void 的签名不可改成 bool，
## 因此这里用可选参数兼容两种职责；需要布尔返回值时用 restore_san()。
func restore(who: Variant = null, amount: float = 0.0, reason: String = "") -> void:
	if typeof(who) == TYPE_DICTIONARY:
		super.restore(who)
		return
	restore_san(str(who), amount, reason)


## restore(who, amount, reason) 的布尔版本：只有真的产生变化才返回 true。
func restore_san(who: String, amount: float, reason: String) -> bool:
	if amount <= 0.0:
		return false
	var before := san(who)
	var next := minf(san_max(who), before + amount)
	if is_equal_approx(before, next):
		return false
	set_san(who, next, reason)
	return true


## 归零时只发一次 sanity.broken，并永久扣精神。
func _break_sanity(who: String) -> void:
	if bool(_broken[who]):
		return
	_broken[who] = true
	game.bus().call("emit", Events.SANITY_BROKEN, {"who": who})
	var growth: Object = game.call("service", Services.GROWTH)
	if growth != null and growth.has_method("add_attr"):
		growth.call("add_attr", who, "spi", -float(_cfg.get("madnessSpiritLoss", 5.0)), "madness")


# ---------- 阈值效果（只针对 player） ----------

func band_of(who: String) -> String:
	if not _san.has(who):
		_san[who] = san_max(who)
	return _compute_band(who)


func _compute_band(who: String) -> String:
	var value := san(who)
	if value <= 0.0:
		return "疯狂"
	var cap := san_max(who)
	if cap <= 0.0:
		return "清醒"
	var ratio := clampf(value / cap, 0.0, 1.0)
	var result := "清醒"
	for entry: Variant in _cfg.get("bands", []):
		var band: Dictionary = entry
		if ratio >= float(band.get("min", 0.0)):
			result = str(band.get("name", result))
			break
	return result


func _effect() -> Dictionary:
	var effects: Dictionary = _cfg.get("thresholdEffects", {})
	return effects.get(band_of("player"), {})


func vision_mul() -> float:
	return float(_effect().get("visionMul", 1.0))


func perception_mul() -> float:
	return float(_effect().get("perceptionMul", 1.0))


func is_chaos() -> bool:
	return bool(_effect().get("chaos", false))


func build_fail_chance() -> float:
	return float(_effect().get("buildFailChance", 0.0))


func is_phantom_active() -> bool:
	return bool(_effect().get("phantom", false))


# ---------- 每步推进 ----------

## 光圈内 +fireRestorePerSec/秒，圈外 -darkDrainPerSec/秒；玩家死亡不处理。
## 按 TICK_QUANTUM 累计后落地，tick(1.0) 的变化量可精确预测。
func tick(dt: float) -> void:
	if dt <= 0.0:
		return
	var player: Object = game.call("service", Services.PLAYER)
	if player == null:
		return
	if player.has_method("is_dead") and bool(player.call("is_dead")):
		return
	var safe := player.has_method("is_safe") and bool(player.call("is_safe"))
	var rate := float(_cfg.get("fireRestorePerSec", 2.0)) if safe else -float(_cfg.get("darkDrainPerSec", 1.5))
	var acc := float(_tick_accum.get("player", 0.0)) + rate * dt
	while absf(acc) >= TICK_QUANTUM:
		if acc > 0.0:
			restore_san("player", TICK_QUANTUM, "fire")
			acc -= TICK_QUANTUM
		else:
			drain("player", TICK_QUANTUM, "dark")
			acc += TICK_QUANTUM
	_tick_accum["player"] = acc


# ---------- 士气 ----------

func morale(group: String) -> float:
	return float(_morale.get(group, float(_cfg.get("moraleDefault", 50.0))))


func add_morale(group: String, delta: float) -> void:
	if is_equal_approx(delta, 0.0):
		return
	var next := morale(group) + delta
	_morale[group] = next
	game.bus().call("emit", Events.MORALE_CHANGED, {
		"group": group, "delta": delta, "morale": next,
	})


func morale_mul(group: String) -> float:
	var value := morale(group)
	if value > float(_cfg.get("moraleHigh", 80.0)):
		return float(_cfg.get("moraleMulHigh", 1.1))
	if value < float(_cfg.get("moraleLow", 40.0)):
		return float(_cfg.get("moraleMulLow", 0.8))
	return 1.0


# ---------- 事件 ----------

func _on_player_charmed(_payload: Dictionary) -> void:
	drain("player", float(_cfg.get("charmDrain", 5.0)), "charmed")


func _on_monster_killed(_payload: Dictionary) -> void:
	add_morale("site", float(_cfg.get("moraleOnKill", 1.0)))


func _on_player_hurt(_payload: Dictionary) -> void:
	add_morale("site", float(_cfg.get("moraleOnHurt", -2.0)))


# ---------- 内部 ----------

func _ensure(who: String) -> void:
	if not _san.has(who):
		_san[who] = san_max(who)
	if not _bands.has(who):
		_bands[who] = _compute_band(who)
	if not _broken.has(who):
		_broken[who] = false
