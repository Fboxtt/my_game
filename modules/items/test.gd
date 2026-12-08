extends "res://tests/testkit.gd"
## 物品与装备模块自测：掉落入库、装备换装、消耗品、属性加成。

func _run() -> void:
	_test_inventory()
	_test_equipment()
	_test_consumable()
	_test_no_loot()


func _make_game() -> Object:
	return make_game([ItemsModule.new()])


## 发一次 loot.dropped 让 items 收进库存。
func _drop(game: Object, item_id: String) -> void:
	game.bus().call("emit", Events.LOOT_DROPPED, {
		"id": "l1", "itemId": item_id, "name": item_id,
		"grade": "white", "monsterKind": "monkey_ghost", "pos": Vector3.ZERO,
	})


func _test_inventory() -> void:
	print("=== 物品：掉落入库 ===")
	var game := _make_game()
	var items: Object = game.call("service", Services.ITEMS)
	check(items != null, "items 服务已注册")

	_drop(game, "ghost_skin")
	_drop(game, "ghost_skin")
	_drop(game, "wenshanxiang")
	check(int(items.call("count_of", "ghost_skin")) == 2, "同名材料堆叠计数 2")
	check(int(items.call("count_of", "wenshanxiang")) == 1, "消耗品计数 1")
	check((items.call("inventory") as Array).size() == 2, "库存有两种物品")
	var detailed: Array = items.call("inventory_detailed")
	check(detailed.size() == 2, "库存明细有两种物品")
	check(str((detailed[0] as Dictionary).get("kind", "")) != "", "明细带 kind 字段")
	check((items.call("items_by_kind", "material") as Array).size() == 1, "按材料筛选得 1 项")
	check((items.call("items_by_kind", "consumable") as Array).size() == 1, "按消耗品筛选得 1 项")
	check(str(items.call("kind_of", "ghost_eye")) == "equipment", "诡眼种类为装备")
	check(not bool(items.call("equip", "ghost_skin")), "材料不能装备")
	check(not bool(items.call("use", "ghost_skin")), "材料不能当消耗品用")


func _test_equipment() -> void:
	print("=== 物品：装备与换装 ===")
	var game := _make_game()
	var items: Object = game.call("service", Services.ITEMS)
	var equipped_events: Array = []
	var unequipped_events: Array = []
	bus().call("on", Events.ITEM_EQUIPPED, func(p: Dictionary) -> void: equipped_events.append(p))
	bus().call("on", Events.ITEM_UNEQUIPPED, func(p: Dictionary) -> void: unequipped_events.append(p))

	_drop(game, "ghost_eye")
	check(str(items.call("equipped", "head")).is_empty(), "初始头槽为空")
	check(bool(items.call("equip", "ghost_eye")), "装备诡眼成功")
	check(str(items.call("equipped", "head")) == "ghost_eye", "头槽装上诡眼")
	check(equipped_events.size() == 1, "发出一次 item.equipped")
	check(is_equal_approx(float(items.call("bonus_of", "visibilityMul")), 1.5), "加成生效：可见度 ×1.5")
	check(not bool(items.call("equip", "ghost_eye")), "库存只有一件，不能重复装备")

	# 再掉一件灯笼装到手槽，两个槽位独立
	_drop(game, "mourning_lantern")
	check(bool(items.call("equip", "mourning_lantern")), "装备灯笼成功")
	check(is_equal_approx(float(items.call("bonus_of", "radiusMul")), 1.2), "加成生效：安全圈 ×1.2")
	var all_bonuses: Dictionary = items.call("bonuses")
	check(float(all_bonuses.get("visibilityMul", 0.0)) == 1.5, "加成汇总含视野 ×1.5")
	check(float(all_bonuses.get("radiusMul", 0.0)) == 1.2, "加成汇总含光圈 ×1.2")
	check(str(items.call("equipped", "head")) == "ghost_eye", "换手槽不影响头槽")

	# 同槽位换装：再造一个头槽装备
	var defs: Dictionary = game.data().call("item", "definitions")
	var items_def: Dictionary = defs.get("items", {})
	items_def["test_head"] = {
		"kind": "equipment", "slot": "head", "effects": {"visibilityMul": 2.0},
	}
	items._defs["test_head"] = items_def["test_head"]
	items._stock["test_head"] = 1
	check(bool(items.call("equip", "test_head")), "同槽换装成功")
	check(str(items.call("equipped", "head")) == "test_head", "头槽换成新装备")
	check(unequipped_events.size() == 1, "换装时旧件被卸下并发事件")
	check(is_equal_approx(float(items.call("bonus_of", "visibilityMul")), 2.0), "加成更新为 ×2")

	check(bool(items.call("unequip", "head")), "卸下头槽成功")
	check(str(items.call("equipped", "head")).is_empty(), "头槽已空")
	check(is_equal_approx(float(items.call("bonus_of", "visibilityMul")), 0.0), "卸下后加成归零")


func _test_consumable() -> void:
	print("=== 物品：消耗品 ===")
	var game := _make_game()
	var items: Object = game.call("service", Services.ITEMS)
	var consumed: Array = []
	bus().call("on", Events.ITEM_CONSUMED, func(p: Dictionary) -> void: consumed.append(p))

	_drop(game, "snow_lotus")
	check(bool(items.call("use", "snow_lotus")), "使用雪莲花成功")
	check(int(items.call("count_of", "snow_lotus")) == 0, "使用后消耗掉")
	check(consumed.size() == 1, "发出一次 item.consumed")
	if consumed.size() > 0:
		check(str((consumed[0] as Dictionary).get("effect", "")) == "heal", "事件带效果类型 heal")
	check(not bool(items.call("use", "snow_lotus")), "没有库存时不能再用")


func _test_no_loot() -> void:
	print("=== 物品：无掉落时保持空 ===")
	var game := _make_game()
	var items: Object = game.call("service", Services.ITEMS)
	check((items.call("inventory") as Array).is_empty(), "开局库存为空")
	check(not bool(items.call("equip", "ghost_eye")), "没库存时不能装备")
	check(not bool(items.call("use", "snow_lotus")), "没库存时不能使用")
