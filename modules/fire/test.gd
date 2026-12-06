extends "res://tests/testkit.gd"
## 诡火模块自测。
##
## 只装诡火自己。需要别人的能力时用 `tests/fakes/` 里的假实现，
## 不要 import 别的模块。

func _run() -> void:
	_test_place_and_burn()
	_test_safe_check()
	_test_extinguish_and_reignite()
	_test_invalid_input()
	_test_events()
	_test_ignores_other_buildings()
	_test_upgrade()
	_test_drain()
	_test_repair_cost()
	_test_hostile_extinguish()
	_test_manual_quench()
	_test_brightness()


func _test_place_and_burn() -> void:
	print("=== 诡火：放置与光圈 ===")
	var game := make_game([FireModule.new()])
	var fire: Object = game.call("service", Services.FIRE)
	check(fire != null, "fire 服务已注册")

	bus().call("emit", Events.BUILDING_PLACED, {
		"id": "f1", "defId": "fire", "pos": Vector3.ZERO, "level": 1,
	})
	check(int(fire.call("level_of", "f1")) == 1, "诡火等级为 1")
	check(bool(fire.call("is_alive", "f1")), "放置后是亮的")
	# 1 级半径 5，容量 30
	check(is_equal_approx(float(fire.call("radius_of", "f1")), 5.0), "满燃料半径等于 1 级半径 5")
	check(is_equal_approx(float(fire.call("capacity_of", "f1")), 30.0), "容量 30")
	check(is_equal_approx(float(fire.call("fuel_of", "f1")), 30.0), "初始满燃料")

	print("=== 诡火：燃料消耗 ===")
	game.call("step", 10.0)
	# burnPerSec 0.2，10 秒烧 2
	check(is_equal_approx(float(fire.call("fuel_of", "f1")), 28.0), "10 秒后燃料 28")
	var r := float(fire.call("radius_of", "f1"))
	check(r < 5.0 and r > 4.5, "燃料减少后半径收缩（%.2f）" % r)

	print("=== 诡火：查询接口 ===")
	var ids: Array = fire.call("fire_ids")
	check(ids.has("f1"), "fire_ids 含 f1")
	var p: Vector3 = fire.call("pos_of", "f1")
	check(p.is_equal_approx(Vector3.ZERO), "pos_of 返回放置位置")
	check(is_equal_approx(float(fire.call("radius_of", "f1")), r), "radius_of 与 tick 后一致")


func _test_safe_check() -> void:
	print("=== 诡火：安全判定 ===")
	var game := make_game([FireModule.new()])
	var fire: Object = game.call("service", Services.FIRE)
	bus().call("emit", Events.BUILDING_PLACED, {
		"id": "f1", "defId": "fire", "pos": Vector3.ZERO, "level": 1,
	})
	check(bool(fire.call("is_safe", Vector3(3, 0, 0))), "3 米处在圈内")
	check(bool(fire.call("is_safe", Vector3(0, 0, -4.5))), "z 方向 4.5 米在圈内")
	check(not bool(fire.call("is_safe", Vector3(6, 0, 0))), "6 米处在圈外")
	check(not bool(fire.call("is_safe", Vector3(10, 0, 10))), "远处在圈外")
	# 光圈是地面上的圆：高度不影响判定
	check(bool(fire.call("is_safe", Vector3(0, 100, 0))), "高度不影响判定（地面圆）")

	print("=== 诡火：多座火取并集 ===")
	bus().call("emit", Events.BUILDING_PLACED, {
		"id": "f2", "defId": "fire", "pos": Vector3(20, 0, 0), "level": 1,
	})
	check(bool(fire.call("is_safe", Vector3(20, 0, 0))), "第二座火圈内算安全")
	check(bool(fire.call("is_safe", Vector3(3, 0, 0))), "第一座火圈内仍安全")
	check(not bool(fire.call("is_safe", Vector3(10, 0, 0))), "两座火之间不安全")


func _test_extinguish_and_reignite() -> void:
	print("=== 诡火：熄灭 ===")
	var game := make_game([FireModule.new()])
	var fire: Object = game.call("service", Services.FIRE)
	bus().call("emit", Events.BUILDING_PLACED, {
		"id": "f1", "defId": "fire", "pos": Vector3.ZERO, "level": 1,
	})
	game.call("step", 200.0)
	check(not bool(fire.call("is_alive", "f1")), "燃料烧尽后熄灭")
	check(is_equal_approx(float(fire.call("radius_of", "f1")), 0.0), "熄灭后半径为 0")
	check(not bool(fire.call("is_safe", Vector3.ZERO)), "熄灭后原点也不安全")
	check(bool(fire.call("is_damaged", "f1")), "熄灭即损坏（原著设定）")
	check(str(fire.call("damage_reason_of", "f1")) == "burnt_out", "熄灭原因记为燃尽")

	print("=== 诡火：损坏后加燃料不重燃 ===")
	var added := float(fire.call("add_fuel", "f1", 10.0))
	check(is_equal_approx(added, 10.0), "加 10 燃料（存着）")
	check(not bool(fire.call("is_alive", "f1")), "损坏的火加燃料不会自己亮起")
	check(is_equal_approx(float(fire.call("radius_of", "f1")), 0.0), "损坏时半径仍为 0")

	print("=== 诡火：修复后重燃 ===")
	check(bool(fire.call("repair_fire", "f1")), "修复成功")
	check(not bool(fire.call("is_damaged", "f1")), "修复后不再损坏")
	check(str(fire.call("damage_reason_of", "f1")).is_empty(), "修复后原因清空")
	check(bool(fire.call("is_alive", "f1")), "修复后重新亮起")
	check(is_equal_approx(float(fire.call("fuel_of", "f1")), 10.0), "存着的燃料保留")
	check(float(fire.call("radius_of", "f1")) > 0.0, "重新亮起后有半径")

	print("=== 诡火：容量上限 ===")
	fire.call("add_fuel", "f1", 9999.0)
	check(is_equal_approx(float(fire.call("fuel_of", "f1")), 30.0), "超出容量部分丢弃")


func _test_invalid_input() -> void:
	print("=== 诡火：异常输入 ===")
	var game := make_game([FireModule.new()])
	var fire: Object = game.call("service", Services.FIRE)
	bus().call("emit", Events.BUILDING_PLACED, {
		"id": "f1", "defId": "fire", "pos": Vector3.ZERO, "level": 1,
	})
	check(is_equal_approx(float(fire.call("add_fuel", "nonexistent", 5.0)), 0.0), "不存在的诡火返回 0")
	check(is_equal_approx(float(fire.call("add_fuel", "f1", -5.0)), 0.0), "负数燃料返回 0")
	check(is_equal_approx(float(fire.call("radius_of", "nonexistent")), 0.0), "不存在的诡火半径 0")
	check(not bool(fire.call("is_alive", "nonexistent")), "不存在的诡火不亮")
	check(is_equal_approx(float(fire.call("fuel_of", "nonexistent")), 0.0), "不存在的诡火燃料 0")
	check(is_equal_approx(float(fire.call("capacity_of", "nonexistent")), 0.0), "不存在的诡火容量 0")

	print("=== 诡火：放置事件缺字段 ===")
	bus().call("emit", Events.BUILDING_PLACED, {"defId": "fire", "pos": Vector3.ZERO, "level": 1})
	check(int(fire.call("fire_ids").size()) == 1, "没有 id 的放置事件被忽略")
	bus().call("emit", Events.BUILDING_PLACED, {"id": "bad", "defId": "fire", "pos": Vector3.ZERO, "level": 99})
	check(not bool(fire.call("is_alive", "bad")), "数据里没有的等级放置失败")


func _test_events() -> void:
	print("=== 诡火：事件 ===")
	# 注意：不能在装配后调 bus().reset()——那会连模块自己注册的订阅一起清掉。
	# 要换干净的监听环境，得重新 make_game()。
	var game := make_game([FireModule.new()])
	var fire: Object = game.call("service", Services.FIRE)
	var events: Array = []
	var record := func(payload: Dictionary) -> void:
		events.append(payload)
	bus().call("on", Events.FIRE_EXTINGUISHED, record)
	bus().call("on", Events.FIRE_FUEL_CHANGED, record)
	bus().call("emit", Events.BUILDING_PLACED, {
		"id": "f2", "defId": "fire", "pos": Vector3(50, 0, 50), "level": 1,
	})
	check(events.size() >= 1, "放置时发出事件")
	game.call("step", 500.0)
	var saw_ext := false
	for e: Dictionary in events:
		if e.has("fireId") and str(e["fireId"]) == "f2" and not e.has("fuel"):
			saw_ext = true
	check(saw_ext, "熄灭时发出 fire.extinguished")
	check(not bool(fire.call("is_alive", "f2")), "f2 已熄灭")

	print("=== 诡火：事件载荷字段齐全 ===")
	var radius_events: Array = []
	var radius_record := func(payload: Dictionary) -> void:
		radius_events.append(payload)
	bus().call("on", Events.FIRE_RADIUS_CHANGED, radius_record)
	fire.call("add_fuel", "f2", 10.0)
	check(radius_events.size() >= 1, "加燃料发出 fire.radiusChanged")
	if radius_events.size() > 0:
		var payload: Dictionary = radius_events[radius_events.size() - 1]
		check(payload.has("fireId") and payload.has("radius"), "radiusChanged 带 fireId 与 radius")


func _test_ignores_other_buildings() -> void:
	print("=== 诡火：非诡火建筑不处理 ===")
	var game := make_game([FireModule.new()])
	var fire: Object = game.call("service", Services.FIRE)
	bus().call("emit", Events.BUILDING_PLACED, {
		"id": "f1", "defId": "fire", "pos": Vector3.ZERO, "level": 1,
	})
	var before := int(fire.call("level_of", "f1"))
	bus().call("emit", Events.BUILDING_PLACED, {
		"id": "t1", "defId": "arrow_tower", "pos": Vector3(3, 0, 3), "level": 1,
	})
	check(int(fire.call("level_of", "f1")) == before, "箭塔不影响诡火")
	check(not bool(fire.call("is_alive", "t1")), "箭塔不会被当成诡火")

	print("=== 诡火：别的建筑的升级事件不处理 ===")
	bus().call("emit", Events.BUILDING_UPGRADED, {"id": "t1", "defId": "arrow_tower", "level": 3})
	check(int(fire.call("level_of", "f1")) == before, "箭塔升级不影响诡火等级")


func _test_upgrade() -> void:
	print("=== 诡火：升级 ===")
	var game := make_game([FireModule.new()])
	var fire: Object = game.call("service", Services.FIRE)
	bus().call("emit", Events.BUILDING_PLACED, {
		"id": "f1", "defId": "fire", "pos": Vector3.ZERO, "level": 1,
	})
	game.call("step", 15.0)
	var fuel_before := float(fire.call("fuel_of", "f1"))

	var ok := bool(fire.call("upgrade", "f1", 2))
	check(ok, "升级到 2 级成功")
	check(int(fire.call("level_of", "f1")) == 2, "等级变为 2")
	check(is_equal_approx(float(fire.call("capacity_of", "f1")), 80.0), "2 级容量 80")
	# 升级保留燃料比例：原来 30 容量烧到 27（90%），升级后应是 72
	var ratio := fuel_before / 30.0
	var expected := ratio * 80.0
	check(is_equal_approx(float(fire.call("fuel_of", "f1")), expected), "升级保留燃料比例（%.1f）" % expected)
	check(is_equal_approx(float(fire.call("radius_of", "f1")), 10.0 * ratio), "升级后半径按比例（10 * %.2f）" % ratio)

	print("=== 诡火：升级边界 ===")
	check(not bool(fire.call("upgrade", "f1", 2)), "同级升级无效")
	check(not bool(fire.call("upgrade", "f1", 1)), "降级无效")
	check(not bool(fire.call("upgrade", "f1", 99)), "不存在的等级无效")
	check(not bool(fire.call("upgrade", "nonexistent", 2)), "不存在的诡火升级无效")

	print("=== 诡火：经事件升级 ===")
	bus().call("emit", Events.BUILDING_UPGRADED, {"id": "f1", "defId": "fire", "level": 3})
	check(int(fire.call("level_of", "f1")) == 3, "经事件升到 3 级")
	check(is_equal_approx(float(fire.call("capacity_of", "f1")), 200.0), "3 级容量 200")
	# 重复的旧等级事件不应回退
	bus().call("emit", Events.BUILDING_UPGRADED, {"id": "f1", "defId": "fire", "level": 2})
	check(int(fire.call("level_of", "f1")) == 3, "旧等级事件不回退")


func _test_brightness() -> void:
	print("=== 诡火：亮度随等级与燃料变化 ===")
	var game := make_game([FireModule.new()])
	var fire: Object = game.call("service", Services.FIRE)
	bus().call("emit", Events.BUILDING_PLACED, {
		"id": "f1", "defId": "fire", "pos": Vector3.ZERO, "level": 1,
	})
	check(is_equal_approx(float(fire.call("brightness_of", "f1")), 1.0), "1 级满燃料亮度 1")
	fire.call("drain_fuel", "f1", 15.0)
	check(is_equal_approx(float(fire.call("brightness_of", "f1")), 0.75), "半燃料亮度 0.75")
	fire.call("drain_fuel", "f1", 15.0)
	check(is_equal_approx(float(fire.call("brightness_of", "f1")), 0.0), "熄灭后亮度 0")

	fire.call("add_fuel", "f1", 30.0)
	fire.call("repair_fire", "f1")
	check(is_equal_approx(float(fire.call("brightness_of", "f1")), 1.0), "修复重燃恢复亮度 1")
	check(bool(fire.call("upgrade", "f1", 2)), "升到 2 级")
	check(is_equal_approx(float(fire.call("brightness_of", "f1")), 2.0), "2 级满燃料亮度 2")
	check(bool(fire.call("upgrade", "f1", 3)), "升到 3 级")
	check(is_equal_approx(float(fire.call("brightness_of", "f1")), 3.0), "3 级满燃料亮度 3")
	check(is_equal_approx(float(fire.call("brightness_of", "nonexistent")), 0.0), "不存在的诡火亮度 0")

	print("=== 诡火：低燃料时亮度降档 ===")
	fire.call("drain_fuel", "f1", 999.0)
	fire.call("add_fuel", "f1", 20.0)  # 3 级容量 200，10% 燃料
	fire.call("repair_fire", "f1")
	var low := float(fire.call("brightness_of", "f1"))
	check(low > 1.5 and low < 3.0, "3 级低燃料亮度降到 %.2f（仍能挡 1 阶）" % low)
	check(int(floorf(low)) == 1, "低燃料时威慑档位掉到 1")


func _test_drain() -> void:
	print("=== 诡火：被抽燃料 ===")
	var game := make_game([FireModule.new()])
	var fire: Object = game.call("service", Services.FIRE)
	bus().call("emit", Events.BUILDING_PLACED, {
		"id": "f1", "defId": "fire", "pos": Vector3.ZERO, "level": 1,
	})
	var before := float(fire.call("fuel_of", "f1"))
	var taken := float(fire.call("drain_fuel", "f1", 5.0))
	check(is_equal_approx(taken, 5.0), "抽走 5 燃料")
	check(is_equal_approx(float(fire.call("fuel_of", "f1")), before - 5.0), "燃料减少 5")
	check(bool(fire.call("is_alive", "f1")), "还有燃料时仍亮着")

	print("=== 诡火：抽到熄灭 ===")
	var extinguished: Array = []
	var record := func(payload: Dictionary) -> void:
		extinguished.append(str(payload.get("fireId", "")))
	bus().call("on", Events.FIRE_EXTINGUISHED, record)
	var taken2 := float(fire.call("drain_fuel", "f1", 999.0))
	check(is_equal_approx(taken2, before - 5.0), "抽走的量不超过剩余燃料")
	check(not bool(fire.call("is_alive", "f1")), "抽干后熄灭")
	check(is_equal_approx(float(fire.call("radius_of", "f1")), 0.0), "熄灭后半径 0")
	check(extinguished.has("f1"), "发出 fire.extinguished")

	print("=== 诡火：抽燃料边界 ===")
	check(is_equal_approx(float(fire.call("drain_fuel", "f1", 5.0)), 0.0), "已熄灭时抽不动")
	check(is_equal_approx(float(fire.call("drain_fuel", "nonexistent", 5.0)), 0.0), "不存在的诡火返回 0")
	fire.call("add_fuel", "f1", 10.0)
	check(is_equal_approx(float(fire.call("drain_fuel", "f1", -5.0)), 0.0), "负数无效")
	check(is_equal_approx(float(fire.call("drain_fuel", "f1", 0.0)), 0.0), "0 无效")


func _test_repair_cost() -> void:
	print("=== 诡火：修复成本与假经济服务 ===")
	var fire_mod := FireModule.new()
	var eco := FakeEconomy.new()
	eco.guishi = 2.0  # 不够 1 级修复价 3
	var game := make_game([fire_mod], {"economy": eco})
	var fire: Object = game.call("service", Services.FIRE)
	bus().call("emit", Events.BUILDING_PLACED, {
		"id": "f1", "defId": "fire", "pos": Vector3.ZERO, "level": 1,
	})
	check(is_equal_approx(float(fire.call("repair_cost_of", "f1")), 3.0), "1 级修复价 3（与建造价对齐）")

	fire.call("drain_fuel", "f1", 999.0)
	check(bool(fire.call("is_damaged", "f1")), "抽干后损坏")
	check(not bool(fire.call("repair_fire", "f1")), "诡石不足时修复失败")
	check(bool(fire.call("is_damaged", "f1")), "修复失败后仍损坏")
	check(is_equal_approx(float(eco.call("get_guishi")), 2.0), "修复失败不扣钱")

	eco.call("add", 2.0)
	check(bool(fire.call("repair_fire", "f1")), "凑够 4 诡石后修复成功")
	check(is_equal_approx(float(eco.call("get_guishi")), 1.0), "修复扣 3 诡石")
	check(bool(fire.call("is_alive", "f1")), "修复后重新亮起")
	# 修复保底燃料：1 级容量 30 × 15% = 4.5
	check(float(fire.call("fuel_of", "f1")) >= 4.5, "修复后至少 15% 燃料，不会修了还是黑的")
	check(not bool(fire.call("repair_fire", "f1")), "完好的火不能重复修复")

	bus().call("emit", Events.BUILDING_UPGRADED, {"id": "f1", "defId": "fire", "level": 3})
	check(is_equal_approx(float(fire.call("repair_cost_of", "f1")), 50.0), "3 级修复价 50")


func _test_hostile_extinguish() -> void:
	print("=== 诡火：敌对熄灭与事件载荷 ===")
	var game := make_game([FireModule.new()])
	var fire: Object = game.call("service", Services.FIRE)
	bus().call("emit", Events.BUILDING_PLACED, {
		"id": "f1", "defId": "fire", "pos": Vector3.ZERO, "level": 1,
	})
	var ext_events: Array = []
	var dmg_events: Array = []
	var rep_events: Array = []
	bus().call("on", Events.FIRE_EXTINGUISHED, func(p: Dictionary) -> void: ext_events.append(p))
	bus().call("on", Events.FIRE_DAMAGED, func(p: Dictionary) -> void: dmg_events.append(p))
	bus().call("on", Events.FIRE_REPAIRED, func(p: Dictionary) -> void: rep_events.append(p))

	check(bool(fire.call("extinguish", "f1", "bolted")), "诡王击灭成功")
	check(not bool(fire.call("is_alive", "f1")), "被击灭后不亮")
	check(str(fire.call("damage_reason_of", "f1")) == "bolted", "原因记为 bolted")
	check(is_equal_approx(float(fire.call("fuel_of", "f1")), 0.0), "熄灭后燃料归零")
	check(not bool(fire.call("extinguish", "f1", "pounced")), "已损坏不再重复熄灭")

	check(ext_events.size() == 1, "发出一次 fire.extinguished")
	check(str((ext_events[0] as Dictionary).get("reason", "")) == "bolted", "extinguished 带 reason")
	check(dmg_events.size() == 1, "发出一次 fire.damaged")
	check(str((dmg_events[0] as Dictionary).get("reason", "")) == "bolted", "damaged 带 reason")

	check(bool(fire.call("repair_fire", "f1")), "修复成功")
	check(rep_events.size() == 1, "发出一次 fire.repaired")
	check(is_equal_approx(float((rep_events[0] as Dictionary).get("cost", -1.0)), 3.0), "repaired 带修复价 3")

	# 自然熄灭也带 reason
	bus().call("emit", Events.BUILDING_PLACED, {
		"id": "f2", "defId": "fire", "pos": Vector3(50, 0, 50), "level": 1,
	})
	game.call("step", 200.0)
	var f2_ext: Dictionary = {}
	for e: Dictionary in ext_events:
		if str(e.get("fireId", "")) == "f2":
			f2_ext = e
	check(str(f2_ext.get("reason", "")) == "burnt_out", "烧尽的 reason 是 burnt_out")


func _test_manual_quench() -> void:
	print("=== 诡火：P2 主动熄火与重燃 ===")
	var game := make_game([FireModule.new()])
	var fire: Object = game.call("service", Services.FIRE)
	bus().call("emit", Events.BUILDING_PLACED, {
		"id": "f1", "defId": "fire", "pos": Vector3(3, 0, 4), "level": 1,
	})
	var ext_events: Array = []
	var dmg_events: Array = []
	bus().call("on", Events.FIRE_EXTINGUISHED, func(p: Dictionary) -> void: ext_events.append(p))
	bus().call("on", Events.FIRE_DAMAGED, func(p: Dictionary) -> void: dmg_events.append(p))

	game.call("step", 10.0)  # 先烧掉 2 点，留出可续的余量
	check(bool(fire.call("quench", "f1")), "主动熄火成功")
	check(not bool(fire.call("is_alive", "f1")), "熄火后不亮")
	check(bool(fire.call("is_quenched", "f1")), "进入主动熄火态")
	check(not bool(fire.call("is_damaged", "f1")), "主动熄火不损坏")
	check(str(fire.call("damage_reason_of", "f1")) == "manual", "原因记为 manual")
	check(is_equal_approx(float(fire.call("fuel_of", "f1")), 28.0), "主动熄火保留燃料")
	check(is_equal_approx(float(fire.call("radius_of", "f1")), 0.0), "熄火后光圈归零")
	check(is_equal_approx(float(fire.call("brightness_of", "f1")), 0.0), "熄火后亮度归零")
	check(not bool(fire.call("is_safe", Vector3(3, 0, 4))), "熄火后旧火心不再安全")
	check(ext_events.size() == 1, "发出一次 fire.extinguished")
	check(str((ext_events[0] as Dictionary).get("reason", "")) == "manual", "事件带 manual 原因")
	check(dmg_events.is_empty(), "主动熄火不发 fire.damaged")
	check(not bool(fire.call("quench", "f1")), "已熄的火不能重复熄火")

	print("=== 诡火：熄火期间燃料冻结，加料不偷偷点亮 ===")
	game.call("step", 20.0)
	check(is_equal_approx(float(fire.call("fuel_of", "f1")), 28.0), "熄火期间不烧燃料")
	fire.call("add_fuel", "f1", 5.0)
	check(not bool(fire.call("is_alive", "f1")), "熄火时加燃料不会自动点亮")
	check(is_equal_approx(float(fire.call("fuel_of", "f1")), 30.0), "加燃料存着，容量封顶")

	print("=== 诡火：免费重燃与事故熄灭的区别 ===")
	check(bool(fire.call("relight", "f1")), "免费重燃成功")
	check(not bool(fire.call("is_quenched", "f1")), "重燃后退出熄火态")
	check(str(fire.call("damage_reason_of", "f1")).is_empty(), "重燃后原因清空")
	check(float(fire.call("radius_of", "f1")) > 0.0, "重燃后光圈回来")
	check(not bool(fire.call("relight", "f1")), "亮着的火不能重复重燃")

	check(bool(fire.call("extinguish", "f1", "bolted")), "诡王仍能击灭重燃后的火")
	check(bool(fire.call("is_damaged", "f1")), "敌对熄灭仍进损坏态")
	check(not bool(fire.call("relight", "f1")), "损坏的火不能靠免费重燃复活")
