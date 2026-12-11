class_name AnimView
extends RefCounted
## 程序化动画表现层（WP-13 / TASKBOARD_R2 第 2 节）。
##
## 设计原则（MOTION_AND_INTERACTION.md 1.3）：
##   - 逻辑模块只决定「现在是什么状态」，不碰动画
##   - 本层读状态，程序化驱动节点的位移/旋转/缩放与运动部件
##   - 缺动作静默跳过，绝不 push_error——资产缺动作是常态，不能崩
##
## 为什么不用 AnimationPlayer：仓库 GLB 都是程序化低面模型（单 mesh / 无骨骼 / 无动画轨），
## manifest 的 spec.anims 只是「语义声明」。所以这里用时间函数直接算姿态，
## 这样不依赖美术、能在 headless 下测试、且远处单位能降频省性能。

## 过渡混合时长（秒）。walk -> attack 不瞬切。
const BLEND_TIME := 0.15
## 倒地姿态展开时长（秒），与 ActorView.DIE_TIME 一致。
## die_t 只在 tick 里推进，set_state/trigger_once 只负责清零。
const DIE_POSE_TIME := 0.6
## 朝向插值系数（每秒），避免瞬转。
const TURN_RATE := 10.0
## 循环动画相位总是归一到 [0,1)。
const TAU := 6.28318530718
## 命中反馈（FB-ENG）：闪白覆写色 / 击退幅度 / 视觉顿帧时长。
## 顿帧只冻结本节点相位推进，绝不改 Engine.time_scale 或逻辑 tick。
const FLASH_COLOR := Color(1, 0.9529, 0.8157, 1.0) # #fff3d0 近白，非纯白爆点
const KB_AMPLITUDE := 0.35
const HITSTOP_TIME := 0.05
## 共享的白色闪材质：只建一次，避免逐次命中分配材质。
static var _flash_material: StandardMaterial3D = null

## 控制器：node -> { node, asset_id, anims, parts, state, prev, blend, t, phase,
##                   facing, target_facing, lod, alive, die_t, part_nodes, ... }
var _actors: Dictionary = {}
## LOD 降频：远处单位只每 N 帧更新相位。0 = 全速。
var _lod_div: int = 1
## 全局时间（秒），驱动所有周期动画。
var _time: float = 0.0
## 统计：跳过的缺动作次数（自检用）。
var _skipped: int = 0

## 合法状态集合。未知状态一律映射到 idle。
const STATES: Array[String] = ["idle", "walk", "attack", "die", "fly", "drag",
	"windup", "throw", "pickup", "build", "open", "reveal",
	"chop", "mine", "gather", "search"]


func _init() -> void:
	pass


## 挂载一个节点的动画控制器。asset_id 决定有哪些动作/部件。
func attach(node: Node3D, asset_id: String) -> void:
	if node == null:
		return
	var spec: Dictionary = ProxyFactory.spec_of(asset_id)
	var anims: Array = spec.get("anims", [])
	var parts: Array = spec.get("parts", [])
	_actors[node] = {
		"node": node,
		"asset_id": asset_id,
		"anims": anims.duplicate(),
		"parts": parts.duplicate(),
		"state": "idle",
		"prev": "idle",
		"blend": 1.0,
		"t": 0.0,
		"phase": 0.0,
		"lod_phase": 0.0,
		"facing": 0.0,
		"target_facing": 0.0,
		"part_nodes": {},
		"part_base": {},
		"attack_fired": false,
		"die_t": 0.0,
		"once_state": "",
		"once_left": 0.0,
		"normal_state": "idle",
		"scale": node.scale,
		"base_y": node.position.y,
		"flash_left": 0.0,
		"flash_total": 0.0,
		"flash_mats": {},
		"kb_left": 0.0,
		"kb_total": 0.0,
		"kb_applied": Vector3.ZERO,
		"kb_dir": Vector3.RIGHT,
		"hitstop_left": 0.0,
	}
	# 优先绑定 GLB 实例里的同名节点；找不到才用空的虚拟驱动节点兜底。
	# 直接驱动几何节点时要记下它的原始变换，动画只在此基础上叠加偏移。
	var holder := Node3D.new()
	holder.name = "AnimParts"
	node.add_child(holder)
	var part_nodes: Dictionary = _actors[node]["part_nodes"]
	var part_base: Dictionary = _actors[node]["part_base"]
	for p: Variant in parts:
		var part: Dictionary = p if p is Dictionary else {}
		var node_name := str(part.get("node", ""))
		if node_name.is_empty():
			continue
		var bound: Node3D = _find_named(node, node_name)
		var part_node: Node3D
		if bound != null:
			part_node = bound
		else:
			part_node = Node3D.new()
			part_node.name = "Part_" + node_name
			holder.add_child(part_node)
		part_nodes[node_name] = part_node
		part_base[node_name] = {
			"position": part_node.position,
			"rotation": part_node.rotation,
			"scale": part_node.scale,
			"bound": bound != null,
		}


## 在节点子树里按名字找部件（深度优先）。找不到返回 null。
static func _find_named(root: Node, target: String) -> Node3D:
	if root.name == target and root is Node3D:
		return root as Node3D
	for child: Node in root.get_children():
		var found := _find_named(child, target)
		if found != null:
			return found
	return null


## 卸载控制器。
func detach(node: Node3D) -> void:
	if _actors.has(node):
		_restore_flash(_actors[node])
	_actors.erase(node)


## 清空全部控制器（重开时用）。
func clear() -> void:
	for node: Variant in _actors.keys():
		_restore_flash(_actors[node])
	_actors.clear()
	_time = 0.0
	_skipped = 0


## 设置 LOD 降频档：0=全速，1=半速，2=1/3 速……
func set_lod_div(div: int) -> void:
	_lod_div = maxi(0, div)


## 切换状态。相同状态幂等；缺失动作静默跳过（回落到 idle 姿态）。
## force=true 跳过 anims 声明检查：死亡必须能演出，美术侧漏声明也不能"站着死"。
func set_state(node: Node3D, state: String, force: bool = false) -> void:
	if not _actors.has(node):
		return
	var c: Dictionary = _actors[node]
	var next := state
	if not STATES.has(next):
		next = "idle"
	# 一次性动作播放期间：只更新常态，不打断当前动作
	if str(c["once_state"]) != "":
		c["normal_state"] = next
		return
	c["normal_state"] = next
	if str(c["state"]) == next:
		return
	# 目标动作不存在 → 静默跳过，维持 idle
	var anims: Array = c["anims"]
	if not anims.is_empty() and not anims.has(next) and next != "idle" and not force:
		_skipped += 1
		next = "idle"
	c["prev"] = c["state"]
	c["state"] = next
	c["blend"] = 0.0
	if next == "die":
		c["die_t"] = 0.0
	c["attack_fired"] = false


## 临时触发一次性动作（AN-13 windup / AN-14 reveal / AN-12 throw）。
## 播放 duration 秒后自动回落到当前常态状态。
func trigger_once(node: Node3D, action: String, duration: float) -> void:
	if not _actors.has(node):
		return
	var c: Dictionary = _actors[node]
	c["once_state"] = action
	c["once_left"] = duration
	# 立即切入动作，但不改常态 state
	c["prev"] = c["state"]
	c["state"] = action
	c["blend"] = 0.0
	if action == "die":
		c["die_t"] = 0.0
	c["attack_fired"] = false


## 命中反馈（FB-ENG）：目标闪白 + 轻微击退 + 视觉顿帧。
## 只改表现层节点：材质覆写可还原，位移按帧差分施加并在到期后精确回位。
func flash_hit(node: Node3D, duration: float = 0.12, dir: Vector3 = Vector3.RIGHT) -> void:
	if not _actors.has(node) or not is_instance_valid(node):
		return
	var c: Dictionary = _actors[node]
	# 连续命中不重复捕获材质：保留第一次记录的原值，只延长计时。
	if float(c["flash_left"]) <= 0.0:
		var mats: Dictionary = {}
		_collect_meshes(node, mats)
		c["flash_mats"] = mats
		var white := _white_material()
		for mi: Variant in mats.keys():
			(mi as MeshInstance3D).material_override = white
	var total := maxf(duration, 0.01)
	c["flash_total"] = total
	c["flash_left"] = total
	c["kb_total"] = total
	c["kb_left"] = total
	c["kb_dir"] = dir.normalized() if dir.length_squared() > 0.0001 else Vector3.RIGHT
	c["kb_applied"] = Vector3.ZERO
	c["hitstop_left"] = HITSTOP_TIME


static func _collect_meshes(root: Node, out: Dictionary) -> void:
	if root is MeshInstance3D:
		out[root] = (root as MeshInstance3D).material_override
	for child: Node in root.get_children():
		_collect_meshes(child, out)


static func _white_material() -> StandardMaterial3D:
	if _flash_material == null:
		var m := StandardMaterial3D.new()
		m.albedo_color = FLASH_COLOR
		m.emission_enabled = true
		m.emission = FLASH_COLOR
		m.emission_energy_multiplier = 1.0
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_flash_material = m
	return _flash_material


static func _restore_flash(c: Dictionary) -> void:
	var mats: Dictionary = c.get("flash_mats", {})
	for mi: Variant in mats.keys():
		if is_instance_valid(mi):
			(mi as MeshInstance3D).material_override = mats[mi]
	c["flash_mats"] = {}
	c["flash_left"] = 0.0


## 设置目标朝向（弧度），用于按速度方向转身。
func face(node: Node3D, angle: float) -> void:
	if _actors.has(node):
		_actors[node]["target_facing"] = angle


## 按速度向量设置朝向（骨架静止面朝 +X，故用 atan2(z, x)）。
func face_vec(node: Node3D, velocity: Vector3) -> void:
	if velocity.length_squared() < 0.0004:
		return
	face(node, atan2(velocity.z, velocity.x))


## 每帧推进所有动画。ctx 可含：
##   { "fire_fuel_ratio": float, "fire_alarm": bool } —— 诡火燃料不足抖动加剧
func tick(delta: float, ctx: Dictionary = {}) -> void:
	_time += delta
	var lod_step := _lod_div + 1
	for node: Variant in _actors.keys():
		var c: Dictionary = _actors[node]
		var n := node as Node3D
		if not is_instance_valid(n):
			_actors.erase(node)
			continue
		# LOD 降频：远处单位相位更新变慢，但过渡/朝向仍按帧推进
		var lod_count := int(c["lod_phase"]) + 1
		c["lod_phase"] = lod_count
		var advance := delta
		if lod_count % lod_step != 0:
			advance = 0.0
		# FB-ENG 命中顿帧：只冻结本节点相位推进，逻辑 tick / Engine.time_scale 不受影响。
		if float(c.get("hitstop_left", 0.0)) > 0.0:
			c["hitstop_left"] = maxf(0.0, float(c["hitstop_left"]) - delta)
			advance = 0.0
		c["t"] = float(c["t"]) + advance
		# minf：mini 是整数版本，传浮点会把 0.x 截成 0，混合永远停在上一姿态。
		c["blend"] = minf(1.0, float(c["blend"]) + delta / BLEND_TIME)

		# 一次性动作倒计时：播完回落到常态
		if str(c["once_state"]) != "":
			c["once_left"] = float(c["once_left"]) - delta
			if float(c["once_left"]) <= 0.0:
				c["once_state"] = ""
				var back := str(c["normal_state"])
				c["prev"] = c["state"]
				c["state"] = back
				c["blend"] = 0.0

		# FB-ENG 命中反馈计时：闪白到点还原材质；击退按帧差分施加并精确回位。
		if float(c.get("flash_left", 0.0)) > 0.0:
			c["flash_left"] = maxf(0.0, float(c["flash_left"]) - delta)
			if float(c["flash_left"]) <= 0.0:
				_restore_flash(c)
		if float(c.get("kb_left", 0.0)) > 0.0 and is_instance_valid(n):
			c["kb_left"] = maxf(0.0, float(c["kb_left"]) - delta)
			var raw := clampf(float(c["kb_left"]) / maxf(float(c["kb_total"]), 0.001), 0.0, 1.0)
			var k := raw * raw # ease-out：前段快速回弹、尾段柔和收敛
			var target_kb: Vector3 = (c["kb_dir"] as Vector3) * (KB_AMPLITUDE * k)
			var applied: Vector3 = c["kb_applied"]
			n.position += target_kb - applied
			c["kb_applied"] = target_kb

		var state := str(c["state"])
		# 倒地姿态按时间展开；原来 die_t 只清零不推进，die 状态看起来仍是站着。
		if state == "die":
			c["die_t"] = minf(1.0, float(c["die_t"]) + delta / DIE_POSE_TIME)
		var phase := fmod(float(c["t"]) * _state_freq(state), 1.0)
		if phase < 0.0:
			phase += 1.0
		c["phase"] = phase

		# 姿态：当前状态 + 上一状态按 blend 混合
		var pose := _pose(state, phase, c, ctx, n)
		var prev := str(c["prev"])
		if float(c["blend"]) < 1.0 and prev != state:
			var prev_pose := _pose(prev, phase, c, ctx, n)
			pose = _lerp_pose(prev_pose, pose, float(c["blend"]))
		_apply_pose(n, c, pose, delta)

		# 部件驱动
		_drive_parts(c, phase, delta, ctx)


## 状态对应的循环频率（Hz）。
func _state_freq(state: String) -> float:
	match state:
		"walk": return 2.2
		"fly": return 1.6
		"run": return 3.0
		"attack", "throw", "windup": return 3.0
		# IA-05~08：采集动作频率与挥砍/下砸/弯腰/翻找的节奏区分。
		"chop", "mine": return 3.2
		"gather", "search": return 1.6
		"idle": return 0.8
		_: return 1.0


## 计算某状态的姿态。返回 { pos_off: Vector3, rot: Vector3, scale: Vector3 }。
## rot 用欧拉角（弧度），叠加在节点基础 rotation 上。
func _pose(state: String, phase: float, c: Dictionary, ctx: Dictionary, n: Node3D) -> Dictionary:
	var wave := sin(phase * TAU)
	var wave2 := cos(phase * TAU)
	var p := Vector3.ZERO
	var r := Vector3.ZERO
	var s := Vector3.ONE
	match state:
		"idle":
			# 呼吸：轻微上下 + 纵向缩放
			p.y = wave * 0.02
			s = Vector3(1.0 - wave * 0.012, 1.0 + wave * 0.02, 1.0 - wave * 0.012)
		"walk":
			# 起伏 + 左右摇摆 + 前后倾
			p.y = absf(wave) * 0.06
			r.z = wave * 0.10
			r.x = wave2 * 0.04
		"fly":
			p.y = 0.10 + wave * 0.08
			r.z = wave * 0.06
			s = Vector3(1.0, 1.0 + wave * 0.03, 1.0)
		"attack":
			# 前冲 + 压制（沿 +X，骨架朝向）
			p.x = maxf(0.0, wave) * 0.18
			r.y = -wave * 0.12
			s = Vector3(1.0 + maxf(0.0, wave) * 0.06, 1.0, 1.0)
		"windup":
			# 蓄力：后坐压低重心
			p.x = -0.12 * (1.0 - phase)
			p.y = -0.06 * (1.0 - phase)
			s = Vector3(1.0 + (1.0 - phase) * 0.08, 1.0 - (1.0 - phase) * 0.10, 1.0 + (1.0 - phase) * 0.08)
		"throw":
			# 挥臂：上身扭转 + 前倾
			r.y = -wave * 0.35
			r.z = wave * 0.12
		"pickup", "build":
			# 弯腰
			r.x = 0.35 * (1.0 - absf(wave))
			p.y = -0.05 * (1.0 - absf(wave))
		"chop":
			# IA-05 伐木挥砍：绕 Z 的大幅横挥 + 前踏 + 轻微下压，区别于拾取弯腰。
			# 复用程序化姿态通道，不引入骨骼/新资产。
			var swing := sin(phase * TAU)
			r.z = -0.55 * swing
			r.y = -0.16 * cos(phase * TAU)
			p.x = maxf(0.0, swing) * 0.16
			s = Vector3(1.0 + maxf(0.0, swing) * 0.05, 1.0, 1.0)
		"mine":
			# IA-06 挖矿下砸：绕 X 的举高—下砸 + 明显下沉，节奏比 chop 更重。
			var strike := maxf(0.0, sin(phase * TAU))
			r.x = -0.62 * strike
			r.z = 0.10 * cos(phase * TAU)
			p.y = -0.13 * strike
			s = Vector3(1.0, 1.0 - strike * 0.06, 1.0)
		"gather":
			# IA-07 采集弯腰：比 pickup 更深的前俯 + 手臂前探微扭，动作更慢。
			var bend := 1.0 - absf(sin(phase * TAU))
			r.x = 0.55 * bend
			r.y = 0.12 * cos(phase * TAU)
			p.x = 0.06 * bend
			p.y = -0.09 * bend
		"search":
			# IA-08 搜废墟翻找：半蹲 + 左右翻拨，横向位移与 yaw 摆动区分于 gather。
			var dig := 1.0 - absf(sin(phase * TAU))
			var sweep := cos(phase * TAU)
			r.x = 0.30 * dig
			r.y = sweep * 0.28
			p.y = -0.06 * dig
			p.z = sweep * 0.08
		"drag":
			# 被拖拽挣扎：横向抖动
			p.z = wave * 0.05
			r.z = wave * 0.22
		"die":
			# 倒下：绕 X 轴转 90 度 + 下沉
			var die_t: float = minf(1.0, float(c["die_t"]))
			r.x = die_t * 1.5
			p.y = -die_t * 0.25
			s = Vector3.ONE * (1.0 - die_t * 0.15)
		"reveal":
			# 现形：缩放脉冲 + 抖动
			s = Vector3.ONE * (0.9 + 0.1 * absf(wave))
			p.z = wave * 0.03
		"open":
			# 城门开合由部件驱动，本体不动
			pass
		_:
			pass
	return {"pos_off": p, "rot": r, "scale": s}


func _lerp_pose(a: Dictionary, b: Dictionary, t: float) -> Dictionary:
	return {
		"pos_off": (a["pos_off"] as Vector3).lerp(b["pos_off"], t),
		"rot": (a["rot"] as Vector3).lerp(b["rot"], t),
		"scale": (a["scale"] as Vector3).lerp(b["scale"], t),
	}


## 把姿态应用到节点。保留节点基础缩放/位置，只叠加动画偏移。
func _apply_pose(n: Node3D, c: Dictionary, pose: Dictionary, delta: float) -> void:
	var base_scale: Vector3 = c["scale"]
	var base_y: float = float(c["base_y"])
	var pos_off: Vector3 = pose["pos_off"]
	var rot: Vector3 = pose["rot"]
	var scl: Vector3 = pose["scale"]

	# 位置：保留逻辑层写入的 x/z，只动 y（动画起伏）
	var p := n.position
	p.y = base_y + pos_off.y
	# attack/throw 的 x/z 偏移作为表现层微位移（不改变逻辑位置）
	if absf(pos_off.x) > 0.0001 or absf(pos_off.z) > 0.0001:
		p.x += pos_off.x * delta * 8.0
		p.z += pos_off.z * delta * 8.0
	n.position = p

	n.scale = Vector3(base_scale.x * scl.x, base_scale.y * scl.y, base_scale.z * scl.z)

	# 朝向插值（+X 基准）
	var target := float(c["target_facing"])
	var facing := lerp_angle(float(c["facing"]), target, clampf(TURN_RATE * delta, 0.0, 1.0))
	c["facing"] = facing
	n.rotation = Vector3(rot.x, -facing + rot.y, rot.z)


## 驱动运动部件。
func _drive_parts(c: Dictionary, phase: float, delta: float, ctx: Dictionary) -> void:
	var part_nodes: Dictionary = c["part_nodes"]
	var part_base: Dictionary = c.get("part_base", {})
	var parts: Array = c["parts"]
	var state := str(c["state"])
	for p: Variant in parts:
		var part: Dictionary = p if p is Dictionary else {}
		var node_name := str(part.get("node", ""))
		if not part_nodes.has(node_name):
			continue
		var pn := part_nodes[node_name] as Node3D
		if pn == null or not is_instance_valid(pn):
			continue
		# 绑定真实 GLB 节点时保留其原始变换：动画只叠加相对量。
		var base: Dictionary = part_base.get(node_name, {
			"position": Vector3.ZERO, "rotation": Vector3.ZERO, "scale": Vector3.ONE,
		})
		var base_pos: Vector3 = base.get("position", Vector3.ZERO)
		var base_rot: Vector3 = base.get("rotation", Vector3.ZERO)
		var base_scale: Vector3 = base.get("scale", Vector3.ONE)
		var kind := str(part.get("kind", ""))
		match kind:
			"turret":
				# 平滑转向：目标来自 face，绕原始朝向叠加
				var target := float(c["target_facing"])
				var current := pn.rotation.y - base_rot.y
				var next := lerp_angle(current, -target, clampf(6.0 * delta, 0.0, 1.0))
				pn.rotation.y = base_rot.y + next
			"barrel":
				# 后坐：attack 时沿 -X 回弹
				var recoil := 0.0
				if state == "attack":
					recoil = maxf(0.0, sin(phase * TAU)) * 0.25
				pn.position.x = base_pos.x - recoil
			"gate":
				# 开合：open 状态在原始高度上抬起
				var lift := 0.0
				if state == "open":
					lift = 1.2
				pn.position.y = lerpf(pn.position.y, base_pos.y + lift, clampf(4.0 * delta, 0.0, 1.0))
			"blade":
				var speed := float(part.get("speed", 1.0))
				pn.rotation.z += speed * delta
			"flame":
				var fuel := float(ctx.get("fire_fuel_ratio", 1.0))
				var alarm := bool(ctx.get("fire_alarm", false))
				# 燃料越少抖动越大
				var jitter := (1.0 - clampf(fuel, 0.0, 1.0)) * 0.25
				if alarm:
					jitter += 0.08
				pn.position.y = base_pos.y + sin(_time * 9.0) * (0.05 + jitter)
				pn.scale = base_scale * Vector3(
					1.0 + sin(_time * 13.0) * jitter,
					1.0 + sin(_time * 11.0) * (0.12 + jitter),
					1.0 + cos(_time * 7.0) * jitter
				)
			"pulse":
				var pulse := 1.0 + sin(_time * 2.0) * 0.08
				pn.scale = base_scale * pulse
			_:
				pass


## 某节点当前状态（自检用）。
func state_of(node: Node3D) -> String:
	if _actors.has(node):
		return str(_actors[node]["state"])
	return ""


## 缺动作被跳过的次数（自检用）。
func skipped_count() -> int:
	return _skipped


## 某状态在指定相位的程序化姿态（自检用，不改任何节点）。
## QA 用它证明 4 类采集动作不是同一套 pickup 换皮。
func pose_sample(state: String, phase: float = 0.25) -> Dictionary:
	return _pose(state, phase, {"die_t": 1.0}, {}, null)


## 当前挂载的控制器数（自检用）。
func actor_count() -> int:
	return _actors.size()


## 当前正在闪白的节点数（自检用）。
func flashing_count() -> int:
	var count := 0
	for node: Variant in _actors.keys():
		var c: Dictionary = _actors[node]
		if float(c.get("flash_left", 0.0)) > 0.0:
			count += 1
	return count
