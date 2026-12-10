class_name FxView
extends Node3D
## 战斗特效表现层（FX-ENG）。
##
## 只订阅事件、只生成短生命周期节点，绝不写回游戏数据。
## 设计沿用 anim_view.gd 的"缺动作静默跳过"哲学：资产缺登记时不 push_error，
## 静默计数跳过；headless 下 ProxyFactory 会退回 mesh 占位体，照样能测。
##
## 生命周期由 tick(delta) 推进，到期 queue_free；节点数有硬上限，
## 再密集的战斗也不会无限堆节点。

## 同时存在的特效节点硬上限；超了就回收最早生成的一个。
const MAX_EFFECTS := 24
## 默认存活时长（秒）。
const DEFAULT_TTL := 0.4

## 事件总线（由主场景注入）。
var _bus: Node = null
## 活着的特效：node -> { life, left, base_scale }
var _effects: Dictionary = {}
## 玩家表现节点，用于没有 pos 字段的事件（player.hurt / player.died）。
var _anchor: Node3D = null
## 自检计数器。
var _spawn_count: int = 0
var _skipped_count: int = 0


## 注入总线并订阅事件。Bus.reset() 后重开由主场景再调一次即可。
func setup(bus: Node) -> void:
	if bus == null:
		return
	_bus = bus
	_bus.call("on", Events.MONSTER_KILLED, _on_monster_killed)
	_bus.call("on", Events.PLAYER_HURT, _on_player_hurt)
	_bus.call("on", Events.TOWER_FIRED, _on_tower_fired)
	_bus.call("on", Events.BOSS_BOLT, _on_boss_bolt)
	_bus.call("on", Events.BOSS_SPLIT, _on_boss_split)
	_bus.call("on", Events.TRAP_THROWN, _on_trap_thrown)


## 注入玩家表现节点（可为 null）。只读取其位置，不修改它。
func set_anchor(node: Node3D) -> void:
	_anchor = node


func _anchor_pos() -> Vector3:
	if _anchor != null and is_instance_valid(_anchor):
		return (_anchor as Node3D).global_position
	return Vector3.ZERO


## 生成一个特效。asset_id 未登记时静默返回 null。
## dir 非零时按 +X 前向对齐（与 AnimView 的朝向约定一致）。
func spawn(asset_id: String, pos: Vector3, ttl: float = DEFAULT_TTL,
		scale: float = 1.0, dir: Vector3 = Vector3.ZERO) -> Node3D:
	if asset_id.is_empty() or not ProxyFactory.has_asset(asset_id):
		_skipped_count += 1
		return null
	if _effects.size() >= MAX_EFFECTS:
		_recycle_oldest()
	var node := ProxyFactory.create(asset_id)
	node.name = "Fx_" + asset_id
	node.position = pos
	var base_scale: Vector3 = node.scale * maxf(scale, 0.01)
	node.scale = base_scale
	if dir.length_squared() > 0.0001:
		node.rotation.y = -atan2(dir.z, dir.x)
	add_child(node)
	var life := maxf(ttl, 0.05)
	_effects[node] = {
		"life": life,
		"left": life,
		"base_scale": base_scale,
	}
	_spawn_count += 1
	return node


## 每帧推进生命周期。缩放轻微膨胀，替代粒子做"炸开"观感。
func tick(delta: float) -> void:
	if delta <= 0.0:
		return
	for key: Variant in _effects.keys().duplicate():
		var e: Variant = _effects.get(key, null)
		if e == null:
			continue
		if not is_instance_valid(key):
			_effects.erase(key)
			continue
		var left := float(e["left"]) - delta
		if left <= 0.0:
			_drop(key as Node3D)
			continue
		e["left"] = left
		var t := 1.0 - left / maxf(float(e["life"]), 0.001)
		var s: Vector3 = e["base_scale"] * (1.0 + t * 0.35)
		(key as Node3D).scale = s


## 清空全部特效（重开时用），订阅保留。
func clear() -> void:
	for key: Variant in _effects.keys().duplicate():
		_drop(key as Node3D)


func _drop(node: Node3D) -> void:
	if node == null:
		return
	_effects.erase(node)
	if is_instance_valid(node):
		(node as Node).queue_free()


func _recycle_oldest() -> void:
	for key: Variant in _effects.keys():
		_drop(key as Node3D)
		return


# ---------- 事件 -> 特效 ----------

func _on_monster_killed(p: Dictionary) -> void:
	# 位置严格用 payload.pos（QA AC-5），不加偏移；Boss 更大更久。
	var pos: Vector3 = p.get("pos", Vector3.ZERO)
	var kind := str(p.get("kind", ""))
	var boss := kind.contains("king")
	spawn("fx_death_burst", pos, 0.5 if boss else 0.35, 1.6 if boss else 1.0)


func _on_player_hurt(p: Dictionary) -> void:
	# 玩家受伤不用血雾（血雾混同敌对击杀语义）：短促冷色火花，位置从表现层锚点反查。
	var amount := float(p.get("amount", 0.0))
	if amount <= 0.0:
		return
	spawn("fx_hit_spark", _anchor_pos() + Vector3(0, 0.9, 0), 0.18,
		clampf(amount / 5.0, 0.6, 1.2))


func _on_tower_fired(p: Dictionary) -> void:
	var def_id := str(p.get("defId", ""))
	var asset := "fx_arrow"
	match def_id:
		"cannon_tower":
			asset = "fx_cannon_shell"
		"tower_crossbow", "crossbow_tower":
			asset = "fx_arrow_heavy"
		"arrow_fort", "star_tower":
			asset = "fx_arrow_volley"
		"eye_tower":
			asset = "fx_eye_bolt"
		"spike":
			asset = "fx_spike_shard"
	var pos: Vector3 = p.get("pos", Vector3.ZERO)
	spawn(asset, pos + Vector3(0, 1.0, 0), 0.3)


func _on_boss_bolt(p: Dictionary) -> void:
	var pos: Vector3 = p.get("pos", Vector3.ZERO)
	spawn("fx_boss_orb", pos + Vector3(0, 0.8, 0), 0.5, 1.2)


func _on_boss_split(p: Dictionary) -> void:
	var pos: Vector3 = p.get("pos", Vector3.ZERO)
	spawn("fx_explosion", pos, 0.5, 1.2)


func _on_trap_thrown(p: Dictionary) -> void:
	var to: Vector3 = p.get("to", Vector3.ZERO)
	spawn("fx_trap_thrown", to + Vector3(0, 0.2, 0), 0.4)


# ---------- 自检 API ----------

## 当前还活着的特效节点数。
func effect_count() -> int:
	return _effects.size()


## QA 约定的同名别名（AC-4/AC-5 用 node_count 观测节点泄漏）。
func node_count() -> int:
	return _effects.size()


## 累计生成次数（含已回收的）。
func spawn_count() -> int:
	return _spawn_count


## 因资产缺登记而静默跳过的次数。
func skipped_count() -> int:
	return _skipped_count
