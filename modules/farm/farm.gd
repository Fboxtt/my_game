class_name FarmModule
extends Module
## 农田模块：种植、生长、收获，以及用诡物尸体施肥。
##
## 农田本身走 build 服务放置（data/buildings/farm.json），本模块只管地块里的作物，
## 订阅 building.placed / building.upgraded / building.removed 与 monster.killed。
##
## 对外能力（服务名见 core/services.gd）：
##   plant / harvest / fertilize / plots / ready_count / corpse_count / crops
##
## 发出事件：crop.ready / crop.harvested
## 订阅事件：building.placed / building.upgraded / building.removed / monster.killed
##
## 数值来自 data/config/farm.json 与 data/buildings/farm.json。

const DEF_ID := "farm"

## 农田：building_id -> { "level": int, "growthMul": float, "yieldMul": float,
##                        "plots": Array[Dictionary] }
var farms: Dictionary = {}
## 可用于施肥的诡物尸体（每次击杀 +1）
var corpses: int = 0

var _cfg: Dictionary = {}
var _crops: Dictionary = {}


func _init() -> void:
	module_name = Services.FARM


func setup(game: Object) -> void:
	super.setup(game)
	game.register_service(Services.FARM, self)
	_cfg = game.data().call("cfg", "farm")
	_crops = _cfg.get("crops", {})
	game.bus().call("on", Events.BUILDING_PLACED, _on_building_placed)
	game.bus().call("on", Events.BUILDING_UPGRADED, _on_building_upgraded)
	game.bus().call("on", Events.BUILDING_REMOVED, _on_building_removed)
	game.bus().call("on", Events.MONSTER_KILLED, _on_monster_killed)


func tick(dt: float) -> void:
	if farms.is_empty():
		return
	for id: String in farms.keys():
		var f: Dictionary = farms[id]
		var plot_list: Array = f["plots"]
		for i: int in range(plot_list.size()):
			var plot: Dictionary = plot_list[i]
			var crop_id := str(plot.get("cropId", ""))
			if crop_id.is_empty() or bool(plot.get("ready", false)):
				continue
			if not _crops.has(crop_id):
				continue
			var crop: Dictionary = _crops[crop_id]
			var grow := maxf(float(crop.get("growSec", 30.0)) * float(f["growthMul"]), 0.1)
			var progress := clampf(float(plot.get("progress", 0.0)) + dt / grow, 0.0, 1.0)
			plot["progress"] = progress
			if progress >= 1.0:
				plot["ready"] = true
				game.bus().call("emit", Events.CROP_READY, {
					"buildingId": id, "cropId": crop_id,
				})


# ---------- 对外服务 ----------

## 在空地块种作物。crop_id 为空则用默认作物。成功返回 true。
func plant(building_id: String, crop_id: String = "") -> bool:
	if not farms.has(building_id):
		return false
	if crop_id.is_empty():
		crop_id = str(_cfg.get("defaultCrop", "mushroom"))
	if not _crops.has(crop_id):
		return false
	var f: Dictionary = farms[building_id]
	var plot_list: Array = f["plots"]
	var slot := -1
	for i: int in range(plot_list.size()):
		if str((plot_list[i] as Dictionary).get("cropId", "")).is_empty():
			slot = i
			break
	if slot < 0:
		return false
	var crop: Dictionary = _crops[crop_id]
	var eco: Object = game.call("service", Services.ECONOMY)
	var cost := float(crop.get("seedCost", 0.0))
	if eco == null or not bool(eco.call("spend", cost)):
		return false
	plot_list[slot] = {"cropId": crop_id, "progress": 0.0, "ready": false}
	return true


## 收获第一块成熟作物，返回 {cropId, yield}；没有成熟的返回空字典。
func harvest(building_id: String) -> Dictionary:
	if not farms.has(building_id):
		return {}
	var f: Dictionary = farms[building_id]
	var plot_list: Array = f["plots"]
	for i: int in range(plot_list.size()):
		var plot: Dictionary = plot_list[i]
		if not bool(plot.get("ready", false)):
			continue
		var crop_id := str(plot["cropId"])
		var crop: Dictionary = _crops.get(crop_id, {})
		var amount := float(crop.get("yield", 0.0)) * float(f["yieldMul"])
		var eco: Object = game.call("service", Services.ECONOMY)
		if eco != null:
			eco.call("add", amount)
		plot_list[i] = {"cropId": "", "progress": 0.0, "ready": false}
		game.bus().call("emit", Events.CROP_HARVESTED, {
			"buildingId": building_id, "cropId": crop_id, "yield": amount,
		})
		return {"cropId": crop_id, "yield": amount}
	return {}


## 用一具诡物尸体给生长中的作物施肥，缩短剩余生长时间。
func fertilize(building_id: String) -> bool:
	if corpses <= 0 or not farms.has(building_id):
		return false
	var f: Dictionary = farms[building_id]
	var cut := maxf(float(_cfg.get("fertilizerCut", 0.4)), 0.0)
	var worked := false
	for plot: Dictionary in f["plots"]:
		if str(plot.get("cropId", "")).is_empty() or bool(plot.get("ready", false)):
			continue
		var progress := clampf(float(plot.get("progress", 0.0)) + cut, 0.0, 1.0)
		plot["progress"] = progress
		if progress >= 1.0:
			plot["ready"] = true
			game.bus().call("emit", Events.CROP_READY, {
				"buildingId": building_id, "cropId": str(plot["cropId"]),
			})
		worked = true
		break
	if worked:
		corpses -= 1
	return worked


## 地块状态（副本）：[{cropId, progress, ready}]
func plots(building_id: String) -> Array[Dictionary]:
	if not farms.has(building_id):
		return []
	var result: Array[Dictionary] = []
	for plot: Dictionary in (farms[building_id] as Dictionary)["plots"]:
		result.append(plot.duplicate())
	return result


func ready_count(building_id: String) -> int:
	var n := 0
	for plot: Dictionary in plots(building_id):
		if bool(plot.get("ready", false)):
			n += 1
	return n


func corpse_count() -> int:
	return corpses


## 可用作物定义，id -> def。
func crops() -> Dictionary:
	return _crops


# ---------- 内部 ----------

func _on_building_placed(payload: Dictionary) -> void:
	if str(payload.get("defId", "")) != DEF_ID:
		return
	var id := str(payload.get("id", ""))
	if id.is_empty():
		return
	_sync_farm(id, int(payload.get("level", 1)))


func _on_building_upgraded(payload: Dictionary) -> void:
	if str(payload.get("defId", "")) != DEF_ID:
		return
	_sync_farm(str(payload.get("id", "")), int(payload.get("level", 1)))


func _on_building_removed(payload: Dictionary) -> void:
	farms.erase(str(payload.get("id", "")))


func _on_monster_killed(_payload: Dictionary) -> void:
	corpses += 1


## 按等级重建地块；升级时保留已有作物，只扩充空地并更新倍率。
func _sync_farm(id: String, level: int) -> void:
	var stats: Dictionary = game.data().call("building_stats", DEF_ID, level)
	if stats.is_empty():
		return
	var old: Dictionary = farms.get(id, {"plots": []})
	var old_plots: Array = old.get("plots", [])
	var target := maxi(1, int(stats.get("plots", 4)))
	var plot_list: Array = []
	for i: int in range(target):
		if i < old_plots.size():
			plot_list.append((old_plots[i] as Dictionary).duplicate())
		else:
			plot_list.append({"cropId": "", "progress": 0.0, "ready": false})
	farms[id] = {
		"level": level,
		"growthMul": maxf(float(stats.get("growthMul", 1.0)), 0.01),
		"yieldMul": maxf(float(stats.get("yieldMul", 1.0)), 0.01),
		"plots": plot_list,
	}
