extends "res://tests/testkit.gd"
## 坊市模块自测：每日库存、买卖、鉴定收费、声望折扣、跨天刷新与事件载荷。

func _run() -> void:
	_test_service_and_config()
	_test_buy()
	_test_no_money()
	_test_sell()
	_test_appraise()
	_test_discount_and_cap()
	_test_day_refresh()
	_test_event_contract()


## 测试用配置：两种货物，便于精确核对价格与库存。
func _test_cfg(price: float = 10.0, daily: int = 3) -> Dictionary:
	return {
		"stock": [
			{"itemId": "mushroom_seed", "price": price, "daily": daily},
			{"itemId": "ghost_skin", "price": price * 2.0, "daily": daily},
		],
		"sellMultiplier": 0.5,
		"appraiseCost": 1.0,
		"reputationPerTrade": 1,
		"discountPerRep": 0.01,
		"maxDiscount": 0.2,
		"grades": {"mushroom_seed": "white", "ghost_skin": "green"},
	}


func _make_market(cfg: Dictionary = {}, guishi: float = 100.0) -> Object:
	var eco := FakeEconomy.new()
	eco.guishi = guishi
	var items := FakeItems.new()
	for id: String in [
		"mushroom_seed", "stone_vein_seed", "wenshanxiang", "snow_lotus",
		"ghost_skin", "ghost_eye", "mourning_lantern", "glass_doll", "heaven_stone",
	]:
		items.add_def(id, {})
	var overrides: Dictionary = {}
	if not cfg.is_empty():
		overrides["market"] = cfg
	return make_game([MarketModule.new()], {
		Services.ECONOMY: eco,
		Services.ITEMS: items,
	}, 1, overrides)


func _count_in(snapshot: Array[Dictionary], item_id: String) -> int:
	for row: Dictionary in snapshot:
		if str(row.get("itemId", "")) == item_id:
			return int(row.get("count", 0))
	return 0


func _check_payload(payload: Dictionary, event: String, label: String) -> void:
	var complete := true
	for field: String in Events.fields_of(event):
		if not payload.has(field):
			complete = false
	check(complete, label)


func _test_service_and_config() -> void:
	print("=== 坊市：服务与真实配置 ===")
	var game := _make_market()
	var market: Object = game.call("service", Services.MARKET)
	check(market != null, "market 服务已注册")
	var snap: Array[Dictionary] = market.call("stock")
	check(snap.size() == 9, "真实配置上架 9 种货物")
	check(_count_in(snap, "mushroom_seed") == 5, "猴头菇种子每日库存 5")
	check(_count_in(snap, "heaven_stone") == 1, "天道石每日库存 1")
	check(is_equal_approx(float(snap[0].get("price", -1.0)), 2.0), "库存快照带当前价格")
	check(is_equal_approx(float(market.call("price_of", "mushroom_seed")), 2.0), "初始买价无折扣")
	check(int(market.call("reputation")) == 0, "初始声望 0")
	var eco: Object = game.call("service", Services.ECONOMY)
	eco.set("guishi", 0.0)
	check(str(market.call("appraise", "ghost_eye")).is_empty(), "钱不够时鉴定返回空串")


func _test_buy() -> void:
	print("=== 坊市：买入与库存不足 ===")
	var game := _make_market(_test_cfg(10.0, 2), 100.0)
	var market: Object = game.call("service", Services.MARKET)
	var eco: Object = game.call("service", Services.ECONOMY)
	var items: Object = game.call("service", Services.ITEMS)
	var purchased: Array = []
	bus().call("on", Events.MARKET_PURCHASED, func(p: Dictionary) -> void: purchased.append(p))

	check(bool(market.call("buy", "mushroom_seed")), "买入成功")
	check(is_equal_approx(float(eco.call("get_guishi")), 90.0), "扣除诡石 10")
	check(int(items.call("count_of", "mushroom_seed")) == 1, "物品入库 1 件")
	var snap: Array[Dictionary] = market.call("stock")
	check(_count_in(snap, "mushroom_seed") == 1, "当日库存减 1")
	check(int(market.call("reputation")) == 1, "声望 +1")
	check(purchased.size() == 1, "发出一次 market.purchased")
	_check_payload(purchased[0], Events.MARKET_PURCHASED, "购买事件载荷字段齐全")
	check(is_equal_approx(float((purchased[0] as Dictionary).get("cost", -1.0)), 10.0), "事件带成交价")

	check(bool(market.call("buy", "mushroom_seed")), "再买一件成功")
	snap = market.call("stock")
	check(_count_in(snap, "mushroom_seed") == 0, "库存归零")
	check(not bool(market.call("buy", "mushroom_seed")), "库存不足时买入失败")
	check(is_equal_approx(float(eco.call("get_guishi")), 80.1), "失败不扣款（第二次成交价 9.9）")
	check(purchased.size() == 2, "失败不发事件")
	check(not bool(market.call("buy", "unknown_item")), "未上架物品不能买")


func _test_no_money() -> void:
	print("=== 坊市：钱不够 ===")
	var game := _make_market(_test_cfg(10.0, 3), 0.0)
	var market: Object = game.call("service", Services.MARKET)
	var items: Object = game.call("service", Services.ITEMS)
	var purchased: Array = []
	bus().call("on", Events.MARKET_PURCHASED, func(p: Dictionary) -> void: purchased.append(p))
	check(not bool(market.call("buy", "mushroom_seed")), "钱不够时买入失败")
	var snap: Array[Dictionary] = market.call("stock")
	check(_count_in(snap, "mushroom_seed") == 3, "库存未变")
	check(int(items.call("count_of", "mushroom_seed")) == 0, "未发放物品")
	check(purchased.is_empty(), "未发购买事件")


func _test_sell() -> void:
	print("=== 坊市：卖出 ===")
	var game := _make_market(_test_cfg(10.0, 3), 10.0)
	var market: Object = game.call("service", Services.MARKET)
	var eco: Object = game.call("service", Services.ECONOMY)
	var items: Object = game.call("service", Services.ITEMS)
	items.call("grant", "ghost_skin")
	var sold: Array = []
	bus().call("on", Events.MARKET_SOLD, func(p: Dictionary) -> void: sold.append(p))

	check(bool(market.call("sell", "ghost_skin")), "卖出成功")
	check(int(items.call("count_of", "ghost_skin")) == 0, "物品从库存移除")
	check(is_equal_approx(float(eco.call("get_guishi")), 20.0), "按基准价 20 × 0.5 入账 10")
	check(sold.size() == 1, "发出一次 market.sold")
	_check_payload(sold[0], Events.MARKET_SOLD, "出售事件载荷字段齐全")
	check(is_equal_approx(float((sold[0] as Dictionary).get("earning", -1.0)), 10.0), "事件带收入")
	check(not bool(market.call("sell", "ghost_skin")), "无库存时出售失败")
	check(sold.size() == 1, "失败不发事件")
	check(not bool(market.call("sell", "unknown_item")), "未上架物品不能出售")


func _test_appraise() -> void:
	print("=== 坊市：鉴定收费与事件 ===")
	var game := _make_market(_test_cfg(), 10.0)
	var market: Object = game.call("service", Services.MARKET)
	var eco: Object = game.call("service", Services.ECONOMY)
	var appraised: Array = []
	bus().call("on", Events.ITEM_APPRAISED, func(p: Dictionary) -> void: appraised.append(p))

	check(str(market.call("appraise", "mushroom_seed")) == "white", "鉴定返回配置品级")
	check(is_equal_approx(float(eco.call("get_guishi")), 9.0), "鉴定扣费 1")
	check(appraised.size() == 1, "发出一次 item.appraised")
	_check_payload(appraised[0], Events.ITEM_APPRAISED, "鉴定事件载荷字段齐全")
	check(str((appraised[0] as Dictionary).get("grade", "")) == "white", "事件带品级")
	check(str(market.call("appraise", "unknown_item")).is_empty(), "未登记品级返回空串")
	check(is_equal_approx(float(eco.call("get_guishi")), 9.0), "未登记品级不收费")
	eco.set("guishi", 0.0)
	check(str(market.call("appraise", "ghost_skin")).is_empty(), "钱不够鉴定返回空串")
	check(appraised.size() == 1, "钱不够不发事件")


func _test_discount_and_cap() -> void:
	print("=== 坊市：声望折扣与封顶 ===")
	var game := _make_market(_test_cfg(10.0, 100), 1000.0)
	var market: Object = game.call("service", Services.MARKET)
	var eco: Object = game.call("service", Services.ECONOMY)
	var items: Object = game.call("service", Services.ITEMS)
	var purchased: Array = []
	var sold: Array = []
	bus().call("on", Events.MARKET_PURCHASED, func(p: Dictionary) -> void: purchased.append(p))
	bus().call("on", Events.MARKET_SOLD, func(p: Dictionary) -> void: sold.append(p))

	check(is_equal_approx(float(market.call("price_of", "mushroom_seed")), 10.0), "0 声望无折扣")
	# 成交价在加声望之前结算：第 n 次的单价 = 10 * (1 - 0.01 * (n-1))
	for i: int in range(5):
		check(bool(market.call("buy", "mushroom_seed")), "第 %d 次购买成功" % (i + 1))
	check(int(market.call("reputation")) == 5, "累计声望 5")
	check(is_equal_approx(float(market.call("price_of", "mushroom_seed")), 9.5), "5 声望买价 9.5")
	check(bool(market.call("buy", "mushroom_seed")), "第 6 次购买成功")
	check(is_equal_approx(float((purchased[5] as Dictionary).get("cost", -1.0)), 9.5), "成交价按购买前声望计算")

	market.set("_reputation", 100)
	check(is_equal_approx(float(market.call("price_of", "mushroom_seed")), 8.0), "折扣封顶 20%")
	items.call("grant", "ghost_skin")
	check(bool(market.call("sell", "ghost_skin")), "封顶声望下卖出成功")
	check(is_equal_approx(float((sold[0] as Dictionary).get("earning", -1.0)), 12.0), "出售加成同样封顶 20%")
	check(is_equal_approx(float(eco.call("get_guishi")), 1000.0
		- (10.0 + 9.9 + 9.8 + 9.7 + 9.6 + 9.5) + 12.0), "账本与折扣/加成一致")


func _test_day_refresh() -> void:
	print("=== 坊市：跨天刷新 ===")
	var game := _make_market(_test_cfg(10.0, 1), 100.0)
	var market: Object = game.call("service", Services.MARKET)
	check(bool(market.call("buy", "mushroom_seed")), "买走当日唯一一件")
	var snap: Array[Dictionary] = market.call("stock")
	check(_count_in(snap, "mushroom_seed") == 0, "售罄")

	bus().call("emit", Events.DAY_STARTED, {"day": 2})
	snap = market.call("stock")
	check(_count_in(snap, "mushroom_seed") == 1, "跨天补货")
	check(_count_in(snap, "ghost_skin") == 1, "所有货物都补货")
	check(int(market.call("reputation")) == 1, "跨天保留声望")
	check(bool(market.call("buy", "mushroom_seed")), "补货后可再买")


func _test_event_contract() -> void:
	print("=== 坊市：事件字段契约 ===")
	check(Events.fields_of(Events.MARKET_PURCHASED).size() == 2, "购买事件登记 2 个字段")
	check(Events.fields_of(Events.MARKET_SOLD).size() == 2, "出售事件登记 2 个字段")
	check(Events.fields_of(Events.ITEM_APPRAISED).size() == 2, "鉴定事件登记 2 个字段")
