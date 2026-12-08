extends "res://tests/testkit.gd"
## interact 模块自测。

var it: Object
var mind: Object
var game: Object


func _run() -> void:
	game = make_game([InteractModule.new()])
	it = game.call("service", Services.INTERACT)
	check(it != null, "interact 服务已注册")

	# 22 种互动定义
	check(int(it.call("action_ids").size()) == 22, "22 种互动已配置")
	var pickup: Dictionary = it.call("action_def", "pickup")
	check(str(pickup.get("name", "")) == "拾取", "拾取动作定义")
	check(str(pickup.get("detect", "")) == "screen", "拾取用屏幕投影检测")
	var chop: Dictionary = it.call("action_def", "chop_tree")
	check(str(chop.get("detect", "")) == "grid", "砍树用网格查表")

	# 注册目标
	check(bool(it.call("register_target", "tree1", "chop_tree", Vector3(1, 0, 0), "grid")), "注册树")
	check(bool(it.call("register_target", "npc1", "talk", Vector3(2, 0, 0), "distance", {"npc": true})), "注册NPC")
	check(not bool(it.call("register_target", "bad", "unknown_action", Vector3.ZERO)), "未知动作拒绝")
	check(int(it.call("target_count")) == 2, "2 个目标")

	# 三层检测
	var h := str(it.call("hover_at", Vector3(1.5, 0, 0), "grid"))
	check(h == "tree1", "网格查表命中树")
	h = str(it.call("hover_at", Vector3(2.5, 0, 0), "distance"))
	check(h == "npc1", "距离检测命中NPC")
	h = str(it.call("hover_at", Vector3(100, 0, 100), "distance"))
	check(h.is_empty(), "远处无目标")
	check(str(it.call("hovered")).is_empty(), "悬停清空")

	# 可用性判定
	it.call("register_target", "gate1", "gate", Vector3(0, 0, 0), "grid", {"damaged": false})
	var gate_repair: Dictionary = it.call("probe", "gate1")
	# gate 动作无 requires，应可用
	check(bool(gate_repair.get("ok", false)), "无前置条件的互动可用")
	it.call("remove_target", "gate1")
	it.call("register_target", "broken1", "repair", Vector3(0, 0, 0), "grid", {"damaged": false})
	var not_damaged: Dictionary = it.call("probe", "broken1")
	check(not bool(not_damaged.get("ok", true)), "完好建筑拒绝修理")
	check(str(not_damaged.get("reason", "")).contains("完好"), "拒绝原因正确")

	# 执行互动 + 奖励
	var chop_result: Dictionary = it.call("perform", "tree1")
	check(bool(chop_result.get("ok", false)), "砍树成功")
	var reward: Dictionary = chop_result.get("reward", {})
	check(float(reward.get("wood", 0)) == 2.0, "砍树得 2 木材")

	# 一次性互动 consume 后移除
	it.call("register_target", "item1", "pickup", Vector3(0, 0, 0), "screen", {"consume": true})
	check(bool(it.call("perform", "item1").get("ok", false)), "拾取成功")
	check(not bool(it.call("has_target", "item1")), "consume 后目标移除")

	# 拒绝反馈
	check(not bool(it.call("perform", "broken1").get("ok", true)), "不可用互动被拒绝")

	# 目标不存在
	var missing: Dictionary = it.call("perform", "nope")
	check(not bool(missing.get("ok", true)), "不存在的目标拒绝")

	# 补刀动作定义（用户明确：补刀和光圈无关）
	var finish: Dictionary = it.call("action_def", "finish")
	check(str(finish.get("requires", "")) == "trapped", "补刀只要求被夹住")
	check(float(finish.get("reward", {}).get("guishi", 0)) == 1.0, "补刀得 1 诡石")

	# 理智联动配置（无 mind 服务时不崩）
	it.call("register_target", "npc2", "talk", Vector3(3, 0, 0), "distance", {"npc": true})
	var talk: Dictionary = it.call("perform", "npc2", {"affinity": 60})
	check(bool(talk.get("ok", false)), "高好感对话成功")

	# 动作总数不变
	check(int(it.call("action_ids").size()) == 22, "动作数保持 22")

	# WP-21：奖励真实到账（之前只发事件无人接收）
	var eco_fake := RewardFake.new()
	var vis_fake := RewardFake.new()
	var item_fake := RewardFake.new()
	var g2 := make_game([InteractModule.new()], {
		Services.ECONOMY: eco_fake, Services.VISION: vis_fake, Services.ITEMS: item_fake,
	})
	var it2: Object = g2.call("service", Services.INTERACT)
	it2.call("register_target", "mine1", "mine_vein", Vector3(1, 0, 0), "grid")
	var mine: Dictionary = it2.call("perform", "mine1")
	check(is_equal_approx(float(eco_fake.added), 3.0), "挖矿 3 诡石真实入账")
	check(float(mine.get("reward", {}).get("guishi", 0)) == 3.0, "挖矿奖励回执正确")
	it2.call("register_target", "tree2", "chop_tree", Vector3(2, 0, 0), "grid")
	it2.call("perform", "tree2")
	check(is_equal_approx(float(vis_fake.wood_added), 2.0), "砍树 2 木材真实入账")
	it2.call("register_target", "herb1", "gather", Vector3(3, 0, 0), "screen", {"itemId": "item_wood"})
	var gathered: Dictionary = it2.call("perform", "herb1")
	check(item_fake.granted_id == "item_wood", "采集物品真实入包")
	check(float(gathered.get("reward", {}).get("item", 0)) == 1.0, "采集回执正确")


## 轻量假账本：只记录调用，验证 interact 的奖励分发。
class RewardFake extends RefCounted:
	var added: float = 0.0
	var wood_added: float = 0.0
	var granted_id: String = ""

	func add(amount: float) -> void:
		added += amount

	func add_wood(amount: float) -> float:
		wood_added += amount
		return amount

	func grant(item_id: String) -> bool:
		granted_id = item_id
		return true
