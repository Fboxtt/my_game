extends "res://tests/testkit.gd"
## 站点 NPC 与同伴模块自测：对白、赠礼、好感、招募、加成、击杀收入。

func _run() -> void:
	_test_setup_and_talk()
	_test_gift()
	_test_recruit()
	_test_bonus_and_income()
	_test_unknown_npc()


func _make_game() -> Object:
	var eco := FakeEconomy.new()
	var items := FakeItems.new()
	for id: String in ["mushroom_seed", "wenshanxiang", "ghost_skin"]:
		items.call("add_def", id, {})
	return make_game([NpcModule.new()], {
		Services.ECONOMY: eco,
		Services.ITEMS: items,
	})


## 连续赠礼 times 次（每次先补一件库存）。
func _gift_times(items: Object, npc: Object, npc_id: String, item_id: String, times: int) -> void:
	for i: int in times:
		items.call("grant", item_id)
		npc.call("gift", npc_id, item_id)


func _kill(guishi: float) -> void:
	bus().call("emit", Events.MONSTER_KILLED, {
		"id": "m1", "kind": "monkey_ghost", "pos": Vector3.ZERO, "guishi": guishi,
	})


func _test_setup_and_talk() -> void:
	print("=== NPC：服务与对白 ===")
	var game := _make_game()
	var npc: Object = game.call("service", Services.NPC)
	var cfg: Dictionary = game.data().call("cfg", "npc")
	var entries: Array = cfg.get("npcs", [])
	var hou_def: Dictionary = entries[0]
	check(npc != null, "npc 服务已注册")                                   # 1
	check(int(npc.call("affinity_of", "hou")) == 0, "初始好感为 0")          # 2
	check(not bool(npc.call("recruited", "hou")), "初始未招募")              # 3
	check(str(npc.call("talk", "hou")) == str(hou_def.get("greeting", "")), "未招募用 greeting")  # 4
	check((npc.call("companions") as Array).is_empty(), "初始无同伴")        # 5
	check(is_equal_approx(float(npc.call("bonus_of", "guishiMul")), 0.0), "初始加成为 0")  # 6


func _test_gift() -> void:
	print("=== NPC：赠礼与好感事件 ===")
	var game := _make_game()
	var npc: Object = game.call("service", Services.NPC)
	var items: Object = game.call("service", Services.ITEMS)
	var events: Array = []
	bus().call("on", Events.NPC_AFFINITY, func(p: Dictionary) -> void: events.append(p))

	# 送错礼物：hou 喜欢 mushroom_seed，给 ghost_skin
	items.call("add_def", "ghost_skin", {})
	items.call("grant", "ghost_skin")
	check(not bool(npc.call("gift", "hou", "ghost_skin")), "送错礼物返回 false")        # 7
	check(int(items.call("count_of", "ghost_skin")) == 1, "送错礼物不消耗物品")          # 8
	check(int(npc.call("affinity_of", "hou")) == 0, "送错礼物不加好感")                  # 9
	check(events.is_empty(), "送错礼物不发好感事件")                                    # 10

	# 库存不足
	check(not bool(npc.call("gift", "hou", "mushroom_seed")), "没有库存时赠礼失败")      # 11
	check(int(npc.call("affinity_of", "hou")) == 0, "失败赠礼不加好感")                  # 12
	check(events.is_empty(), "失败赠礼不发事件")                                        # 13

	# 送对礼物
	items.call("grant", "mushroom_seed")
	check(bool(npc.call("gift", "hou", "mushroom_seed")), "送对礼物成功")                # 14
	check(int(items.call("count_of", "mushroom_seed")) == 0, "送对礼物消耗物品")          # 15
	check(int(npc.call("affinity_of", "hou")) == 1, "好感 +1")                           # 16
	check(events.size() == 1, "发出一次好感事件")                                       # 17
	var p: Dictionary = events[0]
	check(str(p.get("npcId", "")) == "hou", "好感事件带 npcId")                          # 18
	check(int(p.get("affinity", 0)) == 1, "好感事件带当前 affinity")                     # 19

	_gift_times(items, npc, "hou", "mushroom_seed", 2)
	check(int(npc.call("affinity_of", "hou")) == 3, "累计好感 3")                        # 20
	check(events.size() == 3, "累计三次好感事件")                                       # 21


func _test_recruit() -> void:
	print("=== NPC：招募阈值与招募事件 ===")
	var game := _make_game()
	var npc: Object = game.call("service", Services.NPC)
	var items: Object = game.call("service", Services.ITEMS)
	var events: Array = []
	bus().call("on", Events.NPC_RECRUITED, func(p: Dictionary) -> void: events.append(p))
	var cfg: Dictionary = game.data().call("cfg", "npc")
	var entries: Array = cfg.get("npcs", [])
	var hou_def: Dictionary = entries[0]

	_gift_times(items, npc, "hou", "mushroom_seed", 2)
	check(not bool(npc.call("recruit", "hou")), "好感 2 未达阈值不能招募")                # 22
	check(not bool(npc.call("recruited", "hou")), "招募失败后仍未招募")                  # 23
	check(events.is_empty(), "招募失败不发事件")                                        # 24

	_gift_times(items, npc, "hou", "mushroom_seed", 1)
	check(bool(npc.call("recruit", "hou")), "好感达 3 招募成功")                         # 25
	check(bool(npc.call("recruited", "hou")), "招募后状态为已招募")                      # 26
	check((npc.call("companions") as Array).has("hou"), "同伴列表含 hou")                # 27
	check(events.size() == 1, "发出一次招募事件")                                       # 28
	var p: Dictionary = events[0]
	check(str(p.get("npcId", "")) == "hou", "招募事件带 npcId")                          # 29
	check(not bool(npc.call("recruit", "hou")), "重复招募失败")                          # 30
	check(events.size() == 1, "重复招募不重复发事件")                                   # 31
	check(str(npc.call("talk", "hou")) == str(hou_def.get("line", "")), "招募后用 line")  # 32


func _test_bonus_and_income() -> void:
	print("=== NPC：bonus 求和与击杀额外收入 ===")
	var game := _make_game()
	var npc: Object = game.call("service", Services.NPC)
	var items: Object = game.call("service", Services.ITEMS)
	var eco: Object = game.call("service", Services.ECONOMY)

	# 无同伴时击杀：FakeEconomy 只入账 payload.guishi
	var before := float(eco.call("get_guishi"))
	_kill(10.0)
	check(is_equal_approx(float(eco.call("get_guishi")), before + 10.0), "无同伴击杀只入基础诡石")  # 33

	_gift_times(items, npc, "hou", "mushroom_seed", 3)
	check(bool(npc.call("recruit", "hou")), "招募 hou 成功")                             # 34
	check(is_equal_approx(float(npc.call("bonus_of", "guishiMul")), 0.15), "hou 的 guishiMul 0.15")  # 35

	_gift_times(items, npc, "wang_kui", "wenshanxiang", 5)
	check(bool(npc.call("recruit", "wang_kui")), "招募王奎成功")                         # 36
	check(is_equal_approx(float(npc.call("bonus_of", "damageMul")), 0.2), "王奎 damageMul 0.2")  # 37
	check(is_equal_approx(float(npc.call("bonus_of", "guishiMul")), 0.15), "不同加成键互不干扰")  # 38

	_gift_times(items, npc, "appraiser", "ghost_skin", 4)
	check(bool(npc.call("recruit", "appraiser")), "招募鉴定师成功")                      # 39
	check(is_equal_approx(float(npc.call("bonus_of", "visibilityMul")), 0.3), "鉴定师 visibilityMul 0.3")  # 40
	check((npc.call("companions") as Array).size() == 3, "三名同伴")                     # 41
	check(is_equal_approx(float(npc.call("bonus_of", "noSuchKey")), 0.0), "未知加成键返回 0")  # 42

	# 有 guishiMul 同伴时击杀：基础 10 + 额外 10 * 0.15
	before = float(eco.call("get_guishi"))
	_kill(10.0)
	check(is_equal_approx(float(eco.call("get_guishi")), before + 11.5), "击杀额外 +10*0.15 诡石")  # 43

	before = float(eco.call("get_guishi"))
	_kill(0.0)
	check(is_equal_approx(float(eco.call("get_guishi")), before), "零诡石击杀不加钱")    # 44


func _test_unknown_npc() -> void:
	print("=== NPC：不存在的 NPC ===")
	var game := _make_game()
	var npc: Object = game.call("service", Services.NPC)
	var items: Object = game.call("service", Services.ITEMS)
	var events: Array = []
	bus().call("on", Events.NPC_AFFINITY, func(p: Dictionary) -> void: events.append(p))
	check(str(npc.call("talk", "nobody")).is_empty(), "不存在的 NPC 没有对白")            # 45
	check(int(npc.call("affinity_of", "nobody")) == 0, "不存在的 NPC 好感为 0")           # 46
	check(not bool(npc.call("recruited", "nobody")), "不存在的 NPC 未招募")              # 47
	check(not bool(npc.call("recruit", "nobody")), "不存在的 NPC 不能招募")              # 48
	check(not bool(npc.call("gift", "nobody", "mushroom_seed")), "不存在的 NPC 不能赠礼")  # 49
	check(not (npc.call("companions") as Array).has("nobody"), "不存在的 NPC 不在同伴列表")  # 50
	check(events.is_empty(), "不存在的 NPC 不发好感事件")                                # 51

	items.call("grant", "mushroom_seed")
	npc.call("gift", "nobody", "mushroom_seed")
	check(int(items.call("count_of", "mushroom_seed")) == 1, "给不存在的 NPC 送礼不消耗物品")  # 52
