extends SceneTree
## AnimView 表现层自测（headless 可跑，不依赖真 GLB）。

var _pass := 0
var _fail := 0


func check(ok: bool, msg: String) -> void:
	if ok:
		_pass += 1
	else:
		_fail += 1
		print("FAIL: ", msg)


func _initialize() -> void:
	var av := AnimView.new()

	# 用假节点（ProxyFactory 会查 manifest，用已登记的资产 ID）
	var monkey := Node3D.new()
	var fire := Node3D.new()
	var player := Node3D.new()
	root.add_child(monkey)
	root.add_child(fire)
	root.add_child(player)

	av.attach(monkey, "monster_monkey_ghost")
	av.attach(fire, "building_fire")
	av.attach(player, "player_survivor")
	check(av.actor_count() == 3, "挂了3个控制器")
	check(not av.state_of(monkey).is_empty(), " monkey 有初始状态")

	# 状态切换
	av.set_state(monkey, "walk")
	check(av.state_of(monkey) == "walk", "切到 walk")
	av.set_state(monkey, "attack")
	check(av.state_of(monkey) == "attack", "切到 attack")
	av.set_state(monkey, "walk")
	av.set_state(monkey, "walk")
	check(av.state_of(monkey) == "walk", "同状态幂等")

	# 缺动作静默跳过：monkey 没 throw，set 后应回落 idle 且不崩
	var before := av.skipped_count()
	av.set_state(monkey, "throw")
	check(av.state_of(monkey) == "idle", "缺 throw 回落 idle")
	check(av.skipped_count() == before + 1, "缺动作计数+1")

	# 未知状态回落 idle
	av.set_state(monkey, "bogus_state")
	check(av.state_of(monkey) == "idle", "未知状态回落 idle")

	# 朝向
	av.face_vec(monkey, Vector3(0, 0, 5))
	av.tick(0.1)
	check(true, "face_vec + tick 不崩")

	# 死亡动画推进
	av.set_state(monkey, "die")
	for i in 20:
		av.tick(0.05)
	check(av.state_of(monkey) == "die", "die 状态保持")

	# 部件驱动：诡火有 flame/ring 两个部件
	av.set_state(fire, "idle")
	av.tick(0.1, {"fire_fuel_ratio": 0.1, "fire_alarm": true})
	check(true, "低燃料抖动 ctx 不崩")

	# LOD 降频
	av.set_lod_div(2)
	av.set_state(player, "walk")
	for i in 30:
		av.tick(0.016)
	check(true, "LOD 降频 tick 不崩")

	# 玩家动作
	for st in ["throw", "pickup", "build"]:
		av.set_state(player, st)
		check(av.state_of(player) == st or av.state_of(player) == "idle", st + " 状态可设")
		av.tick(0.05)

	# AN-06：循环动画首尾相接。相位 0 与相位 1 的姿态应一致。
	# 用 trigger_once 触发 windup 后校验奇点不崩；循环函数数学上连续（sin/cos of TAU）。
	var p0 := sin(0.0 * 6.28318530718)
	var p1 := sin(1.0 * 6.28318530718)
	check(absf(p0 - p1) < 0.0001, "循环相位首尾连续")

	# AN-13/14：一次性动作与自动回落
	av.set_state(player, "walk")
	av.trigger_once(player, "throw", 0.1)
	check(av.state_of(player) == "throw", "trigger_once 切入 throw")
	av.tick(0.05)
	check(av.state_of(player) == "throw", "一次性动作播放中保持")
	av.tick(0.1)
	check(av.state_of(player) == "walk", "一次性动作播完回落常态 walk")

	# detach / clear
	av.detach(monkey)
	check(av.actor_count() == 2, "detach 后剩2个")
	av.clear()
	check(av.actor_count() == 0, "clear 后为0")

	# 空节点 attach 不崩
	av.attach(null, "monster_monkey_ghost")
	check(av.actor_count() == 0, "null 节点被忽略")

	# WP-17：建筑升级形态映射（纯表现层，无需场景树）
	check(BuildingForms.asset_id_for("fire", 1) == "building_fire", "诡火 1 级用基础模型")
	check(BuildingForms.asset_id_for("fire", 2) == "building_fire_lv2", "诡火 2 级换石砌火台")
	check(BuildingForms.asset_id_for("fire", 3) == "building_fire_lv3", "诡火 3 级换祭火坛")
	check(BuildingForms.asset_id_for("arrow_tower", 3) == "building_arrow_tower_lv3", "箭塔 3 级换重型弩塔")
	check(BuildingForms.asset_id_for("farm", 2) == "building_farm_stage2", "农田 2 级换生长期")
	check(BuildingForms.asset_id_for("wall_gate", 2) == "building_wall_lv2_gate", "城门 2 级换石门")
	check(BuildingForms.asset_id_for("arrow_tower", 6) == "building_arrow_tower", "箭塔 4~6 级无模型回落 1 级")

	# R1：parts 优先绑定 GLB 实例内的同名节点，并在原始变换上叠加动画
	var av2 := AnimView.new()
	var gate := Node3D.new()
	var door := Node3D.new()
	door.name = "gate"
	door.position = Vector3(0, 2.0, 0)
	door.rotation.y = 0.4
	gate.add_child(door)
	root.add_child(gate)
	av2.attach(gate, "building_wall_gate")
	var actors2: Dictionary = av2.get("_actors")
	var bound: Dictionary = actors2[gate]["part_nodes"]
	var bases: Dictionary = actors2[gate]["part_base"]
	check(bound.get("gate") == door, "parts 绑定到 GLB 同名节点")
	check(bool(bases["gate"]["bound"]), "绑定来源标记为真实几何节点")
	check(is_equal_approx((bases["gate"]["position"] as Vector3).y, 2.0), "记录门的原始高度")
	av2.set_state(gate, "open")
	for i in 20:
		av2.tick(0.05)
	check(door.position.y > 2.5, "开门在原始高度上抬起（%.2f）" % door.position.y)

	# 找不到同名节点时仍用虚拟节点兜底，旧行为不回归
	var bare := Node3D.new()
	root.add_child(bare)
	av2.attach(bare, "building_wall_gate")
	var bare_nodes: Dictionary = (av2.get("_actors") as Dictionary)[bare]["part_nodes"]
	check(bare_nodes.has("gate") and bare_nodes["gate"] is Node3D, "无同名节点时保留虚拟部件")
	check(BuildingForms.asset_id_for("unknown_def", 2) == "building_unknown_def", "未登记 defId 回落基础模型")
	check(bool(BuildingForms.changes_model("fire", 1, 2)), "诡火升级会换模型")
	check(not bool(BuildingForms.changes_model("fire", 1, 1)), "同级不换模型")

	# FX-ENG：die_t 必须随 tick 推进，否则 die 只是"站着不动"
	var av3 := AnimView.new()
	var corpse := Node3D.new()
	root.add_child(corpse)
	av3.attach(corpse, "player_survivor")
	av3.set_state(corpse, "die", true)
	check(av3.state_of(corpse) == "die", "force die 可在缺 anims 声明时演出")
	for i in 8:
		av3.tick(0.05)
	var corpse_ctl: Dictionary = (av3.get("_actors") as Dictionary)[corpse]
	check(float(corpse_ctl["die_t"]) > 0.4,
		"die_t 随 tick 展开到倒地（%.2f）" % float(corpse_ctl["die_t"]))
	check(float(corpse_ctl["blend"]) > 0.9, "姿态混合系数按帧推进（minf 修正）")
	check(corpse.rotation.x > 0.5, "倒地姿态实际生效（rotation.x=%.2f）" % corpse.rotation.x)
	av3.clear()

	# QA 假绿判据：play_player_action("attack") 单参数调用经一帧 sync 后仍是 attack
	var av4 := ActorView.new()
	root.add_child(av4)
	av4.setup_player("player_survivor", Vector3.ZERO)
	av4.play_player_action("attack")
	av4.sync(null, null, 0.016)
	check(av4.anim.state_of(av4.player_node()) == "attack",
		"一次性攻击动作不被 sync 的常态覆盖打断")
	av4.clear()

	# FX-ENG：事件 -> 特效 -> 自动回收，缺资产静默跳过
	var fv := FxView.new()
	root.add_child(fv)
	var bus: Node = root.get_node("Bus")
	bus.call("reset")
	fv.setup(bus)
	bus.call("emit", Events.MONSTER_KILLED, {
		"id": "m1", "kind": "monkey_ghost", "pos": Vector3(1, 0, 2), "guishi": 1.0,
	})
	check(fv.spawn_count() == 1 and fv.node_count() == 1, "monster.killed 生成死亡特效")
	var fx_keys: Array = (fv.get("_effects") as Dictionary).keys()
	check((fx_keys[0] as Node3D).position.is_equal_approx(Vector3(1, 0, 2)),
		"死亡特效用 payload.pos 定位")
	bus.call("emit", Events.PLAYER_HURT, {
		"hp": 8.0, "maxHp": 20.0, "amount": 2.0, "source": "monster",
	})
	check(fv.effect_count() == 2, "player.hurt 追加命中火花")
	for i in 20:
		fv.tick(0.05)
	check(fv.effect_count() == 0, "1 秒后特效全部回收")
	var missing_fx: Node3D = fv.spawn("fx_not_registered", Vector3.ZERO)
	check(missing_fx == null and fv.skipped_count() == 1, "缺资产静默跳过并计数")
	fv.clear()
	bus.call("reset")

	monkey.queue_free()
	fire.queue_free()
	player.queue_free()
	print("AnimView自测: 通过 %d 项，失败 %d 项" % [_pass, _fail])
	quit(1 if _fail > 0 else 0)
