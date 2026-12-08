class_name WorldResources
extends Node3D
## 世界资源节点层（WP-21）：在地图上生成砍树/挖矿/采集/搜废墟的可互动实体。
##
## 只读地图配置、只发互动注册，不写游戏数据。资源点用确定性哈希选位，
## 同一张地图每次开局位置一致，方便回归测试与玩家记忆。
##
## 对外能力：
##   setup(game, map_def) / spawn_all() / clear() / node_of(id) / ids()
##   consume(id) / count()
## 订阅事件：interact.performed（一次性资源被取走时同步移除模型）
## 发出事件：无（奖励由 interact 模块发 resource.changed）

const RES_PREFIX := "res_"
## 服务实体目标前缀（建筑/NPC），由 register_entity_targets 注册
const ENT_PREFIX := "ent_"

## 资源定义：asset 用现成 GLB，action 对应 interactions.json，item 给采集/搜废墟用。
const KINDS: Array = [
	{"kind": "tree", "action": "chop_tree", "asset": "tile_tree", "item": "", "weight": 30},
	{"kind": "ore", "action": "mine_vein", "asset": "tile_rock_b", "item": "", "weight": 25},
	{"kind": "herb", "action": "gather", "asset": "item_seed_monkey_mushroom", "item": "mushroom_seed", "weight": 25},
	{"kind": "ruin", "action": "search_ruin", "asset": "tile_rock_a", "item": "guishi_shard", "weight": 20},
]

var _game: Object = null
var _map_def: Dictionary = {}
var _nodes: Dictionary = {}       # id -> Node3D
var _meta: Dictionary = {}        # id -> {kind, action, cell}
var _entities: Dictionary = {}    # ent id -> {action, targetId, meta}

var _interact_svc: Object = null


func _exit_tree() -> void:
	clear()


## 装配。map_def 是 data.map(MAP_ID) 的字典。
func setup(game_obj: Object, map_def: Dictionary) -> void:
	_game = game_obj
	_map_def = map_def
	_interact_svc = _game.call("service", Services.INTERACT) if _game != null else null
	if _interact_svc != null:
		_game.bus().call("on", Events.INTERACT_PERFORMED, _on_interact_performed)


## 按地图生成资源点。density_permille 是千分比（默认 45 ≈ 每 22 格一个）。
## 避开 F（诡火）与 #（岩壁），只在 '.' 空地上放，且离出生点至少 keepout 格。
func spawn_all(density_permille: int = 45, keepout: int = 3) -> int:
	clear()
	if _map_def.is_empty():
		return 0
	var rows: Array = _map_def.get("rows", [])
	if rows.is_empty():
		return 0
	var cell := float(_map_def.get("cellSize", 2.0))
	var origin_x := -(str(rows[0]).length() - 1) * cell * 0.5
	var origin_z := -(rows.size() - 1) * cell * 0.5
	var fire_cell: Variant = SceneBuilder.find_cell(_map_def, "F")

	var spawned := 0
	for r: int in rows.size():
		var row := str(rows[r])
		for c: int in row.length():
			if row[c] != ".":
				continue
			if fire_cell != null:
				# find_cell 返回世界坐标，反算回网格行列做 keepout 判断
				var fc: Vector3 = fire_cell
				var fc_r := int(round(fc.z / cell + (rows.size() - 1) * 0.5))
				var fc_c := int(round(fc.x / cell + (str(rows[0]).length() - 1) * 0.5))
				if absi(r - fc_r) <= keepout and absi(c - fc_c) <= keepout:
					continue
			# 确定性哈希：同一格永远同一个结果，不消耗 game RNG
			var seed_val := (r * 73856093) ^ (c * 19349663) ^ 0x5A17
			if (seed_val & 0x3FF) >= density_permille * 1024 / 1000:
				continue
			var kind_def: Dictionary = _pick_kind(seed_val)
			if kind_def.is_empty():
				continue
			var id := "%s%d_%d" % [RES_PREFIX, r, c]
			var pos := Vector3(origin_x + c * cell, 0.0, origin_z + r * cell)
			var node := ProxyFactory.create(str(kind_def.get("asset", "tile_tree")))
			node.name = id
			node.position = pos
			# 资源模型偏小，稍微放大让它在俯视角可辨识；树本身已是地形件，保持原尺寸
			if str(kind_def.get("kind", "")) != "tree":
				node.scale = node.scale * 1.6
			add_child(node)
			_nodes[id] = node
			_meta[id] = {
				"kind": str(kind_def.get("kind", "")),
				"action": str(kind_def.get("action", "")),
				"cell": [r, c],
			}
			if _interact_svc != null:
				var meta := {"consume": true}
				var item_id := str(kind_def.get("item", ""))
				if not item_id.is_empty():
					meta["itemId"] = item_id
				_interact_svc.call("register_target", id, str(kind_def.get("action", "")),
					pos, "distance", meta)
			spawned += 1
	return spawned


## 用哈希高位选资源类型，权重来自 KINDS。
static func _pick_kind(seed_val: int) -> Dictionary:
	var total := 0
	for k: Variant in KINDS:
		total += int((k as Dictionary).get("weight", 0))
	var roll := absi(seed_val >> 10) % maxi(total, 1)
	for k: Variant in KINDS:
		var d: Dictionary = k
		roll -= int(d.get("weight", 0))
		if roll < 0:
			return d
	return {}


## 资源被取走：同步移除模型（interact 模块已移除目标）。
func consume(id: String) -> bool:
	if not _nodes.has(id):
		return false
	var node: Variant = _nodes[id]
	_nodes.erase(id)
	_meta.erase(id)
	if is_instance_valid(node):
		(node as Node).queue_free()
	return true


## 互动事件回调：只对资源 id 反应，掉落物由 main 自己清理。
func _on_interact_performed(payload: Dictionary) -> void:
	var id := str(payload.get("targetId", ""))
	if id.begins_with(RES_PREFIX):
		consume(id)


## 注册服务实体为互动目标（WP-21）：建筑按标签给动作，NPC 给对话/赠礼。
## building_nodes 是 main 的建筑 id -> Node3D 表。
func register_entity_targets(building_nodes: Dictionary) -> int:
	if _interact_svc == null or _game == null:
		return 0
	var build: Object = _game.call("service", Services.BUILD)
	if build == null:
		return 0
	var npc: Object = _game.call("service", Services.NPC)
	var count := 0
	# 建筑：按 defId 标签决定动作
	for id: Variant in build.call("ids"):
		var bid := str(id)
		var node: Variant = building_nodes.get(bid, null)
		if node == null or not is_instance_valid(node):
			continue
		var def_id := str(build.call("def_of", bid))
		var def: Dictionary = _game.data().call("building", def_id)
		var tags: Array = def.get("tags", [])
		var action := ""
		if tags.has("farm"):
			action = "harvest"
		elif tags.has("ritual"):
			action = "sacrifice"
		elif str(def_id) == "wall_gate":
			action = "gate"
		elif tags.has("wall"):
			# 城墙受伤才可修理，由 meta.damaged 标记；默认 false 会被 probe 拒绝
			action = "repair"
		if action.is_empty():
			continue
		var ent_id := ENT_PREFIX + bid
		var meta := {
			"targetId": bid, "defId": def_id,
			"damaged": float(build.call("durability_of", bid)) < 99.0,
			"corpse": true,
		}
		_interact_svc.call("register_target", ent_id, action,
			(node as Node3D).position, "distance", meta)
		_entities[ent_id] = {"action": action, "targetId": bid, "meta": meta}
		count += 1
	# NPC：按配置生成对话/赠礼目标，位置固定在火点周围
	if npc != null:
		var npc_cfg: Dictionary = _game.data().call("cfg", "npc")
		var entries: Array = npc_cfg.get("npcs", [])
		var fire_cell: Variant = SceneBuilder.find_cell(_map_def, "F")
		var base := Vector3.ZERO
		if fire_cell != null:
			base = fire_cell
		for i: int in entries.size():
			var entry: Dictionary = entries[i]
			var nid := str(entry.get("id", ""))
			if nid.is_empty():
				continue
			var npos := base + Vector3(4.0 + float(i) * 2.0, 0.0, -3.0)
			var ent_id := ENT_PREFIX + "npc_" + nid
			var meta := {"npc": true, "targetId": nid, "giftItem": str(entry.get("giftItem", ""))}
			_interact_svc.call("register_target", ent_id, "talk", npos, "distance", meta)
			_entities[ent_id] = {"action": "talk", "targetId": nid, "meta": meta}
			count += 1
	return count


## 增量注册单个建筑（建造回调用）。返回是否注册了互动动作。
func register_building(building_id: String, def_id: String, pos: Vector3) -> bool:
	if _interact_svc == null or _game == null:
		return false
	var def: Dictionary = _game.data().call("building", def_id)
	var tags: Array = def.get("tags", [])
	var build: Object = _game.call("service", Services.BUILD)
	var action := ""
	if tags.has("farm"):
		action = "harvest"
	elif tags.has("ritual"):
		action = "sacrifice"
	elif def_id == "wall_gate":
		action = "gate"
	elif tags.has("wall"):
		action = "repair"
	if action.is_empty():
		return false
	var ent_id := ENT_PREFIX + building_id
	var meta := {
		"targetId": building_id, "defId": def_id,
		"damaged": build != null and float(build.call("durability_of", building_id)) < 99.0,
		"corpse": true,
	}
	_interact_svc.call("register_target", ent_id, action, pos, "distance", meta)
	_entities[ent_id] = {"action": action, "targetId": building_id, "meta": meta}
	return true


## 查询实体互动信息。
func entity_of(ent_id: String) -> Dictionary:
	return _entities.get(ent_id, {})


## 清空全部资源点、实体目标与互动注册。
func clear() -> void:
	for id: String in _entities.keys():
		if _interact_svc != null:
			_interact_svc.call("remove_target", id)
	_entities.clear()
	for id: String in _nodes.keys():
		var node: Variant = _nodes[id]
		if is_instance_valid(node):
			(node as Node).queue_free()
		if _interact_svc != null:
			_interact_svc.call("remove_target", id)
	_nodes.clear()
	_meta.clear()


func count() -> int:
	return _nodes.size()


func ids() -> Array[String]:
	var result: Array[String] = []
	for id: String in _nodes.keys():
		result.append(id)
	return result


func node_of(id: String) -> Node3D:
	return _nodes.get(id, null) as Node3D


func info_of(id: String) -> Dictionary:
	return _meta.get(id, {})
