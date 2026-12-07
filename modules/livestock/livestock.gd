class_name LivestockModule
extends Module
## 养殖与超凡食物链（WP-16 / TASKBOARD_R2 第5节）。
##
## 养殖场可投喂/繁殖/产出/屠宰。变异肉带超凡效果（吃后元素/法则亲和），
## 正常肉无超凡效果。生吃诡物中毒。屠宰有理智代价，命名过的代价更大。
## 变异生物可能被诡异化（风险与收益对等）。
##
## 对外服务：Services.LIVESTOCK
##   create_pen(id, species) / feed(penId, amount) / tick_breeding()
##   collect(penId) / slaughter(penId, count) / eat_meat(kind)
##   pen(penId) / pens() / affinity_of(kind) / affinity_today(kind)
## 发出事件：livestock.fed / livestock.bred / livestock.slaughtered / meat.eaten

var _cfg: Dictionary = {}
var _pens: Dictionary = {}       # penId -> { species, count, feed, age, produceDay }
var _affinity: Dictionary = {}   # 亲和类型 -> 累计值
var _affinity_today: Dictionary = {}  # 亲和类型 -> 今日次数
var _day: int = 1


func _init() -> void:
	module_name = Services.LIVESTOCK


func setup(game_obj: Object) -> void:
	super.setup(game_obj)
	game.register_service(Services.LIVESTOCK, self)
	_cfg = game.data().call("cfg", "livestock")
	_pens.clear()
	_affinity.clear()
	_affinity_today.clear()
	var bus: Node = game.bus()
	bus.call("on", Events.DAY_STARTED, _on_day_started)


func tick(dt: float) -> void:
	pass  # 养殖按天推进，逻辑在 day.started


# ---------- 养殖场 ----------

func create_pen(pen_id: String, species: String) -> bool:
	if pen_id.is_empty() or _pens.has(pen_id):
		return false
	_pens[pen_id] = {
		"species": species, "count": 1, "feed": 1.0, "age": 0,
		"produceDay": 0, "named": false,
	}
	return true


func pen(pen_id: String) -> Dictionary:
	return (_pens.get(pen_id, {}) as Dictionary).duplicate()


func pens() -> Dictionary:
	return _pens.duplicate()


func pen_count() -> int:
	return _pens.size()


## 投喂。amount 消耗粮食，提升饱食。
func feed(pen_id: String, amount: float) -> bool:
	if not _pens.has(pen_id) or amount <= 0.0:
		return false
	var p: Dictionary = _pens[pen_id]
	var cap := float(_cfg.get("penCapacity", 6.0))
	p["feed"] = clampf(float(p["feed"]) + amount, 0.0, cap)
	_pens[pen_id] = p
	game.bus().call("emit", Events.LIVESTOCK_FED, {
		"penId": pen_id, "species": str(p["species"]), "amount": amount,
	})
	return true


## 每日推进：年龄+1、繁殖判定、产出。返回是否有繁殖/产出发生。
func advance_day() -> void:
	var breed: Dictionary = _cfg.get("breeding", {})
	var prod: Dictionary = _cfg.get("production", {})
	for pen_id: String in _pens.keys():
		var p: Dictionary = _pens[pen_id]
		p["age"] = int(p["age"]) + 1
		p["feed"] = maxf(0.0, float(p["feed"]) - float(_cfg.get("feedPerDay", 1.0)))
		var species := str(p["species"])
		# 繁殖
		var interval := int(breed.get("intervalDays", 3))
		var min_age := int(breed.get("minAge", 2))
		var thr := float(breed.get("feedThreshold", 0.6))
		var cap := int(_cfg.get("penCapacity", 6))
		if int(p["age"]) >= min_age and int(p["age"]) % maxi(1, interval) == 0 \
				and float(p["feed"]) >= thr and int(p["count"]) < cap:
			var born := int(breed.get("offspring", 1))
			p["count"] = mini(cap, int(p["count"]) + born)
			game.bus().call("emit", Events.LIVESTOCK_BRED, {
				"penId": pen_id, "species": species, "count": born,
			})
		# 产出（蛋/肉/奶）
		var pd: Dictionary = prod.get(species, {})
		if not pd.is_empty():
			var prod_interval := int(pd.get("intervalDays", 1))
			if int(p["age"]) % maxi(1, prod_interval) == 0:
				p["produceDay"] = _day
		_pens[pen_id] = p


## 收取产出。返回 {item, amount} 或空字典。
func collect(pen_id: String) -> Dictionary:
	if not _pens.has(pen_id):
		return {}
	var p: Dictionary = _pens[pen_id]
	var species := str(p["species"])
	var pd: Dictionary = (_cfg.get("production", {}) as Dictionary).get(species, {})
	if pd.is_empty() or int(p["produceDay"]) != _day:
		return {}
	var result := {
		"item": str(pd.get("item", "")),
		"amount": int(pd.get("amount", 1)) * int(p["count"]),
	}
	p["produceDay"] = 0
	_pens[pen_id] = p
	return result


## 屠宰。kind: normal / mutant / spirit（灵智化命名过的）。
## 返回 { meat, bone, hide, sanityCost }。
func slaughter(pen_id: String, count: int, kind: String = "normal") -> Dictionary:
	if not _pens.has(pen_id) or count <= 0:
		return {}
	var p: Dictionary = _pens[pen_id]
	var actual := mini(count, int(p["count"]))
	if actual <= 0:
		return {}
	p["count"] = int(p["count"]) - actual
	_pens[pen_id] = p
	var s: Dictionary = _cfg.get("slaughter", {})
	var sanity_tbl: Dictionary = (_cfg.get("meat", {}) as Dictionary).get("slaughterSanity", {})
	# 从 ecology 取理智代价分级（数据在 ecology.json），此处兜底
	if sanity_tbl.is_empty():
		sanity_tbl = {"normal": -3, "mutant": -5, "spirit": -8}
	var cost := int(sanity_tbl.get(kind, -3)) * actual
	if bool(p.get("named", false)):
		cost -= 2 * actual  # 命名过的代价更大
	var result := {
		"meat": actual * int(s.get("meatYield", 2)),
		"bone": actual * int(s.get("boneYield", 1)),
		"hide": actual * int(s.get("hideYield", 1)),
		"sanityCost": cost,
		"species": str(p["species"]),
	}
	game.bus().call("emit", Events.LIVESTOCK_SLAUGHTERED, {
		"penId": pen_id, "species": str(p["species"]), "kind": kind, "sanCost": cost,
	})
	return result


## 给养殖场命名（灵智化生物），提高屠宰理智代价。
func name_pen(pen_id: String) -> bool:
	if not _pens.has(pen_id):
		return false
	var p: Dictionary = _pens[pen_id]
	p["named"] = true
	_pens[pen_id] = p
	return true


# ---------- 超凡食物链 ----------

## 吃肉。kind: normal / mutant / ghostEater / rawGhost。
## mutant 需传 effect/bonus（来自 ecology 的 mutants 定义）。
func eat_meat(kind: String, effect: String = "", bonus: int = 0) -> Dictionary:
	var meat: Dictionary = (_cfg.get("meat", {}) as Dictionary).get(kind, {})
	if meat.is_empty():
		return {}
	var result := {"kind": kind, "effect": "", "bonus": 0, "hp": 0, "sanity": 0}
	if kind == "rawGhost":
		result["hp"] = int(meat.get("hp", -10))
		result["sanity"] = int(meat.get("sanity", -5))
	elif kind == "mutant" and effect != "":
		# 每日限次
		var limit := int((_cfg.get("meat", {}) as Dictionary).get("affinityDailyLimit", 3))
		var used := int(_affinity_today.get(effect, 0))
		if used >= limit:
			result["effect"] = "limit"
			return result
		_affinity[effect] = int(_affinity.get(effect, 0)) + bonus
		_affinity_today[effect] = used + 1
		result["effect"] = effect
		result["bonus"] = bonus
	elif kind == "ghostEater":
		var eff := str(meat.get("affinity", "law"))
		var b := int(meat.get("bonus", 2))
		_affinity[eff] = int(_affinity.get(eff, 0)) + b
		result["effect"] = eff
		result["bonus"] = b
	game.bus().call("emit", Events.MEAT_EATEN, {
		"meatKind": kind, "effect": str(result["effect"]), "affinity": int(result["bonus"]),
	})
	return result


## 某类亲和累计值。
func affinity_of(kind: String) -> int:
	return int(_affinity.get(kind, 0))


## 今日某类亲和已用次数。
func affinity_today(kind: String) -> int:
	return int(_affinity_today.get(kind, 0))


func affinity_all() -> Dictionary:
	return _affinity.duplicate()


# ---------- 事件 ----------

func _on_day_started(payload: Dictionary) -> void:
	_day = int(payload.get("day", _day + 1))
	_affinity_today.clear()
	advance_day()
