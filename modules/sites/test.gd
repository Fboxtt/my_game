extends "res://tests/testkit.gd"
## 多站点模块自测：站点列表、查询、旅行条件、事件载荷、倍率、冷却与访问次数。
## 用 FakeEconomy 替代真经济模块；bus() 的订阅一律在 make_game 之后建立。

const SitesModuleScript = preload("res://modules/sites/sites.gd")

func _run() -> void:
	_test_list_and_info()
	_test_failed_travels()
	_test_success_travel_and_event()
	_test_modifiers()
	_test_cooldown_and_visits()
	_test_day_clamp_and_cheap_site()


## 构造一个带假经济服务的游戏；make_game 会 reset bus。
func _make(guishi: float = 100.0) -> Object:
	var eco := FakeEconomy.new()
	eco.guishi = guishi
	return make_game([SitesModuleScript.new()], {Services.ECONOMY: eco})


func _test_list_and_info() -> void:
	print("=== 站点：列表与查询 ===")
	var game := _make()
	var sites: Object = game.call("service", Services.SITES)
	check(sites != null, "sites 服务已注册")                                              # 1

	var list: Array = sites.call("sites")
	check(list.size() == 4, "站点列表含 4 个站点")                                        # 2
	var ids: Array[String] = []
	for def: Dictionary in list:
		ids.append(str(def.get("id", "")))
	check(ids == ["site37", "site12", "site58", "site76"], "站点顺序与配置一致")          # 3
	check(str(sites.call("current")) == "site37", "初始站点为 site37")                    # 4

	var cur: Dictionary = sites.call("current_info")
	check(str(cur.get("id", "")) == "site37", "current_info 返回当前站点 id")            # 5
	check(str(cur.get("name", "")) == "37号站点", "初始站点名称正确")                     # 6

	var s12: Dictionary = sites.call("site_info", "site12")
	check(not s12.is_empty(), "site_info 能取到已知站点")                                 # 7
	check(str(s12.get("name", "")) == "天坑峡谷", "site12 名称正确")                      # 8
	check(is_equal_approx(float(s12.get("travelCost", -1.0)), 6.0), "site12 旅行花费 6")  # 9
	check(int(s12.get("danger", 0)) > 0, "站点 danger 为正整数")                          # 10
	check((sites.call("site_info", "unknown") as Dictionary).is_empty(), "未知站点返回空字典")  # 11

	# sites() 必须是快照，外部改写不能污染配置
	var first: Dictionary = list[0]
	first["name"] = "被篡改"
	check(str((sites.call("site_info", "site37") as Dictionary).get("name", "")) == "37号站点", "sites() 返回快照")  # 12


func _test_failed_travels() -> void:
	print("=== 站点：失败旅行 ===")
	var game := _make(5.0)
	var sites: Object = game.call("service", Services.SITES)
	var eco: Object = game.call("service", Services.ECONOMY)
	var events: Array = []
	bus().call("on", Events.SITE_ARRIVED, func(p: Dictionary) -> void: events.append(p))

	check(not bool(sites.call("travel_to", "unknown")), "未知站点不能旅行")                # 13
	check(not bool(sites.call("travel_to", "site37")), "当前站点不能重复旅行")             # 14
	check(not bool(sites.call("travel_to", "site58")), "钱不够时旅行失败")                 # 15
	check(is_equal_approx(float(eco.call("get_guishi")), 5.0), "失败旅行不扣钱")           # 16
	check(str(sites.call("current")) == "site37", "失败旅行不切换站点")                    # 17
	check(events.is_empty(), "失败旅行不发事件")                                          # 18
	check(int(sites.call("cooldown_left")) == 0, "失败旅行不触发冷却")                     # 19
	check(int(sites.call("visit_count", "site58")) == 0, "失败旅行不增加访问数")           # 20


func _test_success_travel_and_event() -> void:
	print("=== 站点：成功旅行与事件 ===")
	var game := _make(20.0)
	var sites: Object = game.call("service", Services.SITES)
	var eco: Object = game.call("service", Services.ECONOMY)
	var clock: Clock = game.get("clock")
	var events: Array = []
	bus().call("on", Events.SITE_ARRIVED, func(p: Dictionary) -> void: events.append(p))

	check(bool(sites.call("travel_to", "site12")), "诡石足够时旅行成功")                   # 21
	check(is_equal_approx(float(eco.call("get_guishi")), 14.0), "成功旅行扣 6 诡石")       # 22
	check(str(sites.call("current")) == "site12", "当前站点切换为 site12")                 # 23
	check(int(sites.call("cooldown_left")) == 1, "切换后冷却为 1 天")                      # 24
	check(events.size() == 1, "成功旅行发出一次事件")                                     # 25
	if events.size() > 0:
		var p: Dictionary = events[0]
		check(p.has("siteId") and p.has("name") and p.has("day"), "事件载荷齐全")          # 26
		check(str(p.get("siteId", "")) == "site12", "事件 siteId 正确")                    # 27
		check(str(p.get("name", "")) == "天坑峡谷", "事件 name 正确")                      # 28
		check(int(p.get("day", 0)) == int(clock.day), "事件 day 取自 game.clock.day")      # 29


func _test_modifiers() -> void:
	print("=== 站点：倍率 ===")
	var game := _make()
	var sites: Object = game.call("service", Services.SITES)
	check(is_equal_approx(float(sites.call("modifier", "guishiMul")), 1.0), "site37 诡石倍率 1.0")      # 30
	check(is_equal_approx(float(sites.call("modifier", "monsterMul")), 1.0), "site37 诡物倍率 1.0")    # 31
	check(is_equal_approx(float(sites.call("modifier", "fuelBurnMul")), 1.0), "site37 燃料倍率 1.0")   # 32

	sites.call("travel_to", "site12")
	check(is_equal_approx(float(sites.call("modifier", "guishiMul")), 1.3), "site12 诡石倍率 1.3")      # 33
	check(is_equal_approx(float(sites.call("modifier", "monsterMul")), 1.4), "site12 诡物倍率 1.4")    # 34
	check(is_equal_approx(float(sites.call("modifier", "fuelBurnMul")), 1.2), "site12 燃料倍率 1.2")   # 35
	check(is_equal_approx(float(sites.call("modifier", "noSuchKey")), 1.0), "未知 modifier 返回 1.0")  # 36


func _test_cooldown_and_visits() -> void:
	print("=== 站点：冷却与访问次数 ===")
	var game := _make(100.0)
	var sites: Object = game.call("service", Services.SITES)
	var eco: Object = game.call("service", Services.ECONOMY)
	sites.call("travel_to", "site12")

	check(not bool(sites.call("travel_to", "site58")), "冷却中不能旅行")                   # 37
	check(str(sites.call("current")) == "site12", "冷却中站点不变")                        # 38
	check(int(sites.call("visit_count", "site58")) == 0, "冷却中访问数不变")                # 39
	check(is_equal_approx(float(eco.call("get_guishi")), 94.0), "冷却中旅行不扣钱")         # 40

	bus().call("emit", Events.DAY_STARTED, {"day": 2})
	check(int(sites.call("cooldown_left")) == 0, "跨天后冷却减为 0")                        # 41
	check(bool(sites.call("travel_to", "site58")), "冷却结束后可再次旅行")                  # 42
	check(int(sites.call("cooldown_left")) == 1, "再次旅行后冷却重置为 1")                  # 43
	check(is_equal_approx(float(eco.call("get_guishi")), 82.0), "第二次旅行扣 12 诡石")     # 44

	check(int(sites.call("visit_count", "site12")) == 1, "site12 访问 1 次")                # 45
	check(int(sites.call("visit_count", "site58")) == 1, "site58 访问 1 次")                # 46
	check(int(sites.call("visit_count", "site37")) == 0, "未旅行过的初始站点访问数为 0")    # 47
	var visits: Dictionary = sites.call("visits")
	check(visits.size() == 2, "visits 只记录去过的站点")                                   # 48
	check(int(visits.get("site12", 0)) == 1, "visits 快照带 site12 计数")                  # 49

	check(is_equal_approx(float(sites.call("modifier", "guishiMul")), 1.6), "site58 诡石倍率 1.6")    # 50
	check(is_equal_approx(float(sites.call("modifier", "monsterMul")), 1.7), "site58 诡物倍率 1.7")  # 51
	check(is_equal_approx(float(sites.call("modifier", "fuelBurnMul")), 1.4), "site58 燃料倍率 1.4") # 52


func _test_day_clamp_and_cheap_site() -> void:
	print("=== 站点：冷却下限与坊市 ===")
	var game := _make(20.0)
	var sites: Object = game.call("service", Services.SITES)
	var eco: Object = game.call("service", Services.ECONOMY)

	check(bool(sites.call("travel_to", "site76")), "可旅行到陈家坊市")                      # 53
	check(is_equal_approx(float(eco.call("get_guishi")), 16.0), "坊市旅行扣 4 诡石")        # 54
	check(is_equal_approx(float(sites.call("modifier", "guishiMul")), 0.8), "坊市诡石倍率 0.8")    # 55
	check(is_equal_approx(float(sites.call("modifier", "monsterMul")), 0.7), "坊市诡物倍率 0.7")  # 56
	check(is_equal_approx(float(sites.call("modifier", "fuelBurnMul")), 0.9), "坊市燃料倍率 0.9") # 57

	for i: int in 3:
		bus().call("emit", Events.DAY_STARTED, {"day": i + 2})
	check(int(sites.call("cooldown_left")) == 0, "连续跨天时冷却不低于 0")                  # 58
	check(is_equal_approx(float(eco.call("get_guishi")), 16.0), "跨天不扣诡石")             # 59
	check(int(sites.call("visit_count", "site76")) == 1, "坊市访问次数为 1")                # 60
