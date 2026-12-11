class_name ActorView
extends Node3D
## 角色与诡物的表现层。
##
## 只读逻辑层状态：订阅 monster.* 事件增删节点，每帧把节点位置平滑靠向逻辑位置。
## 不写回任何游戏数据——所以换渲染实现不影响玩法。
##
## 逻辑按 10 Hz 推进，画面按帧率刷新。直接照抄逻辑位置会有台阶感，
## 所以这里用指数插值追位置（纯表现，不影响逻辑）。

## 诡物节点：id -> Node3D
var _monsters: Dictionary = {}
## 正在播死亡动画的节点：id -> 已播秒数（AN-15）
var _dying: Dictionary = {}
## 诡物 id -> kind（AN-13 冲墙诡 windup 用）
var _kinds: Dictionary = {}
## 诡物 id -> 上一帧逻辑状态（检测 attack 边沿）
var _prev_states: Dictionary = {}
## 死亡动画时长（秒）
const DIE_TIME := 0.6
## 临时玩家动作的缺省一次性时长（秒）。QA 会只传 action 名调用，不能再走 set_state。
const ACTION_TIME: Dictionary = {
	"attack": 0.35, "throw": 0.5, "pickup": 0.4, "build": 0.5, "die": DIE_TIME,
	# IA-05~08：四类资源点各用一次性动作，时长与姿态在 anim_view.gd 中定义。
	"chop": 0.45, "mine": 0.5, "gather": 0.4, "search": 0.5,
}
## 玩家节点
var _player: Node3D = null
## 玩家死亡表现（FX-ENG）：倒地后保留节点，不再被 sync 的 idle/walk 覆盖。
var _player_dead: bool = false
var _player_die_t: float = 0.0
## 数据加载器（查诡物的 assetId 用）
var _data: Node = null
## 程序化动画表现层（WP-13）。逻辑状态 -> 姿态，本层不写回数据。
var anim: AnimView = AnimView.new()
## 动画上下文（诡火燃料比等，影响火苗抖动）。
var _fire_ctx: Dictionary = {}
## BUG-1 夜战可视性：诡物脚下的微弱自发光轮廓环（低侵入，不提亮全局环境光）。
var _threat_cfg: Dictionary = {}
var _threat_rims: Dictionary = {} ## id -> MeshInstance3D
var _is_night: bool = false


## 注入数据加载器。
func setup(data_node: Node) -> void:
	_data = data_node


## BUG-1：注入夜战可视性配置（来自 assets/style.json 的 nightVisibility）。
func set_threat_visibility(cfg: Dictionary) -> void:
	_threat_cfg = cfg
	if not bool(cfg.get("enabled", true)):
		return
	# 配置可能在诡物生成后才注入，给已存在的节点补挂轮廓环。
	for id: String in _monsters.keys():
		if not _threat_rims.has(id):
			_attach_threat_rim(id, _monsters[id])


## 夜晚开关：只切换轮廓环可见性，不改环境光，保留生存恐怖的黑暗压迫感。
func set_night(is_night: bool) -> void:
	if is_night == _is_night:
		return
	_is_night = is_night
	for id: String in _threat_rims.keys():
		var rim: Node3D = _threat_rims[id]
		if is_instance_valid(rim):
			rim.visible = is_night and bool(_threat_cfg.get("nightOnly", true))


## 给单个诡物挂一个微弱自发光轮廓环，标出其在黑暗中的方位。
func _attach_threat_rim(id: String, node: Node3D) -> void:
	if not bool(_threat_cfg.get("enabled", true)) or node == null or not is_instance_valid(node):
		return
	var torus := TorusMesh.new()
	var r := maxf(float(_threat_cfg.get("threatRimRadius", 0.55)), 0.05)
	torus.inner_radius = r * 0.85
	torus.outer_radius = r
	torus.rings = 24
	torus.ring_segments = 6
	var rim := MeshInstance3D.new()
	rim.name = "ThreatRim"
	rim.mesh = torus
	var mat := StandardMaterial3D.new()
	var col := Color.from_string(
		str(_threat_cfg.get("threatRimColor", "#c0392b")), Color(0.75, 0.22, 0.17))
	mat.albedo_color = col
	mat.emission_enabled = true
	mat.emission = col
	mat.emission_energy_multiplier = maxf(float(_threat_cfg.get("threatRimEnergy", 0.4)), 0.0)
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rim.material_override = mat
	rim.position = Vector3(0, 0.06, 0)
	rim.visible = _is_night and bool(_threat_cfg.get("nightOnly", true))
	node.add_child(rim)
	_threat_rims[id] = rim


## 回归自检用：轮廓环数量 / 可见性 / 节点。
func night_rim_count() -> int:
	return _threat_rims.size()


func night_rim_visible(id: String) -> bool:
	var rim: Variant = _threat_rims.get(id, null)
	return rim != null and is_instance_valid(rim) and (rim as Node3D).visible


func get_rim(id: String) -> Node3D:
	return _threat_rims.get(id, null) as Node3D


## 创建玩家节点。
func setup_player(asset_id: String, pos: Vector3) -> void:
	if _player != null:
		_player.queue_free()
	_player = ProxyFactory.create(asset_id)
	_player.name = "Player"
	_player.position = pos
	add_child(_player)
	anim.attach(_player, asset_id)


## 玩家节点当前位置（表现用）。
func player_node() -> Node3D:
	return _player


func on_monster_spawned(payload: Dictionary) -> void:
	var id := str(payload.get("id", ""))
	if id.is_empty() or _monsters.has(id):
		return
	var kind := str(payload.get("kind", ""))
	var asset_id := "monster_" + kind
	if _data != null:
		var def: Dictionary = _data.call("monster", kind)
		asset_id = str(def.get("assetId", asset_id))
	var node := ProxyFactory.create(asset_id)
	node.name = "Monster_" + id
	var pos: Vector3 = payload.get("pos", Vector3.ZERO)
	node.position = pos
	add_child(node)
	anim.attach(node, asset_id)
	# AN-14：伪人鬼/诡王现形动画（伪装外观 -> 诡物外观）
	if kind == "fake_person_ghost" or kind == "ghost_king":
		anim.trigger_once(node, "reveal", 1.0)
	_monsters[id] = node
	_attach_threat_rim(id, node)
	_kinds[id] = kind
	_prev_states[id] = ""


func on_monster_killed(payload: Dictionary) -> void:
	# AN-15：死亡动画播完再移除节点。die 姿态约 0.5 秒播完。
	var id := str(payload.get("id", ""))
	if not _monsters.has(id):
		return
	var node: Node3D = _monsters[id]
	anim.set_state(node, "die")
	_dying[id] = 0.0


func on_monster_removed(payload: Dictionary) -> void:
	_free_monster(str(payload.get("id", "")))


## 玩家死亡表现：只切动画，不碰逻辑层 gameover / 结算。
## 节点保留到 clear()（重开）才回收，保证倒地动作能播完并留下尸体。
func on_player_died(_payload: Dictionary = {}) -> void:
	if _player == null or not is_instance_valid(_player) or _player_dead:
		return
	_player_dead = true
	_player_die_t = 0.0
	# force：美术侧尚未给 player_survivor 声明 die 时也要能演出。
	anim.set_state(_player, "die", true)


## 清空表现层节点（重开时用）。事件订阅仍由主场景重新绑定。
func clear() -> void:
	for id: String in _monsters.keys():
		_free_monster(id)
	_dying.clear()
	_kinds.clear()
	_prev_states.clear()
	anim.clear()
	_threat_rims.clear()
	if _player != null and is_instance_valid(_player):
		(_player as Node).queue_free()
	_player = null
	_player_dead = false
	_player_die_t = 0.0


## 每帧同步位置。monsters_service / player_service 为空时跳过对应部分。
func sync(monsters_service: Object, player_service: Object, delta: float) -> void:
	# 指数插值系数：帧率无关
	var k := 1.0 - exp(-12.0 * delta)
	if player_service != null and _player != null:
		if _player_dead:
			# 死亡演出：冻结位置/常态状态，避免下一帧被 idle/walk 覆盖；尸体保留到 clear()。
			_player_die_t += delta
		else:
			var p: Vector3 = player_service.call("position")
			var delta_pos: Vector3 = p - _player.position
			_player.position = _player.position.lerp(p, k)
			# 玩家动作：移动中 walk，静止 idle（attack/throw/pickup/build 由事件一次性触发）
			var pstate := "walk" if bool(player_service.call("is_moving")) else "idle"
			anim.set_state(_player, pstate)
			if delta_pos.length_squared() > 0.0001:
				anim.face_vec(_player, delta_pos)
	if monsters_service == null:
		anim.tick(delta, _fire_ctx)
		return
	for id: String in _monsters.keys():
		var node: Node3D = _monsters[id]
		if not is_instance_valid(node):
			continue
		# AN-15：播死亡动画的节点不再跟随逻辑状态，等动画播完再移除
		if _dying.has(id):
			_dying[id] = float(_dying[id]) + delta
			if float(_dying[id]) >= DIE_TIME:
				_dying.erase(id)
				_free_monster(id)
			continue
		var target: Vector3 = monsters_service.call("pos_of", id)
		var delta_pos: Vector3 = target - node.position
		node.position = node.position.lerp(target, k)
		# 逻辑状态 -> 动画状态（AN-02/AN-13）
		# 逻辑层只有 walk/attack/chase/hit/repelled/lured，映射到表现层动作。
		var logic := str(monsters_service.call("state_of", id))
		var st := _map_state(logic)
		# AN-13：冲墙诡蓄力——attack 上升沿先播 0.3 秒 windup 给玩家预判
		if str(_kinds.get(id, "")) == "wall_charger" and logic == "attack" \
				and str(_prev_states.get(id, "")) != "attack":
			anim.trigger_once(node, "windup", 0.3)
		_prev_states[id] = logic
		anim.set_state(node, st)
		if delta_pos.length_squared() > 0.0001:
			anim.face_vec(node, delta_pos)
	anim.tick(delta, _fire_ctx)


## 逻辑状态 -> 表现层动作（AN-02/AN-13）。
## 逻辑层：walk/attack/chase/hit/repelled/lured；
## 被驱赶（repelled）时诡物在挣扎，用 drag 姿态表现猴头鬼被夹住的桥段。
func _map_state(logic: String) -> String:
	match logic:
		"walk", "chase", "lured":
			return "walk"
		"attack", "hit":
			return "attack"
		"repelled":
			return "drag"
		_:
			return "idle"


## 供主场景在事件里触发玩家临时动作（attack/throw/pickup/build/die）。
## 默认走 trigger_once：sync 每帧的 set_state 只会写 normal_state，不打断一次性动作。
func play_player_action(action: String, duration: float = -1.0) -> void:
	if _player == null or not is_instance_valid(_player):
		return
	if _player_dead and action != "die":
		return
	var d := duration if duration >= 0.0 else float(ACTION_TIME.get(action, 0.4))
	if d > 0.0:
		anim.trigger_once(_player, action, d)
	else:
		anim.set_state(_player, action)


## 攻击命中的视觉反馈（FB-ENG）：在命中点附近找最近的诡物，闪白 + 击退 + 顿帧。
## 只改表现层节点，绝不回写逻辑位置；返回触发数量（0/1）供测试观测。
func flash_hit_at(pos: Vector3, dir: Vector3, radius: float = 1.6,
		duration: float = 0.12) -> int:
	var nearest: Node3D = null
	var best_sq := maxf(radius, 0.0) * maxf(radius, 0.0)
	for id: String in _monsters.keys():
		var node: Node3D = _monsters[id]
		if node == null or not is_instance_valid(node):
			continue
		var d := (node.position - pos).length_squared()
		if d <= best_sq:
			best_sq = d
			nearest = node
	if nearest == null:
		return 0
	anim.flash_hit(nearest, duration, dir)
	return 1


## 玩家死亡表现是否已启动（自检用）。
func player_is_dead() -> bool:
	return _player_dead


## 当前诡火燃料比（表现层用于抖动加剧，AN-11）。
func set_fire_ctx(ratio: float, alarm: bool) -> void:
	_fire_ctx = {"fire_fuel_ratio": ratio, "fire_alarm": alarm}


## 当前渲染中的诡物节点数（表现自检用）。
func monster_node_count() -> int:
	return _monsters.size()


func _free_monster(id: String) -> void:
	if id.is_empty() or not _monsters.has(id):
		return
	var node: Variant = _monsters[id]
	_monsters.erase(id)
	_threat_rims.erase(id)
	_dying.erase(id)
	_kinds.erase(id)
	_prev_states.erase(id)
	anim.detach(node as Node3D)
	if node != null and is_instance_valid(node):
		(node as Node).queue_free()
