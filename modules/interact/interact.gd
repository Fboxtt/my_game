class_name InteractModule
extends Module
## 互动系统（WP-15 / TASKBOARD_R2 第4节）。
##
## 逻辑层职责：互动定义、目标注册、悬停识别、可用性判定、结果与理智联动。
## 表现层职责：鼠标检测、高亮、动画、飘字——本模块不碰节点/相机。
## 检测分三层（MOTION 4.3）：网格查表 / 距离检测 / 屏幕投影，不用物理射线。
##
## 对外服务：Services.INTERACT
##   register_target(id, action, pos, detect) / remove_target(id)
##   hover_at(pos, mode) -> String  / probe(id) -> Dictionary
##   perform(id, ctx) -> Dictionary / targets() / hovered()
## 发出事件：interact.hover / interact.performed / interact.refused

var _cfg: Dictionary = {}
var _actions: Dictionary = {}
var _detect: Dictionary = {}
var _psych: Dictionary = {}
var _targets: Dictionary = {}   # id -> { action, pos, detect, meta }
## 当前悬停目标（表现层设置/读取）
var _hovered: String = ""


func _init() -> void:
	module_name = Services.INTERACT


func setup(game_obj: Object) -> void:
	super.setup(game_obj)
	game.register_service(Services.INTERACT, self)
	_cfg = game.data().call("cfg", "interactions")
	_actions = (_cfg.get("actions", {}) as Dictionary).duplicate()
	_detect = (_cfg.get("detection", {}) as Dictionary).duplicate()
	_psych = (_cfg.get("psychology", {}) as Dictionary).duplicate()
	_targets.clear()
	_hovered = ""


func tick(dt: float) -> void:
	pass


# ---------- 目标管理 ----------

## 注册可互动对象。detect: grid / distance / screen。
func register_target(id: String, action: String, pos: Vector3, detect: String = "distance", meta: Dictionary = {}) -> bool:
	if id.is_empty() or not _actions.has(action):
		return false
	_targets[id] = {
		"action": action, "pos": pos, "detect": detect, "meta": meta.duplicate(),
	}
	return true


func remove_target(id: String) -> void:
	_targets.erase(id)
	if _hovered == id:
		_hovered = ""


func has_target(id: String) -> bool:
	return _targets.has(id)


func target(id: String) -> Dictionary:
	return (_targets.get(id, {}) as Dictionary).duplicate()


func targets() -> Dictionary:
	return _targets.duplicate()


func target_count() -> int:
	return _targets.size()


# ---------- 悬停检测（三层） ----------

## 按位置与检测方式找最近目标。mode 为 "grid"/"distance"/"screen"。
## 表现层把世界坐标或投影后的屏幕坐标传进来，本层只按距离比较。
func hover_at(pos: Vector3, mode: String = "distance") -> String:
	var best := ""
	var best_d := INF
	var radius := _radius_of(mode)
	for id: String in _targets.keys():
		var t: Dictionary = _targets[id]
		if str(t.get("detect", "")) != mode and mode != "any":
			continue
		var tpos: Vector3 = t.get("pos", Vector3.ZERO)
		var d := tpos.distance_squared_to(pos)
		if d <= radius * radius and d < best_d:
			best_d = d
			best = id
	set_hovered(best)
	return best


func _radius_of(mode: String) -> float:
	match mode:
		"grid": return float(_detect.get("gridMaxRange", 6.0))
		"screen": return float(_detect.get("screenRadius", 24.0))
		_: return float(_detect.get("distanceRadius", 3.5))


## 设置当前悬停目标，发 interact.hover 事件（表现层高亮/光标用）。
func set_hovered(id: String) -> void:
	if _hovered == id:
		return
	_hovered = id
	if id.is_empty():
		return
	var t: Dictionary = _targets.get(id, {})
	var probe := _probe_internal(id, t)
	game.bus().call("emit", Events.INTERACT_HOVER, {
		"targetId": id,
		"action": str(t.get("action", "")),
		"available": bool(probe.get("ok", false)),
	})


func hovered() -> String:
	return _hovered


# ---------- 可用性判定 ----------

## 判定某目标当前能否互动。返回 { ok, reason, action }。
func probe(id: String) -> Dictionary:
	if not _targets.has(id):
		return {"ok": false, "reason": "目标不存在", "action": ""}
	return _probe_internal(id, _targets[id])


func _probe_internal(id: String, t: Dictionary) -> Dictionary:
	var action := str(t.get("action", ""))
	var def: Dictionary = _actions.get(action, {})
	var meta: Dictionary = t.get("meta", {})
	var req := str(def.get("requires", ""))
	var result := {"ok": true, "reason": "", "action": action}
	if req.is_empty():
		return result
	# requires 是"前置条件标签"，由表现层在 meta 里提供布尔标记
	if not bool(meta.get(req, false)):
		result["ok"] = false
		result["reason"] = _require_reason(req)
	return result


func _require_reason(req: String) -> String:
	match req:
		"npc": return "这不是可对话的人"
		"item": return "需要先选中物品"
		"damaged": return "建筑完好，无需修理"
		"corpse": return "需要尸体"
		"trapped": return "诡物未被夹住"
		"suspicious": return "没有可疑之处"
		"companion": return "不是你的同伴"
		"medicine": return "需要药品"
		"feed": return "没有饲料"
		"livestock": return "不是可屠宰的生物"
		_: return "条件不满足"


# ---------- 执行互动 ----------

## 执行互动。ctx 可含 { human: bool, affinity: int, mutant: bool, ... }。
## 返回 { ok, action, reward, sanity, message }。
func perform(id: String, ctx: Dictionary = {}) -> Dictionary:
	if not _targets.has(id):
		game.bus().call("emit", Events.INTERACT_REFUSED, {
			"targetId": id, "action": "", "reason": "目标不存在",
		})
		return {
			"ok": false, "action": "", "reason": "目标不存在",
			"reward": {}, "sanity": 0.0, "message": "目标不存在",
		}
	var checked := _probe_internal(id, _targets[id])
	if not bool(checked["ok"]):
		game.bus().call("emit", Events.INTERACT_REFUSED, {
			"targetId": id, "action": str(checked["action"]), "reason": str(checked["reason"]),
		})
		return {
			"ok": false, "action": str(checked["action"]), "reason": str(checked["reason"]),
			"reward": {}, "sanity": 0.0, "message": str(checked["reason"]),
		}
	var t: Dictionary = _targets[id]
	var action := str(t.get("action", ""))
	var def: Dictionary = _actions.get(action, {})
	# 目标 meta 作为默认 ctx（itemId 等奖励参数由场景资源节点提供），调用方 ctx 优先
	var meta: Dictionary = t.get("meta", {})
	var merged_ctx := meta.duplicate()
	for k: Variant in ctx.keys():
		merged_ctx[str(k)] = ctx[k]
	var reward := _grant_reward(def, merged_ctx)
	var sanity := _apply_sanity(action, ctx)
	var msg := str(def.get("name", action)) + "完成"
	var result := {
		"ok": true, "action": action, "reward": reward,
		"sanity": sanity, "message": msg,
	}
	game.bus().call("emit", Events.INTERACT_PERFORMED, {
		"targetId": id, "action": action, "message": msg,
	})
	# 一次性互动执行后移除目标（拾取/砍树/采集等）
	if bool((t.get("meta", {}) as Dictionary).get("consume", false)):
		remove_target(id)
	return result


## 发放奖励：按 key 路由到真实账本，并保留事件通知（WP-21）。
## 仅发事件会导致砍树/挖矿"报了奖励但没到账"，所以这里直接落账。
func _grant_reward(def: Dictionary, ctx: Dictionary) -> Dictionary:
	var reward: Dictionary = def.get("reward", {})
	if reward.is_empty():
		return {}
	var granted: Dictionary = {}
	var economy: Object = game.call("service", Services.ECONOMY)
	var vision: Object = game.call("service", Services.VISION)
	var items: Object = game.call("service", Services.ITEMS)
	for key: String in reward.keys():
		var amount := float(reward[key])
		if amount <= 0.0:
			continue
		var actual := amount
		match key:
			"guishi":
				if economy != null and economy.has_method("add"):
					economy.call("add", amount)
			"wood":
				if vision != null and vision.has_method("add_wood"):
					actual = float(vision.call("add_wood", amount))
			"item", "crop":
				var item_id := str(ctx.get("itemId", ""))
				if items != null and not item_id.is_empty() and bool(items.call("grant", item_id)):
					actual = 1.0
				else:
					actual = 0.0
		if actual <= 0.0:
			continue
		granted[key] = actual
		game.bus().call("emit", Events.RESOURCE_CHANGED, {
			"key": key, "value": actual, "delta": actual,
		})
	return granted


## 理智联动：恶行扣、善行回（MOTION 4.4）。
func _apply_sanity(action: String, ctx: Dictionary) -> float:
	var value := float(_actions.get(action, {}).get("sanity", 0.0))
	# 献祭活人更重
	if action == "sacrifice" and bool(ctx.get("human", false)):
		value = float(_psych.get("sacrificeHuman", -30.0))
	# 屠宰按生物类型分级
	elif action == "slaughter":
		if bool(ctx.get("spirit", false)):
			value = float(_psych.get("slaughterSpirit", -8.0))
		elif bool(ctx.get("mutant", false)):
			value = float(_psych.get("slaughterMutant", -5.0))
		else:
			value = float(_psych.get("slaughterNormal", -3.0))
	# 与高好感 NPC 交谈回更多理智
	elif action == "talk" and int(ctx.get("affinity", 0)) >= 50:
		value = float(_psych.get("talkHighAffinity", 10.0))
	if is_equal_approx(value, 0.0):
		return 0.0
	var who := str(ctx.get("who", "player"))
	var mind: Object = game.call("service", Services.MIND)
	if mind != null:
		if value > 0.0:
			mind.call("restore_san", who, value, "interact_" + action)
		else:
			mind.call("drain", who, absf(value), "interact_" + action)
	return value


# ---------- 查询 ----------

func action_def(action: String) -> Dictionary:
	return (_actions.get(action, {}) as Dictionary).duplicate()


func action_ids() -> Array:
	return _actions.keys()
