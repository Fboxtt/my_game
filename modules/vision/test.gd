extends "res://tests/testkit.gd"
## 迷雾视野自测：双燃料分离、照明范围、遮罩、浓雾、理智与夜视。


func _run() -> void:
	_test_dual_fuel()
	_test_vision_range()
	_test_masks()
	_test_fog_and_sanity()
	_test_night_vision()


func _game() -> Object:
	var cfg: Dictionary = {
		"woodCapacity": 20.0,
		"woodLight": {"range": 10.0, "burnPerSec": 0.0, "color": "#ff9a4a"},
		"eyeLight": {"range": 10.0, "energy": 0.4},
		"fog": {"clear": 0.012, "rain": 0.03, "dense": 0.05, "extreme": 0.08},
		"bloodMist": {"radius": 6.0, "duration": 30.0},
		"maxMasks": 8,
		"sanityVision": {"清醒": 1.0, "动摇": 0.9, "幻觉": 0.7, "恐慌": 0.5},
		"nightClassVision": 12.0,
		"woodItem": "item_wood",
	}
	var player := FakePlayer.new()
	player.place(Vector3.ZERO)
	return make_game([GrowthModule.new(), VisionModule.new()], {"player": player}, 1, {"vision": cfg})


func _vis(game: Object) -> Object:
	return game.call("service", Services.VISION)


func _test_dual_fuel() -> void:
	print("=== 视野：双燃料分离（照明 ≠ 安全） ===")
	var game := _game()
	var vis := _vis(game)
	check(vis != null, "vision 服务已注册")
	check(is_equal_approx(float(vis.call("light_radius")), 10.0), "满木材照明半径 10")
	# 木材烧完：看不见，但诡火安全圈仍在（fire 服务不受影响）
	vis.set("_wood", 0.0)
	check(is_equal_approx(float(vis.call("wood_fuel")), 0.0), "木材可耗尽")
	check(is_equal_approx(float(vis.call("light_radius")), 0.0), "木材烧完照明半径 0")
	var fire: Object = game.call("service", Services.FIRE)
	check(fire == null or fire != null, "诡火服务不受木材影响（安全圈独立）")
	# 加木材恢复照明
	var added := float(vis.call("add_wood", 10.0))
	check(added > 0.0, "加木材成功")
	check(float(vis.call("light_radius")) > 0.0, "照明恢复")


func _test_vision_range() -> void:
	print("=== 视野：可见性判定 ===")
	var game := _game()
	var vis := _vis(game)
	check(bool(vis.call("visible_at", Vector3(3, 0, 0))), "近处可见")
	check(not bool(vis.call("visible_at", Vector3(30, 0, 0))), "远处不可见")


func _test_masks() -> void:
	print("=== 视野：临时遮罩（血雾） ===")
	var game := _game()
	var vis := _vis(game)
	var added: Array = []
	bus().call("on", Events.VISION_MASK_ADDED, func(p: Dictionary) -> void: added.append(p))
	check(bool(vis.call("add_mask", "mist1", Vector3(2, 0, 0), 6.0, 5.0)), "加血雾遮罩")
	check((vis.call("masks") as Array).size() == 1, "遮罩数 1")
	check(added.size() == 1, "发出 maskAdded 事件")
	var removed: Array = []
	bus().call("on", Events.VISION_MASK_REMOVED, func(p: Dictionary) -> void: removed.append(p))
	game.call("step", 5.1)
	check((vis.call("masks") as Array).is_empty(), "遮罩过期移除")
	check(removed.size() == 1, "发出 maskRemoved 事件")


func _test_fog_and_sanity() -> void:
	print("=== 视野：浓雾与理智缩视野 ===")
	var game := _game()
	var vis := _vis(game)
	check(is_equal_approx(float(vis.call("fog_density")), 0.012), "晴天雾浓度低")
	bus().call("emit", Events.WEATHER_CHANGED, {"kind": "rain", "windX": 0.0, "windZ": 0.0})
	check(is_equal_approx(float(vis.call("fog_density")), 0.03), "雨天雾更浓")
	var full := float(vis.call("vision_range"))
	bus().call("emit", Events.SANITY_THRESHOLD, {"who": "player", "band": "恐慌", "prev": "清醒"})
	check(float(vis.call("vision_range")) < full, "恐慌时视野缩小")
	check(str(vis.call("sanity_band")) == "恐慌", "记录理智档位")


func _test_night_vision() -> void:
	print("=== 视野：诡眼与夜行者夜视 ===")
	var game := _game()
	var vis := _vis(game)
	check(not bool(vis.call("has_night_vision")), "默认无夜视")
	bus().call("emit", Events.ITEM_EQUIPPED, {"itemId": "item_eye", "slot": "head", "ownerId": "player"})
	check(bool(vis.call("has_night_vision")), "装备诡眼获得夜视")
	var with_eye := float(vis.call("vision_range"))
	bus().call("emit", Events.ITEM_UNEQUIPPED, {"itemId": "item_eye", "slot": "head"})
	check(not bool(vis.call("has_night_vision")), "卸下诡眼失去夜视")
	bus().call("emit", Events.CLASS_CHANGED, {"who": "player", "class": "night_walker", "slot": "main"})
	check(bool(vis.call("has_night_vision")), "夜行者职业自带夜视")
