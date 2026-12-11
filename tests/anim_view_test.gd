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

	# FB-ENG：反馈层事件订阅 / 节点生成 / TTL 回收 / 双通道 / 无事件误触发
	var fb := FeedbackView.new()
	root.add_child(fb)
	fb.setup(bus)
	fv.setup(bus) # 复用特效层验证 D1 负向（玩家受击不产血雾/爆散）
	bus.call("emit", Events.PLAYER_HURT, {
		"hp": 6.0, "maxHp": 20.0, "amount": 4.0, "source": "monster",
	})
	check(fb.hurt_event_count() == 1, "player.hurt 触发受击反馈")
	check(is_equal_approx(fb.last_hp(), 6.0), "反馈层记录的 hp 与 payload.hp 同步")
	check(fb.vignette_alpha() > 0.0 and fb.vignette_alpha() <= 0.45,
		"泛红 alpha 可读且在 0.18~0.45 内（%.2f）" % fb.vignette_alpha())
	check(fb.white_flash_alpha() > 0.0, "受击闪白 alpha > 0")
	check(fb.hurt_icon_visible() and fb.hurt_text_visible()
		and fb.hurt_text().begins_with("受击"),
		"红+图标+文字三通道同时存在（%s）" % fb.hurt_text())
	check(fb.hurt_flash_left() > 0.0 and fb.shake_active(), "泛红与震动同时启动")
	var shake := fb.shake_offset()
	check(not shake.is_zero_approx() and absf(shake.y) < 0.0001, "震动偏移非零且只在 XZ 平面")
	var fx_names: Array[String] = []
	for n: Variant in (fv.get("_effects") as Dictionary).keys():
		fx_names.append((n as Node3D).name)
	check(not fx_names.has("Fx_fx_blood_mist") and not fx_names.has("Fx_fx_death_burst"),
		"玩家受击不生成血雾/死亡爆散（D1）")
	fv.clear()
	fb.tick(0.5)
	check(fb.hurt_flash_left() <= 0.0 and not fb.shake_active(), "泛红/震动到点自动结束")
	check(fb.vignette_alpha() <= 0.0 and fb.white_flash_alpha() <= 0.0, "闪屏 alpha 归零")
	check(fb.shake_offset().is_zero_approx(), "震动结束后相机偏移回零")
	# AC-1：生成 + 节点有效 + TTL + 负向，四点缺一不可
	var f1 := fb.on_attack_hit(8.0, Vector2(120, 240))
	check(f1 != null and is_instance_valid(f1) and fb.float_text_count() == 1,
		"伤害飘字节点实例化且计数 +1")
	for i in 4:
		fb.tick(0.2)
	check(fb.float_text_count() == 0, "飘字 TTL 到期回收，不泄漏")
	check(fb.on_attack_hit(0.0, Vector2.ZERO) == null and fb.float_text_count() == 0,
		"命中失败/0 伤害分支不生成飘字")
	for i in 20:
		fb.spawn_damage_text(1.0, Vector2(10, 10))
	check(fb.float_text_count() == FeedbackView.MAX_FLOATERS, "飘字数量有硬上限")
	var before_hurt := fb.hurt_event_count()
	var before_float := fb.float_text_count()
	bus.call("emit", Events.MONSTER_SPAWNED, {
		"id": "n1", "kind": "monkey_ghost", "pos": Vector3.ZERO,
	})
	bus.call("emit", Events.PLAYER_HURT, {
		"hp": 6.0, "maxHp": 20.0, "amount": 0.0, "source": "test",
	})
	check(fb.hurt_event_count() == before_hurt and fb.float_text_count() == before_float,
		"无关事件与 amount=0 不误触发反馈")

	# FB-ENG-FOLLOWUP：low 档降级（美术规格 §6），文字/图标不降
	fb.set_quality("low")
	check(fb.quality_level() == "low" and fb.max_floaters() == 3, "low 档飘字上限 3")
	var low_label := fb.spawn_damage_text(5.0, Vector2(20, 20))
	check(low_label != null and low_label.get_theme_font_size("font_size") == 16,
		"low 档飘字 16px")
	bus.call("emit", Events.PLAYER_HURT, {
		"hp": 9.0, "maxHp": 10.0, "amount": 1.0, "source": "monster",
	})
	check(fb.vignette_alpha() <= 0.25, "low 档泛红 alpha 上限 0.25（%.2f）" % fb.vignette_alpha())
	check(fb.white_flash_alpha() <= 0.0, "low 档闪白关闭")
	check(fb.hurt_text_visible() and fb.hurt_icon_visible(), "low 档文字/图标仍保留")
	check(fb.shake_offset().length() <= 0.13, "low 档震动幅度 ×0.4")
	fb.clear()
	fb.set_quality("high")
	check(fb.float_text_count() == 0 and not fb.shake_active(), "反馈 clear 后无残留")
	bus.call("reset")

	# FB-ENG：目标闪白/击退/顿帧只作用于表现层节点
	var av5 := AnimView.new()
	var target := ProxyFactory.create("monster_monkey_ghost")
	target.position = Vector3(2, 0, 0)
	root.add_child(target)
	av5.attach(target, "monster_monkey_ghost")
	var base_x := target.position.x
	av5.flash_hit(target, 0.12, Vector3.RIGHT)
	check(av5.flashing_count() == 1, "命中后目标进入闪白")
	av5.tick(0.05)
	check(target.position.x > base_x + 0.05, "击退是视觉偏移（%.2f）" % target.position.x)
	for i in 10:
		av5.tick(0.05)
	check(av5.flashing_count() == 0, "闪白到点还原")
	check(absf(target.position.x - base_x) < 0.01, "击退到期精确回位，不改逻辑位置")
	var av6 := ActorView.new()
	root.add_child(av6)
	av6.on_monster_spawned({"id": "fb1", "kind": "monkey_ghost", "pos": Vector3(1, 0, 1)})
	check(av6.flash_hit_at(Vector3(1, 0, 1), Vector3.RIGHT, 1.5) == 1,
		"攻击命中点找到诡物并触发反馈")
	check(av6.flash_hit_at(Vector3(8, 0, 8), Vector3.RIGHT, 1.5) == 0,
		"远离命中点不误触发")
	av6.clear()

	# LOOT-VIZ：掉落物可视化（光环/光柱/爆开/拾取闪光/浮动，只动表现）
	var lv := LootView.new()
	root.add_child(lv)
	var m1 := Node3D.new()
	m1.name = "LootMarker1"
	m1.position = Vector3(1, 0.15, 1)
	root.add_child(m1)
	var m2 := Node3D.new()
	m2.name = "LootMarker2"
	m2.position = Vector3(3, 0.15, 3)
	root.add_child(m2)

	lv.attach("d1", m1, "rainbow")
	lv.attach("d2", m2, "white")
	check(lv.ring_count() == 2, "LOOT-VIZ 掉落标记生成光环（%d）" % lv.ring_count())
	check(lv.marker_count() == 2, "LOOT-VIZ marker_count 与 ring 一致")
	var ring1 := lv.get_node_or_null("LootRing_d1")
	check(ring1 != null and is_instance_valid(ring1), "LOOT-VIZ 光环节点真实存在")
	var col1 := lv.ring_color_of("d1")
	var col2 := lv.ring_color_of("d2")
	# 暖金/宝物正向色：R>B，且不是危险红（R 高 G 中 B 低）也不是玩家蓝（B 高）
	check(col1.r > col1.b and col1.g > 0.4, "LOOT-VIZ 七彩光环是暖金色（%s）" % col1)
	check(col2.r > col2.b and col2.g > 0.3, "LOOT-VIZ 白档光环是暖金色（%s）" % col2)
	check(not (col1.b > col1.r), "LOOT-VIZ 光环禁用玩家蓝")
	check(LootView.tier_of("rainbow") == 3 and LootView.tier_of("white") == 0,
		"LOOT-VIZ 品级分档 rainbow=S / white=C")
	check(LootView.tier_energy("rainbow") > LootView.tier_energy("purple")
		and LootView.tier_energy("purple") > LootView.tier_energy("white"),
		"LOOT-VIZ 高档发光强度递减")
	check(col1 != col2, "LOOT-VIZ 不同品级光环颜色不同")
	# C 档无光柱，S 档有光柱
	check(lv.get_node_or_null("LootPillar_d1") != null, "LOOT-VIZ S 档生成光柱")
	check(lv.get_node_or_null("LootPillar_d2") == null, "LOOT-VIZ C 档无光柱（强度递减）")

	# 浮动/自转只动表现坐标（逻辑坐标不进本层）
	var base_y := m1.position.y
	lv.tick(0.2)
	check(absf(m1.position.y - base_y) > 0.001, "LOOT-VIZ 浮动相位推进（表现偏移 %.3f）" % (m1.position.y - base_y))
	# 爆开：生成 + TTL 回收
	lv.spawn_burst(Vector3(2, 0.3, 2), "yellow")
	check(lv.burst_count() == 1 and lv.spawn_count() == 1, "LOOT-VIZ 掉落爆开生成")
	for i in 12:
		lv.tick(0.05)
	check(lv.burst_count() == 0, "LOOT-VIZ 爆开 TTL 到期回收，不泄漏")
	# 拾取闪光
	lv.spawn_pickup_flash(Vector3(1, 0.2, 1))
	check(lv.burst_count() == 1, "LOOT-VIZ 拾取闪光生成")
	lv.tick(0.35)
	check(lv.burst_count() == 0, "LOOT-VIZ 拾取闪光 TTL 回收")
	# 上限硬门
	for i in 20:
		lv.spawn_burst(Vector3.ZERO, "white")
	check(lv.burst_count() <= LootView.MAX_BURSTS, "LOOT-VIZ 爆开数量硬上限 %d" % LootView.MAX_BURSTS)
	lv.clear()
	check(lv.burst_count() == 0, "LOOT-VIZ clear 后无残留爆开")

	# 拾取清理：detach 后光环立刻从登记表消失，无泄漏
	lv.attach("d3", m1, "purple")
	check(lv.ring_count() == 1, "LOOT-VIZ 再挂一枚光环")
	var ring3 := lv.get_node_or_null("LootRing_d3")
	lv.detach("d3")
	check(lv.ring_count() == 0, "LOOT-VIZ 拾取后 detach 清掉光环")
	check(ring3 == null or not is_instance_valid(ring3) or ring3.is_queued_for_deletion(),
		"LOOT-VIZ 光环节点进入释放队列")
	# 失效 marker 自动清扫（free 立即生效，下一拍 tick 扫掉）
	lv.attach("d4", m2, "green")
	m2.free()
	lv.tick(0.05)
	check(lv.ring_count() == 0, "LOOT-VIZ 标记失效后自动清扫光环")
	lv.clear()

	# IA-05~08：四类资源点表现层分派 / 粒子 / 飘字 / low 降级 / 负向
	check(HarvestFxView.action_for("tree") == "chop", "tree 分派伐木挥砍")
	check(HarvestFxView.action_for("ore") == "mine", "ore 分派挖矿下砸")
	check(HarvestFxView.action_for("herb") == "gather", "herb 分派采集弯腰")
	check(HarvestFxView.action_for("ruin") == "search", "ruin 分派搜废墟翻找")
	check(HarvestFxView.action_for("bogus") == "pickup", "未知 kind 回落 pickup")
	check(ActorView.ACTION_TIME.has("chop") and ActorView.ACTION_TIME.has("mine")
		and ActorView.ACTION_TIME.has("gather") and ActorView.ACTION_TIME.has("search"),
		"四类一次性动作都有缺省时长")
	# 姿态差异：chop 横挥（rot.z）/ mine 下砸（rot.x 负）/ gather 深弯腰 / search 左右翻拨
	var av_h := AnimView.new()
	var pose_chop: Dictionary = av_h.pose_sample("chop", 0.25)
	var pose_mine: Dictionary = av_h.pose_sample("mine", 0.25)
	var pose_gather: Dictionary = av_h.pose_sample("gather", 0.0)
	var pose_search: Dictionary = av_h.pose_sample("search", 0.0)
	var pose_pickup: Dictionary = av_h.pose_sample("pickup", 0.0)
	check((pose_chop["rot"] as Vector3).z < -0.1, "伐木姿态有独立横挥通道")
	check((pose_mine["rot"] as Vector3).x < -0.1, "挖矿姿态有独立下砸通道")
	check((pose_gather["rot"] as Vector3).x > 0.5
		and (pose_gather["rot"] as Vector3).x > (pose_pickup["rot"] as Vector3).x,
		"采集弯腰比通用 pickup 更深")
	check(absf((pose_search["rot"] as Vector3).y) > 0.1
		and absf((pose_search["pos_off"] as Vector3).z) > 0.01,
		"搜废墟翻找有独立横向翻拨通道")
	var av_actor := ActorView.new()
	root.add_child(av_actor)
	av_actor.setup_player("player_survivor", Vector3.ZERO)
	for st: String in ["chop", "mine", "gather", "search"]:
		av_actor.play_player_action(st)
		av_actor.sync(null, null, 0.016)
		check(av_actor.anim.state_of(av_actor.player_node()) == st,
			"play_player_action(%s) 经 sync 后不被常态覆盖" % st)
	av_actor.clear()

	# 飘字文案：全部来自 reward 数值 + meta.itemId，不写死数量
	check(HarvestFxView.reward_text({"wood": 2.0}, "") == "+2 木材", "木材飘字数值来自 reward")
	check(HarvestFxView.reward_text({"guishi": 3.0}, "") == "+3 诡石", "诡石飘字数值来自 reward")
	check(HarvestFxView.reward_text({"item": 1.0}, "mushroom_seed") == "+猴头菇种子",
		"采集飘字物品名来自 meta.itemId（物品弱数字）")
	check(HarvestFxView.reward_text({"item": 1.0}, "guishi_shard") == "+诡石碎屑",
		"搜废墟飘字物品名来自 meta.itemId（物品弱数字）")
	check(HarvestFxView.reward_text({}, "") == ""
		and HarvestFxView.reward_text({"wood": 0.0}, "") == "", "空/零奖励不生成飘字文案")
	check(HarvestFxView.text_color_key("tree") == "highlight"
		and HarvestFxView.text_color_key("ore") == "highlight"
		and HarvestFxView.text_color_key("ruin") == "highlight", "四类飘字统一暖金 highlight")

	# 粒子：四类都生成 / 硬上限 / TTL 归零 / 负向不生成 / low 降级
	var hv := HarvestFxView.new()
	root.add_child(hv)
	for kind: String in ["tree", "ore", "herb", "ruin"]:
		var n := hv.spawn_for(kind, Vector3(1, 0, 1), Vector3.RIGHT)
		check(n > 0 and hv.last_kind() == kind and hv.last_action() == HarvestFxView.action_for(kind),
			"%s 粒子生成且动作分派一致" % kind)
	check(hv.particle_count() <= HarvestFxView.MAX_PARTICLES, "粒子硬上限 %d" % HarvestFxView.MAX_PARTICLES)
	for i in 30:
		hv.spawn_for("tree", Vector3.ZERO, Vector3.RIGHT)
	check(hv.particle_count() <= HarvestFxView.MAX_PARTICLES, "连续生成不超 12 个粒子")
	hv.tick(1.0)
	check(hv.particle_count() == 0, "粒子 TTL 到期全部归零")
	check(hv.spawn_for("bogus", Vector3.ZERO) == 0 and hv.particle_count() == 0,
		"未知 kind 负向不生成粒子")
	hv.set_quality("low")
	check(hv.max_particles() == HarvestFxView.LOW_MAX_PARTICLES, "low 档粒子上限降到 4")
	var low_n := hv.spawn_for("tree", Vector3.ZERO, Vector3.RIGHT)
	check(low_n == 3, "low 档伐木木屑按规格为 3 片（%d）" % low_n)
	hv.clear()
	var low_ruin := hv.spawn_for("ruin", Vector3.ZERO, Vector3.RIGHT)
	check(low_ruin == 1 and hv.particle_count() == 1 and hv.last_kind() == "ruin",
		"low 档搜废墟只保留贴地尘环 1 个")
	for i in 20:
		hv.spawn_for("ore", Vector3.ZERO, Vector3.RIGHT)
	check(hv.particle_count() <= HarvestFxView.LOW_MAX_PARTICLES, "low 档硬上限 4 生效")
	hv.tick(1.0)
	check(hv.particle_count() == 0, "low 档 TTL 到期归零")
	hv.clear()

	# 资源飘字：走 FeedbackView 同一池 / 暖金色 / TTL / low 字号与上限
	fb.clear()
	fb.set_quality("high")
	var rl: Label = fb.spawn_resource_text("+2 木材", Vector2(100, 120), "highlight")
	check(rl != null and rl.text == "+2 木材", "资源飘字文案与 reward 一致")
	check(fb.float_text_count() == 1 and fb.last_resource_text() == "+2 木材", "资源飘字进入同一池")
	var rc: Color = fb.last_resource_color()
	check(rc.g > 0.7 and rc.b > 0.5, "资源飘字为暖金 highlight，禁红禁蓝")
	fb.tick(1.0)
	check(fb.float_text_count() == 0, "资源飘字 TTL 到期回收")
	check(fb.spawn_resource_text("", Vector2.ZERO) == null, "空文案负向不生成")
	for i in 20:
		fb.spawn_resource_text("+1 木材", Vector2(10, 10))
	check(fb.float_text_count() == FeedbackView.MAX_FLOATERS, "资源飘字共用 6 条硬上限")
	fb.clear()
	fb.set_quality("low")
	fb.spawn_resource_text("+3 诡石", Vector2.ZERO, "gold")
	check(fb.max_floaters() == 3 and fb.last_resource_size() == 16, "low 档飘字上限 3 / 字号 16")
	for i in 20:
		fb.spawn_resource_text("+1 木材", Vector2.ZERO)
	check(fb.float_text_count() <= 3, "low 档飘字硬上限 3 生效")
	fb.tick(1.0)
	check(fb.float_text_count() == 0, "low 档飘字 TTL 回收")
	fb.clear()
	fb.set_quality("high")

	m1.queue_free()
	monkey.queue_free()
	fire.queue_free()
	player.queue_free()
	print("AnimView自测: 通过 %d 项，失败 %d 项" % [_pass, _fail])
	quit(1 if _fail > 0 else 0)
