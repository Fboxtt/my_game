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
## 玩家节点
var _player: Node3D = null
## 数据加载器（查诡物的 assetId 用）
var _data: Node = null


## 注入数据加载器。
func setup(data_node: Node) -> void:
	_data = data_node


## 创建玩家节点。
func setup_player(asset_id: String, pos: Vector3) -> void:
	if _player != null:
		_player.queue_free()
	_player = ProxyFactory.create(asset_id)
	_player.name = "Player"
	_player.position = pos
	add_child(_player)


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
	_monsters[id] = node


func on_monster_killed(payload: Dictionary) -> void:
	_free_monster(str(payload.get("id", "")))


func on_monster_removed(payload: Dictionary) -> void:
	_free_monster(str(payload.get("id", "")))


## 清空表现层节点（重开时用）。事件订阅仍由主场景重新绑定。
func clear() -> void:
	for id: String in _monsters.keys():
		_free_monster(id)
	if _player != null and is_instance_valid(_player):
		(_player as Node).queue_free()
	_player = null


## 每帧同步位置。monsters_service / player_service 为空时跳过对应部分。
func sync(monsters_service: Object, player_service: Object, delta: float) -> void:
	# 指数插值系数：帧率无关
	var k := 1.0 - exp(-12.0 * delta)
	if player_service != null and _player != null:
		var p: Vector3 = player_service.call("position")
		_player.position = _player.position.lerp(p, k)
	if monsters_service == null:
		return
	for id: String in _monsters.keys():
		var node: Node3D = _monsters[id]
		if not is_instance_valid(node):
			continue
		var target: Vector3 = monsters_service.call("pos_of", id)
		node.position = node.position.lerp(target, k)


## 当前渲染中的诡物节点数（表现自检用）。
func monster_node_count() -> int:
	return _monsters.size()


func _free_monster(id: String) -> void:
	if id.is_empty() or not _monsters.has(id):
		return
	var node: Variant = _monsters[id]
	_monsters.erase(id)
	if node != null and is_instance_valid(node):
		(node as Node).queue_free()
