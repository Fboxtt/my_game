class_name SitesModule
extends Module
## 多站点旅行：站点切换、旅行冷却与站点倍率。
##
## 对外能力（服务名见 core/services.gd）：
##   sites / site_info / current / current_info / travel_to /
##   modifier / cooldown_left / visit_count / visits
## 发出事件：site.arrived
## 订阅事件：day.started
##
## 数值来自 data/config/sites.json。诡石、背包与蓝图跨站点共享，
## 本模块只保存当前站点、冷却与访问次数，不复制基地状态。

## 当前站点 id
var _current: String = ""
## 剩余旅行冷却天数
var _cooldown: int = 0
## 各站点访问次数：siteId -> int
var _visits: Dictionary = {}
## 配置缓存（不进存档）
var _cfg: Dictionary = {}
## 站点定义：siteId -> Dictionary（保持配置顺序，不进存档）
var _defs: Dictionary = {}


func _init() -> void:
	module_name = Services.SITES


func setup(game: Object) -> void:
	super.setup(game)
	game.register_service(Services.SITES, self)
	_cfg = game.data().call("cfg", "sites")
	_defs.clear()
	var entries: Array = _cfg.get("sites", [])
	for entry: Variant in entries:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var def: Dictionary = entry
		var id := str(def.get("id", ""))
		if id.is_empty() or _defs.has(id):
			continue
		_defs[id] = def
	if _current.is_empty() and not _defs.is_empty():
		_current = str(_defs.keys()[0])
	game.bus().call("on", Events.DAY_STARTED, _on_day_started)


func tick(_dt: float) -> void:
	pass


# ---------- 对外服务 ----------

## 全部站点定义的快照（按配置顺序）。
func sites() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for id: String in _defs.keys():
		result.append((_defs[id] as Dictionary).duplicate(true))
	return result


## 某站点的定义快照；未知站点返回空字典。
func site_info(site_id: String) -> Dictionary:
	if not _defs.has(site_id):
		return {}
	return (_defs[site_id] as Dictionary).duplicate(true)


## 当前站点 id。
func current() -> String:
	return _current


## 当前站点的定义快照。
func current_info() -> Dictionary:
	return site_info(_current)


## 旅行到站点：站点存在、非当前站点、冷却为 0 且扣费成功才切换。
## 失败时不扣钱、不切换、不发事件。
func travel_to(site_id: String) -> bool:
	if not _defs.has(site_id) or site_id == _current:
		return false
	if _cooldown > 0:
		return false
	var eco: Object = game.call("service", Services.ECONOMY)
	if eco == null:
		return false
	var def: Dictionary = _defs[site_id]
	var cost := float(def.get("travelCost", 0.0))
	if not bool(eco.call("spend", cost)):
		return false
	_current = site_id
	_cooldown = maxi(0, int(_cfg.get("travelCooldownDays", 1)))
	_visits[site_id] = visit_count(site_id) + 1
	var day := 1
	if game.clock != null:
		day = int(game.clock.day)
	game.bus().call("emit", Events.SITE_ARRIVED, {
		"siteId": site_id,
		"name": str(def.get("name", "")),
		"day": day,
	})
	return true


## 当前站点的倍率；未知 key 返回 1.0。
func modifier(key: String) -> float:
	if key != "guishiMul" and key != "monsterMul" and key != "fuelBurnMul":
		return 1.0
	var def: Dictionary = _defs.get(_current, {})
	return float(def.get(key, 1.0))


## 剩余冷却天数。
func cooldown_left() -> int:
	return _cooldown


## 某站点的访问次数；没去过返回 0。
func visit_count(site_id: String) -> int:
	return int(_visits.get(site_id, 0))


## 访问次数快照：siteId -> int。
func visits() -> Dictionary:
	return _visits.duplicate()


# ---------- 内部 ----------

## 每天开始时冷却 -1，最低 0。
func _on_day_started(_payload: Dictionary) -> void:
	_cooldown = maxi(0, _cooldown - 1)
