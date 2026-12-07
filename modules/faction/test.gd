extends "res://tests/testkit.gd"
## 家族与商会模块自测：上缴倒计时、漏缴、监军目击、商会情报与悬赏。
## 依赖用 tests/fakes 的假实现注入；preload 避免依赖脚本类缓存。

const FactionMod = preload("res://modules/faction/faction.gd")
const EcoFake = preload("res://tests/fakes/fake_economy.gd")
const WavesFake = preload("res://tests/fakes/fake_waves.gd")


func _run() -> void:
	_test_initial_state()
	_test_not_due()
	_test_due_and_pay()
	_test_pay_no_money()
	_test_missed_tribute()
	_test_witness()
	_test_intel()
	_test_bounty()
	_test_event_contract()


## 构造干净环境：默认注入经济与诡潮假服务。
func _make(guishi: float = 100.0, with_waves: bool = true, previews: Array = []) -> Object:
	var eco := EcoFake.new()
	eco.guishi = guishi
	var fakes: Dictionary = {Services.ECONOMY: eco}
	if with_waves:
		var waves := WavesFake.new()
		waves.previews = previews
		fakes[Services.WAVES] = waves
	return make_game([FactionMod.new()], fakes)


func _collect(bus_node: Node, event: String, out: Array) -> void:
	bus_node.call("on", event, func(p: Dictionary) -> void: out.append(p))


func _advance_to_due() -> void:
	bus().call("emit", Events.DAY_STARTED, {"day": 2})
	bus().call("emit", Events.DAY_STARTED, {"day": 3})
	bus().call("emit", Events.DAY_STARTED, {"day": 4})


func _check_payload(payload: Dictionary, event: String, label: String) -> void:
	var complete := true
	for field: String in Events.fields_of(event):
		if not payload.has(field):
			complete = false
	check(complete, label)


func _test_initial_state() -> void:
	print("=== 势力：初始状态与真实配置 ===")
	var game := _make()
	var faction: Object = game.call("service", Services.FACTION)
	check(faction != null, "faction 服务已注册")
	check(int(faction.call("reputation")) == 0, "初始声望 0")
	check(int(faction.call("days_to_tribute")) == 3, "初始上缴倒计时 3 天")
	check(not bool(faction.call("tribute_due")), "第一天未到期")
	check(int(faction.call("tribute_missed")) == 0, "初始漏缴 0 次")
	check(int(faction.call("last_tribute_day")) == 0, "初始没有上缴记录")
	check(int(faction.call("bounty_progress", "monkey_ghost")) == 0, "初始猴鬼悬赏进度 0")
	check(int(faction.call("bounty_progress", "flesh_worm")) == 0, "初始肉虫悬赏进度 0")
	check(not bool(faction.call("claimed", "monkey_ghost")), "初始悬赏未领取")
	var cfg: Dictionary = data().call("cfg", "faction")
	check(int(cfg.get("tributeEveryDays", 0)) == 3, "配置 tributeEveryDays=3")
	check(int(cfg.get("tributeAmount", 0)) == 12, "配置 tributeAmount=12")
	check(int(cfg.get("tributeRepGain", 0)) == 2, "配置 tributeRepGain=2")
	check(int(cfg.get("missedRepLoss", 0)) == 5, "配置 missedRepLoss=5")
	check(int(cfg.get("intelCost", 0)) == 5, "配置 intelCost=5")
	check(int(cfg.get("intelWaves", 0)) == 2, "配置 intelWaves=2")
	check(str(cfg.get("inspectorName", "")) == "陈家监军", "配置监军名")
	var bounties: Array = cfg.get("bounties", [])
	check(bounties.size() >= 2, "配置至少两项悬赏")


func _test_not_due() -> void:
	print("=== 势力：未到期不能缴 ===")
	var game := _make(100.0)
	var faction: Object = game.call("service", Services.FACTION)
	var eco: Object = game.call("service", Services.ECONOMY)
	var paid: Array = []
	_collect(bus(), Events.FACTION_TRIBUTE_PAID, paid)

	check(not bool(faction.call("pay_tribute")), "未到期上缴失败")
	check(is_equal_approx(float(eco.call("get_guishi")), 100.0), "失败不扣诡石")
	check(int(faction.call("reputation")) == 0, "失败不加声望")
	check(paid.is_empty(), "失败不发上缴事件")
	bus().call("emit", Events.DAY_STARTED, {"day": 2})
	check(int(faction.call("days_to_tribute")) == 2, "第 2 天倒计时 2")
	check(not bool(faction.call("tribute_due")), "第 2 天仍未到期")
	check(not bool(faction.call("pay_tribute")), "第 2 天不能缴")
	bus().call("emit", Events.DAY_STARTED, {"day": 3})
	check(int(faction.call("days_to_tribute")) == 1, "第 3 天倒计时 1")
	check(not bool(faction.call("tribute_due")), "第 3 天仍未到期")
	check(not bool(faction.call("pay_tribute")), "第 3 天不能缴")
	check(is_equal_approx(float(eco.call("get_guishi")), 100.0), "跨天失败仍不扣钱")


func _test_due_and_pay() -> void:
	print("=== 势力：到期上缴成功 ===")
	var game := _make(100.0)
	var faction: Object = game.call("service", Services.FACTION)
	var eco: Object = game.call("service", Services.ECONOMY)
	var paid: Array = []
	_collect(bus(), Events.FACTION_TRIBUTE_PAID, paid)
	_advance_to_due()

	check(int(faction.call("days_to_tribute")) == 0, "第 4 天倒计时归零")
	check(bool(faction.call("tribute_due")), "第 4 天到期可缴")
	var clock: Object = game.clock
	clock.set("day", 4)
	check(bool(faction.call("pay_tribute")), "到期上缴成功")
	check(is_equal_approx(float(eco.call("get_guishi")), 88.0), "扣 12 诡石")
	check(int(faction.call("reputation")) == 2, "声望 +2")
	check(int(faction.call("last_tribute_day")) == 4, "记录上缴日为第 4 天")
	check(int(faction.call("days_to_tribute")) == 3, "上缴后重置倒计时")
	check(not bool(faction.call("tribute_due")), "缴后不再到期")
	check(not bool(faction.call("pay_tribute")), "同一轮不能重复缴")
	check(paid.size() == 1, "只发一次上缴事件")
	_check_payload(paid[0], Events.FACTION_TRIBUTE_PAID, "上缴事件载荷字段齐全")
	check(is_equal_approx(float((paid[0] as Dictionary).get("amount", -1.0)), 12.0), "事件带金额 12")
	check(int((paid[0] as Dictionary).get("day", -1)) == 4, "事件带时钟天数 4")
	bus().call("emit", Events.DAY_STARTED, {"day": 5})
	check(int(faction.call("tribute_missed")) == 0, "已缴不发漏缴")
	check(int(faction.call("days_to_tribute")) == 2, "已缴后跨天倒计时继续推进")


func _test_pay_no_money() -> void:
	print("=== 势力：钱不够上缴 ===")
	var game := _make(5.0)
	var faction: Object = game.call("service", Services.FACTION)
	var eco: Object = game.call("service", Services.ECONOMY)
	var paid: Array = []
	_collect(bus(), Events.FACTION_TRIBUTE_PAID, paid)
	_advance_to_due()

	check(not bool(faction.call("pay_tribute")), "钱不够上缴失败")
	check(is_equal_approx(float(eco.call("get_guishi")), 5.0), "失败不扣钱")
	check(int(faction.call("reputation")) == 0, "失败不加声望")
	check(int(faction.call("last_tribute_day")) == 0, "失败不记上缴日")
	check(paid.is_empty(), "失败不发事件")
	check(int(faction.call("days_to_tribute")) == 0, "失败后仍处到期状态")
	eco.call("add", 7.0)
	check(bool(faction.call("pay_tribute")), "补足钱后可缴")
	check(is_equal_approx(float(eco.call("get_guishi")), 0.0), "补足后扣满 12")
	check(paid.size() == 1, "补足后发一次事件")


func _test_missed_tribute() -> void:
	print("=== 势力：漏缴扣声望 ===")
	var game := _make(100.0)
	var faction: Object = game.call("service", Services.FACTION)
	var rep_events: Array = []
	var paid: Array = []
	_collect(bus(), Events.FACTION_REPUTATION, rep_events)
	_collect(bus(), Events.FACTION_TRIBUTE_PAID, paid)
	_advance_to_due()

	bus().call("emit", Events.DAY_STARTED, {"day": 5})
	check(int(faction.call("tribute_missed")) == 1, "到期未缴记漏缴 1 次")
	check(int(faction.call("reputation")) == -5, "漏缴扣 5 声望")
	check(int(faction.call("days_to_tribute")) == 3, "漏缴后重置倒计时")
	check(rep_events.size() == 1, "漏缴发一次声望事件")
	_check_payload(rep_events[0], Events.FACTION_REPUTATION, "漏缴声望事件载荷齐全")
	check(int((rep_events[0] as Dictionary).get("delta", 0)) == -5, "声望事件 delta=-5")
	check(int((rep_events[0] as Dictionary).get("value", 0)) == -5, "声望事件 value=-5")
	check(paid.is_empty(), "漏缴不发上缴事件")

	# 第二轮：到期后补缴
	bus().call("emit", Events.DAY_STARTED, {"day": 6})
	bus().call("emit", Events.DAY_STARTED, {"day": 7})
	bus().call("emit", Events.DAY_STARTED, {"day": 8})
	check(bool(faction.call("tribute_due")), "第二轮到期")
	check(bool(faction.call("pay_tribute")), "第二轮补缴成功")
	check(int(faction.call("tribute_missed")) == 1, "补缴不清除历史漏缴")
	check(int(faction.call("reputation")) == -3, "补缴声望回到 -3")
	bus().call("emit", Events.DAY_STARTED, {"day": 9})
	check(int(faction.call("tribute_missed")) == 1, "第二轮已缴不再漏缴")

	# 第三轮：再次漏缴
	bus().call("emit", Events.DAY_STARTED, {"day": 10})
	bus().call("emit", Events.DAY_STARTED, {"day": 11})
	check(bool(faction.call("tribute_due")), "第三轮到期")
	bus().call("emit", Events.DAY_STARTED, {"day": 12})
	check(int(faction.call("tribute_missed")) == 2, "第三轮漏缴累计 2 次")
	check(int(faction.call("reputation")) == -8, "再次漏缴继续扣声望")


func _test_witness() -> void:
	print("=== 势力：监军目击 ===")
	var game := _make()
	var faction: Object = game.call("service", Services.FACTION)
	var rep_events: Array = []
	_collect(bus(), Events.FACTION_REPUTATION, rep_events)

	check(bool(faction.call("witness", "pay")), "目击 pay 成功")
	check(int(faction.call("reputation")) == 1, "pay +1")
	check(bool(faction.call("witness", "sacrifice")), "目击 sacrifice 成功")
	check(int(faction.call("reputation")) == 2, "sacrifice +1")
	check(bool(faction.call("witness", "trade")), "目击 trade 成功")
	check(int(faction.call("reputation")) == 3, "trade +1")
	check(bool(faction.call("witness", "neglect")), "目击 neglect 成功")
	check(int(faction.call("reputation")) == 1, "neglect -2")
	check(bool(faction.call("witness", "cheat")), "目击 cheat 成功")
	check(int(faction.call("reputation")) == -1, "cheat -2")
	check(rep_events.size() == 5, "五次目击各发一次声望事件")
	check(not bool(faction.call("witness", "steal")), "未知目击返回 false")
	check(int(faction.call("reputation")) == -1, "未知目击不改声望")
	check(not bool(faction.call("witness", "")), "空目击返回 false")
	check(rep_events.size() == 5, "未知目击不发事件")
	faction.call("add_reputation", 0)
	check(int(faction.call("reputation")) == -1, "delta 0 不改声望")
	check(rep_events.size() == 5, "delta 0 不发事件")
	faction.call("add_reputation", 4)
	check(int(faction.call("reputation")) == 3, "add_reputation +4")
	check(rep_events.size() == 6, "add_reputation 发事件")
	check(int((rep_events[5] as Dictionary).get("delta", 0)) == 4, "事件 delta=4")
	check(int((rep_events[5] as Dictionary).get("value", 0)) == 3, "事件 value=3")


func _test_intel() -> void:
	print("=== 势力：商会情报 ===")
	var previews: Array = [
		{"wave": 1, "count": 3, "kinds": ["monkey_ghost"]},
		{"wave": 2, "count": 5, "kinds": ["flesh_worm"]},
	]
	var game := _make(20.0, true, previews)
	var faction: Object = game.call("service", Services.FACTION)
	var eco: Object = game.call("service", Services.ECONOMY)
	var intel_events: Array = []
	_collect(bus(), Events.FACTION_INTEL, intel_events)

	var result: Array[Dictionary] = faction.call("buy_intel")
	check(result.size() == 2, "买情报返回 2 夜预告")
	check(int((result[0] as Dictionary).get("wave", -1)) == 1, "预告第一夜正确")
	check(int((result[1] as Dictionary).get("wave", -1)) == 2, "预告第二夜正确")
	check(is_equal_approx(float(eco.call("get_guishi")), 15.0), "情报扣 5 诡石")
	check(intel_events.size() == 1, "发一次情报事件")
	_check_payload(intel_events[0], Events.FACTION_INTEL, "情报事件载荷字段齐全")
	check(str((intel_events[0] as Dictionary).get("kind", "")) == "wave", "情报 kind=wave")
	check(is_equal_approx(float((intel_events[0] as Dictionary).get("cost", -1.0)), 5.0), "情报事件 cost=5")

	result = faction.call("buy_intel")
	check(result.size() == 2, "可重复购买情报")
	check(is_equal_approx(float(eco.call("get_guishi")), 10.0), "再次扣 5")
	check(intel_events.size() == 2, "再次发事件")
	eco.set("guishi", 1.0)
	result = faction.call("buy_intel")
	check(result.is_empty(), "钱不够返回空预告")
	check(is_equal_approx(float(eco.call("get_guishi")), 1.0), "钱不够不扣钱")
	check(intel_events.size() == 2, "钱不够不发事件")

	# 没有诡潮服务：不扣钱、不发事件
	var game2 := _make(20.0, false, previews)
	var faction2: Object = game2.call("service", Services.FACTION)
	var eco2: Object = game2.call("service", Services.ECONOMY)
	var intel2: Array = []
	_collect(bus(), Events.FACTION_INTEL, intel2)
	var result2: Array[Dictionary] = faction2.call("buy_intel")
	check(result2.is_empty(), "无诡潮服务返回空预告")
	check(is_equal_approx(float(eco2.call("get_guishi")), 20.0), "无诡潮服务不扣钱")
	check(intel2.is_empty(), "无诡潮服务不发事件")


func _test_bounty() -> void:
	print("=== 势力：悬赏进度与领奖 ===")
	var game := _make(0.0, true, [])
	var faction: Object = game.call("service", Services.FACTION)
	var eco: Object = game.call("service", Services.ECONOMY)
	var bounty_events: Array = []
	_collect(bus(), Events.FACTION_BOUNTY, bounty_events)

	bus().call("emit", Events.MONSTER_KILLED, {"id": 1, "kind": "monkey_ghost", "pos": Vector3.ZERO, "guishi": 0.0})
	bus().call("emit", Events.MONSTER_KILLED, {"id": 2, "kind": "monkey_ghost", "pos": Vector3.ZERO, "guishi": 0.0})
	check(int(faction.call("bounty_progress", "monkey_ghost")) == 2, "猴鬼击杀累计 2")
	check(not bool(faction.call("claim_bounty", "monkey_ghost")), "未达标不能领猴鬼悬赏")
	check(is_equal_approx(float(eco.call("get_guishi")), 0.0), "未达标不入账")
	check(not bool(faction.call("claimed", "monkey_ghost")), "未达标不算领取")
	check(bounty_events.is_empty(), "未达标不发事件")

	bus().call("emit", Events.MONSTER_KILLED, {"id": 3, "kind": "monkey_ghost", "pos": Vector3.ZERO, "guishi": 0.0})
	check(int(faction.call("bounty_progress", "monkey_ghost")) == 3, "猴鬼击杀累计 3")
	check(bool(faction.call("claim_bounty", "monkey_ghost")), "达标领取猴鬼悬赏")
	check(is_equal_approx(float(eco.call("get_guishi")), 6.0), "猴鬼奖励 6 入账")
	check(bool(faction.call("claimed", "monkey_ghost")), "猴鬼悬赏标记已领")
	check(bounty_events.size() == 1, "猴鬼发一次领取事件")
	_check_payload(bounty_events[0], Events.FACTION_BOUNTY, "悬赏事件载荷齐全")
	check(str((bounty_events[0] as Dictionary).get("monsterKind", "")) == "monkey_ghost", "事件带诡物种类")
	check(is_equal_approx(float((bounty_events[0] as Dictionary).get("reward", -1.0)), 6.0), "事件带奖励 6")
	check(not bool(faction.call("claim_bounty", "monkey_ghost")), "重复领取失败")
	check(is_equal_approx(float(eco.call("get_guishi")), 6.0), "重复领取不入账")
	check(bounty_events.size() == 1, "重复领取不发事件")

	bus().call("emit", Events.MONSTER_KILLED, {"id": 4, "kind": "flesh_worm", "pos": Vector3.ZERO, "guishi": 0.0})
	check(int(faction.call("bounty_progress", "flesh_worm")) == 1, "肉虫击杀累计 1")
	check(not bool(faction.call("claim_bounty", "flesh_worm")), "肉虫 1 次不能领")
	bus().call("emit", Events.MONSTER_KILLED, {"id": 5, "kind": "flesh_worm", "pos": Vector3.ZERO, "guishi": 0.0})
	check(bool(faction.call("claim_bounty", "flesh_worm")), "肉虫 2 次达标可领")
	check(is_equal_approx(float(eco.call("get_guishi")), 11.0), "肉虫奖励 5 入账")
	check(bounty_events.size() == 2, "两次领取共发两个事件")
	check(int(faction.call("bounty_progress", "monkey_ghost")) == 3, "领取后进度保留")

	check(not bool(faction.call("claim_bounty", "ghost_king")), "未知悬赏领取失败")
	check(int(faction.call("bounty_progress", "ghost_king")) == 0, "未知悬赏进度 0")
	check(not bool(faction.call("claimed", "ghost_king")), "未知悬赏未领取")
	check(bounty_events.size() == 2, "未知悬赏不发事件")


func _test_event_contract() -> void:
	print("=== 势力：事件字段契约 ===")
	check(Events.fields_of(Events.FACTION_TRIBUTE_PAID).size() == 2, "上缴事件登记 2 个字段")
	check(Events.fields_of(Events.FACTION_REPUTATION).size() == 2, "声望事件登记 2 个字段")
	check(Events.fields_of(Events.FACTION_INTEL).size() == 2, "情报事件登记 2 个字段")
	check(Events.fields_of(Events.FACTION_BOUNTY).size() == 2, "悬赏事件登记 2 个字段")
