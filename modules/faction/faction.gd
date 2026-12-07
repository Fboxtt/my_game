class_name FactionModule
extends Module
## 家族与商会：家族上缴、监军目击、商会情报与诡物悬赏。
##
## 上缴按配置的天数倒计时推进：初始化给 tributeEveryDays，到期当天可缴；
## 到期后跨入下一天仍未缴，则记一次漏缴并扣声望，再开启下一轮倒计时。
## 声望、情报与悬赏都通过既有的经济 / 诡潮服务结算，不直接引用别的模块。
##
## 对外服务：Services.FACTION
##   reputation / add_reputation / days_to_tribute / tribute_due / tribute_missed
##   last_tribute_day / pay_tribute / witness / buy_intel
##   bounty_progress / claim_bounty / claimed
## 发出事件：faction.tributePaid / faction.reputationChanged
##           faction.intelBought / faction.bountyClaimed
## 订阅事件：day.started / monster.killed
## 数值来自 data/config/faction.json。

## 当前声望
var _reputation: int = 0
## 本轮距离上缴到期还有几天（0 表示已到期）
var _days_to_tribute: int = 3
## 累计漏缴次数
var _tribute_missed: int = 0
## 最后一次成功上缴的天数（没缴过为 0）
var _last_tribute_day: int = 0
## 本轮是否已经上缴
var _paid_this_cycle: bool = false
## 模块记录的当前天数
var _day: int = 1

## 配置缓存（不进存档）
var _cfg: Dictionary = {}
## 悬赏定义：monsterKind -> {required, reward}（不进存档）
var _bounties: Dictionary = {}
## 各类诡物累计击杀数
var _kills: Dictionary = {}
## 悬赏是否已领取
var _claimed: Dictionary = {}


func _init() -> void:
	module_name = Services.FACTION


func setup(p_game: Object) -> void:
	super.setup(p_game)
	p_game.register_service(Services.FACTION, self)

	_cfg = p_game.data().call("cfg", "faction")
	_reputation = 0
	_tribute_missed = 0
	_last_tribute_day = 0
	_paid_this_cycle = false
	_day = maxi(1, _current_day())
	_days_to_tribute = maxi(1, int(_cfg.get("tributeEveryDays", 3)))

	_bounties.clear()
	_kills.clear()
	_claimed.clear()
	var list: Array = _cfg.get("bounties", [])
	for entry: Variant in list:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var def: Dictionary = entry
		var kind := str(def.get("monsterKind", ""))
		if kind.is_empty() or _bounties.has(kind):
			continue
		_bounties[kind] = {
			"required": maxi(0, int(def.get("required", 0))),
			"reward": maxf(0.0, float(def.get("reward", 0.0))),
		}
		_kills[kind] = 0
		_claimed[kind] = false

	p_game.bus().call("on", Events.DAY_STARTED, _on_day_started)
	p_game.bus().call("on", Events.MONSTER_KILLED, _on_monster_killed)


func tick(_dt: float) -> void:
	pass


# ---------- 对外服务：声望 ----------

## 当前声望。
func reputation() -> int:
	return _reputation


## 增减声望；delta 为 0 时什么也不做（不发事件）。
func add_reputation(delta: int) -> void:
	if delta == 0:
		return
	_set_rep(_reputation + delta, delta)


## 统一写入声望并发布变动事件。
func _set_rep(value: int, delta: int) -> void:
	_reputation = value
	game.bus().call("emit", Events.FACTION_REPUTATION, {
		"value": _reputation, "delta": delta,
	})


# ---------- 对外服务：家族上缴 ----------

## 距离到期还剩几天（到期后为 0）。
func days_to_tribute() -> int:
	return maxi(_days_to_tribute, 0)


## 是否已到上缴日且本轮还没缴。
func tribute_due() -> bool:
	return _days_to_tribute <= 0 and not _paid_this_cycle


## 累计漏缴次数。
func tribute_missed() -> int:
	return _tribute_missed


## 最后一次成功上缴的天数，没缴过为 0。
func last_tribute_day() -> int:
	return _last_tribute_day


## 到期上缴：扣诡石、加声望、重置计时并发布上缴事件。
func pay_tribute() -> bool:
	if not tribute_due():
		return false
	var eco: Object = game.call("service", Services.ECONOMY)
	if eco == null:
		return false
	var amount := maxf(0.0, float(_cfg.get("tributeAmount", 12.0)))
	if not bool(eco.call("spend", amount)):
		return false

	_paid_this_cycle = true
	_days_to_tribute = maxi(1, int(_cfg.get("tributeEveryDays", 3)))
	_last_tribute_day = _current_day()
	add_reputation(int(_cfg.get("tributeRepGain", 2)))
	game.bus().call("emit", Events.FACTION_TRIBUTE_PAID, {
		"amount": amount, "day": _last_tribute_day,
	})
	return true


## 订阅 day.started：推进倒计时；到期日当天允许缴，次日仍未缴则记漏缴。
func _on_day_started(payload: Dictionary) -> void:
	_day = maxi(1, int(payload.get("day", _day + 1)))
	if _days_to_tribute > 0:
		_days_to_tribute -= 1
		_paid_this_cycle = false
		return
	# 倒计时已为 0：上一个到期日结束，此时检查是否已经上缴
	if not _paid_this_cycle:
		_tribute_missed += 1
		add_reputation(-int(_cfg.get("missedRepLoss", 5)))
	_paid_this_cycle = false
	_days_to_tribute = maxi(1, int(_cfg.get("tributeEveryDays", 3)))


# ---------- 对外服务：监军目击 ----------

## 监军目击一个行为并据此加减声望；未知行为返回 false 且不改声望。
func witness(action: String) -> bool:
	var delta: int = 0
	match action:
		"pay", "sacrifice", "trade":
			delta = 1
		"neglect", "cheat":
			delta = -2
		_:
			return false
	add_reputation(delta)
	return true


# ---------- 对外服务：商会情报 ----------

## 花 intelCost 诡石买未来 intelWaves 夜的诡潮预告。
## 拿不到诡潮 / 经济服务时返回空数组且不扣钱；钱不够同样返回空。
func buy_intel() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var waves: Object = game.call("service", Services.WAVES)
	var eco: Object = game.call("service", Services.ECONOMY)
	if waves == null or eco == null:
		return out
	var cost := maxf(0.0, float(_cfg.get("intelCost", 5.0)))
	if not bool(eco.call("spend", cost)):
		return out
	var raw: Array = waves.call("preview_next", int(_cfg.get("intelWaves", 2)))
	for row: Variant in raw:
		if row is Dictionary:
			out.append(row)
	game.bus().call("emit", Events.FACTION_INTEL, {
		"kind": "wave", "cost": cost,
	})
	return out


# ---------- 对外服务：诡物悬赏 ----------

## 某类诡物的累计击杀数（未登记的悬赏返回 0）。
func bounty_progress(kind: String) -> int:
	return int(_kills.get(kind, 0))


## 某悬赏是否已领取。
func claimed(kind: String) -> bool:
	return bool(_claimed.get(kind, false))


## 达标且未领取时领奖：入账并发布领取事件；一项只能领一次。
func claim_bounty(kind: String) -> bool:
	if not _bounties.has(kind) or claimed(kind):
		return false
	var def: Dictionary = _bounties[kind]
	var required := int(def.get("required", 0))
	if required <= 0 or bounty_progress(kind) < required:
		return false
	var eco: Object = game.call("service", Services.ECONOMY)
	if eco == null:
		return false
	var reward := float(def.get("reward", 0.0))
	eco.call("add", reward)
	_claimed[kind] = true
	game.bus().call("emit", Events.FACTION_BOUNTY, {
		"monsterKind": kind, "reward": reward,
	})
	return true


## 订阅 monster.killed：按载荷 kind 累计悬赏进度。
func _on_monster_killed(payload: Dictionary) -> void:
	var kind := str(payload.get("kind", ""))
	if kind.is_empty() or not _bounties.has(kind):
		return
	_kills[kind] = int(_kills.get(kind, 0)) + 1


# ---------- 内部 ----------

## 事件载荷里的天数取游戏时钟；无时钟时用 1。
func _current_day() -> int:
	if game != null and game.clock != null:
		return maxi(1, int(game.clock.day))
	return 1
