class_name HarvestFxView
extends Node3D
## IA-05~08 互动采集粒子表现层。
##
## 只做表现：按资源 kind 生成极轻量碎屑/草屑/尘埃，TTL 到期回收，节点数硬上限。
## 不订阅事件、不读视口/相机、不写回游戏数据；由主场景在 perform 成功后调用。
## headless 下照样能生成 MeshInstance3D（ProxyFactory 都不需要），无 viewport 依赖。
##
## 语义红线（GAME_ART_DIRECTION D1）：采集属于正反馈，颜色只用暖金/木棕/草绿中性色，
## 禁敌对红与玩家蓝；资源飘字统一走 FeedbackView 的暖金池。

## 同时存在的粒子硬上限（low 档减到 LOW_MAX_PARTICLES）。
const MAX_PARTICLES := 12
const LOW_MAX_PARTICLES := 4
## 粒子默认存活时长（秒），各 kind 在 PARTICLES 里覆盖。
const DEFAULT_TTL := 0.35

## kind -> 一次性玩家动作。未知 kind 回落 pickup，保证旧行为不回归。
const KIND_ACTIONS := {
	"tree": "chop",
	"ore": "mine",
	"herb": "gather",
	"ruin": "search",
}
## 奖励键 -> 展示名。物品 id 走 ITEM_LABELS，避免把数量文案写死在调用处。
const RESOURCE_LABELS := {
	"wood": "木材",
	"guishi": "诡石",
	"crop": "作物",
}
const ITEM_LABELS := {
	"mushroom_seed": "猴头菇种子",
	"guishi_shard": "诡石碎屑",
}
const REWARD_KEY_ORDER: Array[String] = ["wood", "guishi", "item", "crop"]

## 色覆写（HARVEST-VISUAL-SPEC §3）：资源碎屑不用资产原色/原绿，
## 木暖褐 #a07c4a、石灰 #6b6355、枯褐 #7a6a4a、尘褐 #6b5a42；
## 暖金孢子点 #ffd9a0 只作高/中档副通道，low 档去掉。
const TINTS := {
	"wood": Color(0.627, 0.486, 0.290),
	"stone": Color(0.420, 0.388, 0.333),
	"straw": Color(0.478, 0.416, 0.290),
	"dust": Color(0.420, 0.353, 0.259),
}
## 粒子参数严格对齐 art/HARVEST-VISUAL-SPEC.md §2/§3/§7：
## counts 按 high/medium/low 排列；ttl 为 high 值（low ×0.8）；
## spread/rise/gravity 决定形状运动差异（迸射/上抛/轻扬/贴地）。
const PARTICLES := {
	"tree": {"tint": "wood", "size": 0.12, "counts": [8, 5, 3], "ttl": 0.5,
		"spread": 3.0, "rise": 0.8, "gravity": 6.0},
	"ore": {"tint": "stone", "size": 0.15, "counts": [10, 6, 3], "ttl": 0.55,
		"spread": 3.8, "rise": 1.6, "gravity": 9.0},
	"herb": {"tint": "straw", "size": 0.09, "counts": [6, 4, 3], "ttl": 0.6,
		"spread": 0.5, "rise": 1.0, "gravity": 1.5, "spores": 2},
	"ruin": {"tint": "dust", "size": 0.11, "counts": [4, 2, 0], "ttl": 0.7,
		"spread": 0.6, "rise": 0.0, "gravity": 0.0, "ring": true},
}

## 粒子节点 -> { left, life, vel, spin, base_size }
var _particles: Dictionary = {}
## 所有粒子共用一个 BoxMesh 和每种颜色一份材质，避免逐粒子分配资源。
var _mesh: BoxMesh = null
var _ring_mesh: TorusMesh = null
## Color 对象 -> StandardMaterial3D（共享，避免逐粒子分配）。
var _materials: Dictionary = {}
var _quality: String = "high"
var _quality_index: int = 0
var _max_particles: int = MAX_PARTICLES
var _spawn_count: int = 0
var _last_kind: String = ""
var _last_action: String = ""
var _last_spawned: int = 0


func _init() -> void:
	_mesh = BoxMesh.new()
	_mesh.size = Vector3.ONE
	_ring_mesh = TorusMesh.new()
	_ring_mesh.inner_radius = 0.5
	_ring_mesh.outer_radius = 0.6
	_ring_mesh.rings = 16
	_ring_mesh.ring_segments = 6


## 节点离场时清引用；Mesh/Material 是 RefCounted，交给引用计数回收，
## 不手动 free()（Godot 4 对 RefCounted 调 free() 会报 SCRIPT ERROR）。
func _exit_tree() -> void:
	clear()
	_materials.clear()
	_mesh = null
	_ring_mesh = null


## 主场景在 setup 与 QUALITY_CHANGED 回调中调用。low 档硬门：粒子上限与数量同时压低。
func set_quality(lv: String) -> void:
	_quality = lv
	match lv:
		"low":
			_max_particles = LOW_MAX_PARTICLES
			_quality_index = 2
		"medium":
			_max_particles = 8
			_quality_index = 1
		_:
			_max_particles = MAX_PARTICLES
			_quality_index = 0


## kind -> 差异化一次性动作（tree 挥砍 / ore 下砸 / herb 弯腰 / ruin 翻找）。
static func action_for(kind: String) -> String:
	return str(KIND_ACTIONS.get(kind, "pickup"))


## 资源飘字统一 highlight #ffd9a0（HARVEST-VISUAL-SPEC §4.1），
## 禁 danger 红 / rare 蓝；与伤害字的区分靠 "+" 号 + 资源名文字三通道。
static func text_color_key(_kind: String) -> String:
	return "highlight"


## 从 perform 回执的 reward（真实入账数值）+ 目标 meta 的 itemId 生成飘字文案。
## reward 为空 / 数值<=0 时返回空串，主场景据此静默跳过飘字。
static func reward_text(reward: Dictionary, item_id: String = "") -> String:
	var parts: Array[String] = []
	for key: String in REWARD_KEY_ORDER:
		if not reward.has(key):
			continue
		var amount := int(round(float(reward.get(key, 0.0))))
		if amount <= 0:
			continue
		if key == "item":
			# 物品按规格弱数字：+猴头菇种子 / +诡石碎屑，恒 1 件不显示 +1。
			var item_name := str(ITEM_LABELS.get(item_id, item_id))
			parts.append("+" + item_name)
		else:
			var label := str(RESOURCE_LABELS.get(key, key))
			parts.append("+%d %s" % [amount, label])
	if parts.is_empty():
		return ""
	var out := ""
	for i: int in parts.size():
		if i > 0:
			out += " · "
		out += parts[i]
	return out


## 生成一类采集粒子。返回本次实际生成数；未知 kind 静默返回 0。
## pos 用点击点（资源所在世界坐标）+ 抬高；dir 为玩家指向资源的方向。
func spawn_for(kind: String, pos: Vector3, dir: Vector3 = Vector3.RIGHT) -> int:
	var cfg: Dictionary = PARTICLES.get(kind, {})
	if cfg.is_empty():
		return 0
	_last_kind = kind
	_last_action = action_for(kind)
	var counts: Array = cfg.get("counts", [3, 2, 1])
	var count := int(counts[clampi(_quality_index, 0, counts.size() - 1)])
	var ttl := maxf(float(cfg.get("ttl", DEFAULT_TTL)), 0.05)
	if _quality == "low":
		ttl *= 0.8 # §7：low 档 TTL ×0.8
	var size := maxf(float(cfg.get("size", 0.06)), 0.01)
	var forward := dir.normalized() if dir.length_squared() > 0.0001 else Vector3.RIGHT
	var side := Vector3(-forward.z, 0.0, forward.x)
	var spread := float(cfg.get("spread", 0.5))
	var rise := float(cfg.get("rise", 0.4))
	var gravity := float(cfg.get("gravity", 1.5))
	var ground_dust := bool(cfg.get("ring", false))
	var tint: Color = TINTS.get(str(cfg.get("tint", "wood")), TINTS["wood"])
	var mat := _material(tint)
	var spore_mat := _material(UITheme.color("highlight"))
	# §7：low 档去孢子金点， herb 保留枯褐屑的上扬轨迹。
	var spores := int(cfg.get("spores", 0)) if _quality != "low" else 0
	var spawned := 0
	# §3.4：搜废墟 low 档只保留贴地尘环——"贴地扩散"这一核心特征不能丢。
	if ground_dust:
		if _particles.size() >= _max_particles:
			_recycle_oldest()
		var ring := MeshInstance3D.new()
		ring.name = "HarvestRing_%s_%d" % [kind, _spawn_count]
		ring.mesh = _ring_mesh
		ring.material_override = _material(tint, 0.55)
		ring.position = pos + Vector3(0, 0.03, 0)
		ring.scale = Vector3.ONE
		add_child(ring)
		_particles[ring] = {"left": ttl, "life": ttl, "vel": Vector3.ZERO,
			"spin": Vector3.ZERO, "base_size": 1.0, "gravity": 0.0,
			"ring": true, "grow": 1.6}
		spawned += 1
	for i: int in count:
		if _particles.size() >= _max_particles:
			_recycle_oldest()
		var step := float(i) / maxf(float(count - 1), 1.0)
		var lateral := step * 2.0 - 1.0
		var is_spore := i < spores
		var node := MeshInstance3D.new()
		node.name = "Harvest_%s_%d" % [kind, _spawn_count + i]
		node.mesh = _mesh
		node.material_override = spore_mat if is_spore else mat
		var y_base := 0.03 if ground_dust else 0.12 + step * 0.10
		node.position = pos + Vector3(0.0, y_base, 0.0) \
			+ forward * (0.08 + step * 0.12) + side * lateral * 0.12
		var base_size := size * (0.8 + (1.0 - step) * 0.4)
		if is_spore:
			base_size *= 0.6
		node.scale = Vector3.ONE * base_size
		node.rotation = Vector3(lateral * 0.4, step * 1.2, lateral * 0.3)
		add_child(node)
		var vel := forward * (spread * (0.55 + step * 0.45)) \
			+ side * (lateral * spread * 0.55) + Vector3.UP * (rise * (0.7 + step * 0.3))
		if ground_dust:
			vel.y = 0.0 # 贴地扩散，不上扬（RC-4 形状/运动通道）
		_particles[node] = {
			"left": ttl, "life": ttl, "vel": vel,
			"spin": Vector3(lateral * 4.0, 2.0 + step * 3.0, -lateral * 3.0),
			"base_size": base_size, "gravity": gravity, "ring": false, "grow": 0.0,
		}
		spawned += 1
	_last_spawned = spawned
	_spawn_count += spawned
	return spawned


func _material(c: Color, alpha: float = 1.0) -> StandardMaterial3D:
	var key := "%s_%.2f" % [c.to_html(false), alpha]
	if _materials.has(key):
		return _materials[key] as StandardMaterial3D
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(c.r, c.g, c.b, alpha)
	mat.emission_enabled = true
	mat.emission = c
	mat.emission_energy_multiplier = 0.4
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if alpha < 1.0:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_materials[key] = mat
	return mat


## TTL 推进：碎屑抛物线下落 + 翻滚 + 缩小淡出；到期 queue_free，绝不泄漏。
func tick(delta: float) -> void:
	if delta <= 0.0:
		return
	for key: Variant in _particles.keys().duplicate():
		var e: Variant = _particles.get(key, null)
		if e == null:
			continue
		if not is_instance_valid(key):
			_particles.erase(key)
			continue
		var left := float(e["left"]) - delta
		if left <= 0.0:
			_drop(key as Node3D)
			continue
		e["left"] = left
		var node := key as Node3D
		if bool(e.get("ring", false)):
			# 尘环贴地膨胀 1.0 -> 1.6×（alpha 由共享材质固定 0.55）。
			var rt := 1.0 - left / maxf(float(e["life"]), 0.001)
			node.scale = Vector3.ONE * (1.0 + rt * (float(e.get("grow", 1.6)) - 1.0))
			continue
		var vel: Vector3 = e["vel"]
		vel.y -= float(e.get("gravity", 1.5)) * delta
		e["vel"] = vel
		node.position += vel * delta
		node.rotation += (e["spin"] as Vector3) * delta
		var k := clampf(left / maxf(float(e["life"]), 0.001), 0.0, 1.0)
		node.scale = Vector3.ONE * (float(e["base_size"]) * (0.25 + 0.75 * k))


## 重开/清场时回收全部粒子；累计生成计数保留，便于 QA 观测。
func clear() -> void:
	for key: Variant in _particles.keys().duplicate():
		_drop(key as Node3D)
	_particles.clear()
	_last_kind = ""
	_last_action = ""
	_last_spawned = 0


func _drop(node: Node3D) -> void:
	if node == null:
		return
	_particles.erase(node)
	if is_instance_valid(node):
		(node as Node).queue_free()


func _recycle_oldest() -> void:
	for key: Variant in _particles.keys():
		_drop(key as Node3D)
		return


# ---------- 自检 API ----------

func particle_count() -> int:
	return _particles.size()


func spawn_count() -> int:
	return _spawn_count


func max_particles() -> int:
	return _max_particles


func quality_level() -> String:
	return _quality


func last_kind() -> String:
	return _last_kind


func last_action() -> String:
	return _last_action


func last_spawned() -> int:
	return _last_spawned
