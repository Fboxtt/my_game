class_name LootView
extends Node3D
## 掉落物可视化表现层（LOOT-VIZ）。
##
## 只做表现：光环 / 光柱 / 浮动旋转 / 掉落爆开 / 拾取闪光。
## 不订阅事件、不写回游戏数据；由主场景在掉落/拾取时调用，节点自驱 _process。
## WP-15 拾取机制与 _loot_markers 清理逻辑保持不变：本层只在标记旁挂视觉件，
## 标记被 queue_free 时下一帧自动清扫对应光环，不会泄漏。
##
## 语义红线（GAME_ART_DIRECTION D1）：光环/光柱/爆开一律暖金·宝物正向色，
## 禁用危险红（敌对）与蓝色（玩家）；品级只用强度分档（S>A>B>C）表达。

## 同时存在的爆开/拾取闪光硬上限，超了回收最早的一个。
const MAX_BURSTS := 8
## 掉落爆开存活时长（秒）。
const BURST_TTL := 0.4
## 拾取闪光存活时长（秒）。
const PICKUP_TTL := 0.3
## 浮动幅度（世界单位）与自转速度（rad/s）。
const BOB_AMP := 0.06
const SPIN_RATE := 0.7

## 七品级 → 四强度档：rainbow/red→S(3)，purple/yellow→A(2)，blue/green→B(1)，white→C(0)。
const TIER_OF := {
	"rainbow": 3, "red": 3, "purple": 2, "yellow": 2,
	"blue": 1, "green": 1, "white": 0,
}
## 各档参数：暖金/宝物色（#ffd9a0 / #ffb347 / #c8793c），强度递减。
const TIERS := {
	3: {"color": Color(1.0, 0.851, 0.627), "radius": 1.05, "energy": 2.2, "pillar": 2.0},
	2: {"color": Color(1.0, 0.702, 0.278), "radius": 0.9, "energy": 1.6, "pillar": 1.5},
	1: {"color": Color(1.0, 0.702, 0.278), "radius": 0.75, "energy": 1.1, "pillar": 1.0},
	0: {"color": Color(0.784, 0.475, 0.235), "radius": 0.6, "energy": 0.7, "pillar": 0.0},
}

## drop_id -> { marker, ring, pillar, base_y, phase, tier }
var _entries: Dictionary = {}
## 爆开/闪光节点 -> { left, life, base_scale, grow }
var _bursts: Dictionary = {}
var _time: float = 0.0
var _spawn_count: int = 0


## 挂载一个掉落标记的光环/光柱。marker 已失效时静默跳过。
func attach(drop_id: String, marker: Node3D, grade: String) -> void:
	if drop_id.is_empty() or marker == null or not is_instance_valid(marker):
		return
	detach(drop_id)
	var tier := tier_of(grade)
	var cfg: Dictionary = TIERS.get(tier, TIERS[0])
	var col: Color = cfg["color"]
	var base: Vector3 = marker.position

	var ring := MeshInstance3D.new()
	ring.name = "LootRing_" + drop_id
	var torus := TorusMesh.new()
	var r := float(cfg["radius"])
	torus.inner_radius = r * 0.82
	torus.outer_radius = r
	torus.rings = 24
	torus.ring_segments = 8
	ring.mesh = torus
	ring.material_override = _emissive(col, float(cfg["energy"]))
	ring.position = base + Vector3(0, 0.05, 0)
	add_child(ring)

	var pillar: MeshInstance3D = null
	var ph := float(cfg["pillar"])
	if ph > 0.0:
		pillar = MeshInstance3D.new()
		pillar.name = "LootPillar_" + drop_id
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.06
		cyl.bottom_radius = 0.14
		cyl.height = ph
		cyl.radial_segments = 8
		pillar.mesh = cyl
		pillar.material_override = _emissive(col, float(cfg["energy"]) * 0.8, 0.3)
		pillar.position = base + Vector3(0, ph * 0.5, 0)
		add_child(pillar)

	_entries[drop_id] = {
		"marker": marker,
		"ring": ring,
		"pillar": pillar,
		"base_y": base.y,
		"phase": float(_entries.size()) * 1.7,
		"tier": tier,
	}


## 移除一个掉落标记的光环/光柱（拾取/清理时调用）。
func detach(drop_id: String) -> void:
	if not _entries.has(drop_id):
		return
	var e: Dictionary = _entries[drop_id]
	_entries.erase(drop_id)
	for obj: Variant in [e.get("ring"), e.get("pillar")]:
		if obj != null and is_instance_valid(obj):
			(obj as Node).queue_free()


## 掉落瞬间爆开：暖金光环膨胀 + 淡出。
func spawn_burst(pos: Vector3, grade: String = "white") -> void:
	if _bursts.size() >= MAX_BURSTS:
		_recycle_oldest_burst()
	var cfg: Dictionary = TIERS.get(tier_of(grade), TIERS[0])
	var node := _make_wave(pos, cfg["color"], float(cfg["radius"]) * 1.4)
	_bursts[node] = {"left": BURST_TTL, "life": BURST_TTL, "grow": 1.8}
	_spawn_count += 1


## 拾取闪光：小一圈的暖金波纹。
func spawn_pickup_flash(pos: Vector3) -> void:
	if _bursts.size() >= MAX_BURSTS:
		_recycle_oldest_burst()
	var node := _make_wave(pos, Color(1.0, 0.851, 0.627), 0.8)
	_bursts[node] = {"left": PICKUP_TTL, "life": PICKUP_TTL, "grow": 1.4}
	_spawn_count += 1


func _make_wave(pos: Vector3, col: Color, radius: float) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = "LootWave"
	var torus := TorusMesh.new()
	torus.inner_radius = maxf(radius, 0.05) * 0.85
	torus.outer_radius = maxf(radius, 0.05)
	torus.rings = 16
	torus.ring_segments = 6
	node.mesh = torus
	node.material_override = _emissive(col, 1.6, 0.55)
	node.position = pos + Vector3(0, 0.12, 0)
	add_child(node)
	return node


func _emissive(col: Color, energy: float, alpha: float = 1.0) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	var c := col
	c.a = alpha
	mat.albedo_color = c
	mat.emission_enabled = true
	mat.emission = col
	mat.emission_energy_multiplier = maxf(energy, 0.0)
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if alpha < 1.0:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return mat


## 每帧推进：浮动 / 自转 / 光环脉动 / 爆开膨胀淡出 / 失效清扫。
func _process(delta: float) -> void:
	tick(delta)


func tick(delta: float) -> void:
	if delta <= 0.0:
		return
	_time += delta
	for id: String in _entries.keys().duplicate():
		var e: Dictionary = _entries[id]
		# 先取 Variant 再判空：直接赋给 Node3D 会在已释放实例上抛错（headless 安全）。
		var marker: Variant = e.get("marker")
		if marker == null or not is_instance_valid(marker):
			detach(id)
			continue
		var m := marker as Node3D
		# 轻微浮动 + 自转：只动表现节点，逻辑坐标（interact 注册点）不变。
		m.position.y = float(e["base_y"]) + sin(_time * 2.2 + float(e["phase"])) * BOB_AMP
		m.rotation.y += SPIN_RATE * delta
		var ring: Variant = e.get("ring")
		if ring != null and is_instance_valid(ring):
			var rg := ring as MeshInstance3D
			rg.rotation.y -= 0.6 * delta
			var mat := rg.material_override as StandardMaterial3D
			if mat != null:
				var base_energy: float = float(TIERS.get(int(e["tier"]), TIERS[0])["energy"])
				mat.emission_energy_multiplier = base_energy * (1.0 + 0.18 * sin(_time * 3.1 + float(e["phase"])))
	for node: Variant in _bursts.keys().duplicate():
		var b: Variant = _bursts.get(node, null)
		if b == null:
			continue
		if not is_instance_valid(node):
			_bursts.erase(node)
			continue
		var left := float(b["left"]) - delta
		if left <= 0.0:
			_drop_burst(node as MeshInstance3D)
			continue
		b["left"] = left
		var t := 1.0 - left / maxf(float(b["life"]), 0.001)
		var wave := node as MeshInstance3D
		wave.scale = Vector3.ONE * (1.0 + t * float(b["grow"]))
		var mat2 := wave.material_override as StandardMaterial3D
		if mat2 != null:
			var c := mat2.albedo_color
			c.a = maxf(0.0, 0.55 * (1.0 - t))
			mat2.albedo_color = c


func _drop_burst(node: MeshInstance3D) -> void:
	if node == null:
		return
	_bursts.erase(node)
	if is_instance_valid(node):
		(node as Node).queue_free()


func _recycle_oldest_burst() -> void:
	for key: Variant in _bursts.keys():
		_drop_burst(key as MeshInstance3D)
		return


## 清空全部掉落可视化（重开时用）。
func clear() -> void:
	for id: String in _entries.keys().duplicate():
		detach(id)
	_entries.clear()
	for node: Variant in _bursts.keys().duplicate():
		_drop_burst(node as MeshInstance3D)
	_bursts.clear()


# ---------- 自检 API ----------

## 当前挂着光环的掉落标记数。
func ring_count() -> int:
	return _entries.size()


## marker_count 的别名（QA 口径）。
func marker_count() -> int:
	return _entries.size()


## 当前活着的爆开/闪光节点数。
func burst_count() -> int:
	return _bursts.size()


## 累计生成爆开/闪光次数。
func spawn_count() -> int:
	return _spawn_count


## 品级 → 强度档（S=3 … C=0；未知品级按 C 档）。
static func tier_of(grade: String) -> int:
	return int(TIER_OF.get(grade, 0))


## 某掉落标记的光环颜色（暖金族；无标记返回透明黑）。
func ring_color_of(drop_id: String) -> Color:
	if not _entries.has(drop_id):
		return Color(0, 0, 0, 0)
	var e: Dictionary = _entries[drop_id]
	var ring: Variant = e.get("ring")
	if ring == null or not is_instance_valid(ring):
		return Color(0, 0, 0, 0)
	var mat := (ring as MeshInstance3D).material_override as StandardMaterial3D
	return mat.emission if mat != null else Color(0, 0, 0, 0)


## 某强度档的光环发光强度（高档 > 低档）。
static func tier_energy(grade: String) -> float:
	var cfg: Dictionary = TIERS.get(tier_of(grade), TIERS[0])
	return float(cfg["energy"])
