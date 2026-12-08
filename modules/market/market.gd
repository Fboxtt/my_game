class_name MarketModule
extends Module
## 坊市：每日货物、买卖、鉴定与声望。
##
## 订阅 day.started 重置当日库存；买卖走 economy 账本与 items 库存，
## 鉴定只查配置里的品级并扣费。声望同时给购买折扣与出售加成，
## 幅度都是 min(maxDiscount, reputation * discountPerRep)，纯确定性计算。
##
## 对外能力（服务名见 core/services.gd）：
##   buy / sell / appraise / stock / price_of / reputation / refresh_stock
## 发出事件：market.purchased / market.sold / item.appraised
## 订阅事件：day.started
##
## 数值来自 data/config/market.json。

var _reputation: int = 0

## 当日剩余库存：itemId -> 数量
var _stock: Dictionary = {}
## 货物展示顺序（按配置顺序，保证快照稳定）
var _stock_order: Array[String] = []
## 配置缓存
var _cfg: Dictionary = {}
var _stock_cfg: Array = []
var _prices: Dictionary = {}
var _daily: Dictionary = {}
var _grades: Dictionary = {}


func _init() -> void:
	module_name = Services.MARKET


func setup(game: Object) -> void:
	super.setup(game)
	game.register_service(Services.MARKET, self)
	_cfg = game.data().call("cfg", "market")
	_stock_cfg = _cfg.get("stock", [])
	for entry: Dictionary in _stock_cfg:
		var id := str(entry.get("itemId", ""))
		if id.is_empty():
			continue
		_prices[id] = maxf(float(entry.get("price", 0.0)), 0.0)
		_daily[id] = maxi(0, int(entry.get("daily", 0)))
		if not _stock_order.has(id):
			_stock_order.append(id)
	var grades: Variant = _cfg.get("grades", {})
	_grades = grades if grades is Dictionary else {}
	refresh_stock()
	game.bus().call("on", Events.DAY_STARTED, _on_day_started)


func tick(_dt: float) -> void:
	pass


# ---------- 对外服务 ----------

## 当日库存快照：[{itemId, price, count}]，price 是含声望折扣的当前买价。
func stock() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for id: String in _stock_order:
		result.append({
			"itemId": id,
			"price": price_of(id),
			"count": int(_stock.get(id, 0)),
		})
	return result


## 当前买价（已含声望折扣）；未上架的物品返回 0。
func price_of(item_id: String) -> float:
	var base := float(_prices.get(item_id, 0.0))
	if base <= 0.0:
		return 0.0
	return base * (1.0 - _reputation_factor())


## 当前声望。
func reputation() -> int:
	return _reputation


## 只读：物品配置里的品级（UI 鉴定面板用）；未登记返回空串。
func grade_of(item_id: String) -> String:
	return str(_grades.get(item_id, ""))


## 重置当日库存为配置的 daily 数量。setup 与 day.started 都会调用。
func refresh_stock() -> void:
	_stock.clear()
	for id: String in _stock_order:
		_stock[id] = int(_daily.get(id, 0))


## 买一件货物：扣当日库存、扣诡石、加声望并发 market.purchased。
func buy(item_id: String) -> bool:
	var count := int(_stock.get(item_id, 0))
	if count <= 0:
		return false
	var cost := price_of(item_id)
	if cost <= 0.0:
		return false
	var eco: Object = game.call("service", Services.ECONOMY)
	var items: Object = game.call("service", Services.ITEMS)
	if eco == null or items == null:
		return false
	if not bool(eco.call("spend", cost)):
		return false
	# 钱已扣但物品发放失败时原路退回，避免玩家凭空损失诡石
	if not bool(items.call("grant", item_id)):
		eco.call("add", cost)
		return false
	_stock[item_id] = count - 1
	_reputation += maxi(0, int(_cfg.get("reputationPerTrade", 0)))
	game.bus().call("emit", Events.MARKET_PURCHASED, {
		"itemId": item_id, "cost": cost,
	})
	return true


## 卖一件库存物品：按基准价 * sellMultiplier * (1 + 声望加成) 入账并发 market.sold。
func sell(item_id: String) -> bool:
	var base := float(_prices.get(item_id, 0.0))
	if base <= 0.0:
		return false
	var eco: Object = game.call("service", Services.ECONOMY)
	var items: Object = game.call("service", Services.ITEMS)
	if eco == null or items == null:
		return false
	if not bool(items.call("take", item_id)):
		return false
	var multiplier := maxf(float(_cfg.get("sellMultiplier", 0.0)), 0.0)
	var earning := base * multiplier * (1.0 + _reputation_factor())
	if earning > 0.0:
		eco.call("add", earning)
	game.bus().call("emit", Events.MARKET_SOLD, {
		"itemId": item_id, "earning": earning,
	})
	return true


## 花 appraiseCost 诡石查品级，成功返回品级并发 item.appraised；
## 钱不够或物品未登记品级时返回空串且不扣费。
func appraise(item_id: String) -> String:
	var grade := str(_grades.get(item_id, ""))
	if grade.is_empty():
		return ""
	var eco: Object = game.call("service", Services.ECONOMY)
	if eco == null:
		return ""
	if not bool(eco.call("spend", maxf(float(_cfg.get("appraiseCost", 0.0)), 0.0))):
		return ""
	game.bus().call("emit", Events.ITEM_APPRAISED, {
		"itemId": item_id, "grade": grade,
	})
	return grade


# ---------- 内部 ----------

## 声望折扣 / 出售加成共用的系数，封顶 maxDiscount。
func _reputation_factor() -> float:
	var per := maxf(float(_cfg.get("discountPerRep", 0.0)), 0.0)
	var cap := clampf(float(_cfg.get("maxDiscount", 0.0)), 0.0, 1.0)
	return minf(cap, float(_reputation) * per)


func _on_day_started(_payload: Dictionary) -> void:
	refresh_stock()
