class_name FireModule
extends Module
## 诡火模块：安全圈、燃料消耗、升级。
##
## 核心规则（来自原著）：黑夜一到诡物肆虐，只有诡火光圈内是安全的。
## 燃料耗尽则光圈熄灭。
##
## 对外能力（服务名见 core/services.gd）：
##   - is_safe(pos) -> bool          某位置是否在任意光圈内
##   - add_fuel(fire_id, amount)     加燃料（超出容量部分丢弃）；损坏的火只存燃料不重燃
##   - radius_of(fire_id) -> float   当前安全半径，熄灭返回 0
##   - is_damaged(fire_id) -> bool   是否已损坏（熄灭即损坏，原著设定）
##   - repair_fire(fire_id) -> bool  花诡石修复并重燃
##   - repair_cost_of(fire_id) -> float 修复花费
##   - damage_reason_of(fire_id) -> String 熄灭原因
##   - extinguish(fire_id, reason, by_player) -> bool  敌对熄灭 / 玩家主动熄火
##   - quench(fire_id) -> bool  玩家主动熄火（不损坏、燃料保留）
##   - relight(fire_id) -> bool  主动熄火后免费重燃
##   - is_quenched(fire_id) -> bool  是否为玩家主动熄火状态
##
## 熄灭 = 损坏：敌对熄灭不能靠加燃料复活，必须花钱修复。
## 例外是玩家主动熄火（quench）：这是战术诱敌手段，不损坏、燃料原地保留，
## 但需要显式 relight 才会重新点亮，避免"想诱敌却顺手续命点亮"。
## 玩家投进去的燃料会存着，修复/重燃后立刻能用，避免误操作浪费资源。
##
## 发出事件：fire.fuelChanged / fire.radiusChanged / fire.extinguished / fire.damaged / fire.repaired
## 订阅事件：building.placed / building.upgraded
##
## 数值全部来自 `data/buildings/fire.json`，不写死在代码里。

const DEF_ID := "fire"

## 亮度是"能不能挡住诡物"的判据：亮度 >= 诡物品级，诡物就进不了光圈。
## 低级诡火挡低级诡物，高级诡火才能挡高级诡物；燃料见底时亮度下降，
## 原本挡得住的诡物也会扑进来。brightness_of 供 monsters 模块查询。
##
## 燃料见底时仍保留的亮度比例（0.5 = 最低还有满亮的一半）
var _brightness_floor: float = 0.5

## 诡火状态：id -> { "pos": Vector3, "level": int, "fuel": float, "capacity": float,
##                  "burn": float, "radius": float, "alive": bool, "radiusMul": float,
##                  "brightness": float, "damaged": bool, "extinguishReason": String,
##                  "byPlayer": bool, "repairCost": float, "repairFuelRatio": float }
var fires: Dictionary = {}


func _init() -> void:
	module_name = Services.FIRE


func setup(game: Object) -> void:
	super.setup(game)
	game.register_service(Services.FIRE, self)
	var combat: Dictionary = game.data().call("cfg", "combat")
	_brightness_floor = clampf(float(combat.get("brightnessFuelFloor", 0.5)), 0.0, 1.0)
	game.bus().call("on", Events.BUILDING_PLACED, _on_building_placed)
	game.bus().call("on", Events.BUILDING_UPGRADED, _on_building_upgraded)
	game.bus().call("on", Events.BUILDING_REMOVED, _on_building_removed)


func tick(dt: float) -> void:
	var ids: Array = fires.keys()
	for id: String in ids:
		var f: Dictionary = fires[id]
		if not bool(f["alive"]):
			continue
		var fuel := float(f["fuel"]) - float(f["burn"]) * dt * _weather_burn_mul()
		var capacity := float(f["capacity"])
		if fuel <= 0.0:
			f["fuel"] = 0.0
			_extinguish(f, id, "burnt_out")
			game.bus().call("emit", Events.FIRE_FUEL_CHANGED, {"fireId": id, "fuel": 0.0, "capacity": capacity})
			continue
		f["fuel"] = fuel
		# 半径随燃料线性收缩到 0：燃料越少光圈越小，制造"燃料不足"的压迫感
		var full_radius := float(f["fullRadius"])
		var ratio := clampf(fuel / capacity, 0.0, 1.0)
		var new_radius := full_radius * ratio
		var old_radius := float(f["radius"])
		f["radius"] = new_radius
		_refresh_brightness(f)
		game.bus().call("emit", Events.FIRE_FUEL_CHANGED, {"fireId": id, "fuel": fuel, "capacity": capacity})
		# 半径变化超过 0.01 米才发事件，避免每步都刷
		if absf(new_radius - old_radius) > 0.01:
			game.bus().call("emit", Events.FIRE_RADIUS_CHANGED, {"fireId": id, "radius": new_radius})


# ---------- 对外服务 ----------

## 该位置是否在任意诡火的安全圈内。
func is_safe(pos: Vector3) -> bool:
	for id: String in fires.keys():
		var f: Dictionary = fires[id]
		if not bool(f["alive"]):
			continue
		var center: Vector3 = f["pos"]
		# 只比较水平距离：光圈是地面上的圆
		var dx := pos.x - center.x
		var dz := pos.z - center.z
		if dx * dx + dz * dz <= float(f["radius"]) * float(f["radius"]):
			return true
	return false


## 往指定诡火加燃料。超出容量的部分丢弃。返回实际加入的量。
func add_fuel(fire_id: String, amount: float) -> float:
	if not fires.has(fire_id):
		return 0.0
	var f: Dictionary = fires[fire_id]
	if amount <= 0.0:
		return 0.0
	var capacity := float(f["capacity"])
	var before := float(f["fuel"])
	var after := minf(before + amount, capacity)
	f["fuel"] = after
	# 原著：熄灭即损坏。损坏的火加燃料只是"存着"，不会自己重燃，必须修复。
	# 主动熄火也一样：燃料存着，但要显式 relight 才亮，避免误把诱敌变成点亮。
	# 没损坏也没主动熄火时（正常续命）加燃料才直接重燃。
	if not bool(f["damaged"]) and not bool(f["alive"]) and not _is_quenched(f) and after > 0.0:
		f["alive"] = true
	var added := after - before
	if bool(f["damaged"]) or _is_quenched(f):
		# 损坏态：光圈与亮度保持 0，等修复后再按存着的燃料点亮
		f["radius"] = 0.0
		f["brightness"] = 0.0
	else:
		f["radius"] = float(f["fullRadius"]) * clampf(after / capacity, 0.0, 1.0)
		_refresh_brightness(f)
	game.bus().call("emit", Events.FIRE_FUEL_CHANGED, {"fireId": fire_id, "fuel": after, "capacity": capacity})
	game.bus().call("emit", Events.FIRE_RADIUS_CHANGED, {"fireId": fire_id, "radius": float(f["radius"])})
	return added


## 修复损坏的诡火并重燃。走 economy.spend() 扣诡石，失败则不修、不发事件。
## 修复后至少恢复到 repairFuelRatio 的燃料，避免"修了还是黑的"死局。
## 玩家此前投进去的燃料会保留，所以修复后通常比最低值更高。
func repair_fire(fire_id: String) -> bool:
	if not fires.has(fire_id):
		return false
	var f: Dictionary = fires[fire_id]
	if not bool(f["damaged"]):
		return false
	var cost := float(f["repairCost"])
	var eco: Object = game.call("service", Services.ECONOMY)
	if eco != null and not bool(eco.call("spend", cost)):
		return false
	if eco == null:
		# 单模块自测没有经济服务：只验证修复状态机，跳过扣费
		pass
	f["damaged"] = false
	f["byPlayer"] = false
	f["extinguishReason"] = ""
	game.bus().call("emit", Events.FIRE_REPAIRED, {"fireId": fire_id, "cost": cost})
	var capacity := float(f["capacity"])
	var min_fuel := capacity * float(f["repairFuelRatio"])
	var fuel := maxf(float(f["fuel"]), min_fuel)
	f["fuel"] = fuel
	f["alive"] = fuel > 0.0
	f["radius"] = float(f["fullRadius"]) * clampf(fuel / maxf(capacity, 0.0001), 0.0, 1.0)
	_refresh_brightness(f)
	game.bus().call("emit", Events.FIRE_FUEL_CHANGED, {"fireId": fire_id, "fuel": fuel, "capacity": capacity})
	game.bus().call("emit", Events.FIRE_RADIUS_CHANGED, {"fireId": fire_id, "radius": float(f["radius"])})
	return true


## 铜管自动修复：由 ritual 模块调用，免费但同样只修损坏态。
## 与 repair_fire 的区别只是不走 economy.spend（铜管是已建成的基础设施）。
func auto_repair(fire_id: String) -> bool:
	if not fires.has(fire_id):
		return false
	var f: Dictionary = fires[fire_id]
	if not bool(f["damaged"]):
		return false
	f["damaged"] = false
	f["byPlayer"] = false
	f["extinguishReason"] = ""
	game.bus().call("emit", Events.FIRE_REPAIRED, {"fireId": fire_id, "cost": 0.0})
	var capacity := float(f["capacity"])
	var fuel := maxf(float(f["fuel"]), capacity * float(f["repairFuelRatio"]))
	f["fuel"] = fuel
	f["alive"] = fuel > 0.0
	f["radius"] = float(f["fullRadius"]) * clampf(fuel / maxf(capacity, 0.0001), 0.0, 1.0)
	_refresh_brightness(f)
	game.bus().call("emit", Events.FIRE_FUEL_CHANGED, {"fireId": fire_id, "fuel": fuel, "capacity": capacity})
	game.bus().call("emit", Events.FIRE_RADIUS_CHANGED, {"fireId": fire_id, "radius": float(f["radius"])})
	return true


## 熄灭入口。敌对熄灭（诡物扑火 / 暴雨 / 诡王能量弹）带 reason 并进入损坏态；
## by_player=true 是战术主动熄火：不烧掉燃料、不损坏，随时可 relight。
## 已经灭掉的火不重复发事件。返回是否真的熄灭了。
func extinguish(fire_id: String, reason: String, by_player: bool = false) -> bool:
	if not fires.has(fire_id):
		return false
	var f: Dictionary = fires[fire_id]
	if not bool(f["alive"]) or bool(f["damaged"]):
		return false
	if by_player:
		f["alive"] = false
		f["radius"] = 0.0
		f["brightness"] = 0.0
		f["extinguishReason"] = "manual"
		f["byPlayer"] = true
		game.bus().call("emit", Events.FIRE_RADIUS_CHANGED, {"fireId": fire_id, "radius": 0.0})
		game.bus().call("emit", Events.FIRE_EXTINGUISHED, {"fireId": fire_id, "reason": "manual"})
		# 不发 fire.damaged：主动熄火是战术手段，不是事故，修复按钮不该亮起
		return true
	var capacity := float(f["capacity"])
	f["fuel"] = 0.0
	_extinguish(f, fire_id, reason)
	game.bus().call("emit", Events.FIRE_FUEL_CHANGED, {"fireId": fire_id, "fuel": 0.0, "capacity": capacity})
	return true


## 玩家主动熄火：诱敌/迁址用。燃料保留，光圈和亮度归零，不进损坏态。
func quench(fire_id: String) -> bool:
	return extinguish(fire_id, "manual", true)


## 主动熄火后重新点亮：免费、不扣燃料，但必须还有存 fuel。
## 损坏的火不能走这里，必须 repair_fire()。
func relight(fire_id: String) -> bool:
	if not fires.has(fire_id):
		return false
	var f: Dictionary = fires[fire_id]
	if bool(f["alive"]) or bool(f["damaged"]) or not _is_quenched(f):
		return false
	var capacity := float(f["capacity"])
	var fuel := float(f["fuel"])
	if fuel <= 0.0:
		return false
	f["alive"] = true
	f["byPlayer"] = false
	f["extinguishReason"] = ""
	f["radius"] = float(f["fullRadius"]) * clampf(fuel / maxf(capacity, 0.0001), 0.0, 1.0)
	_refresh_brightness(f)
	game.bus().call("emit", Events.FIRE_RADIUS_CHANGED, {"fireId": fire_id, "radius": float(f["radius"])})
	game.bus().call("emit", Events.FIRE_FUEL_CHANGED, {"fireId": fire_id, "fuel": fuel, "capacity": capacity})
	return true


## 是否处于玩家主动熄火（黑暗但没坏，可以免费重燃）。
func is_quenched(fire_id: String) -> bool:
	if not fires.has(fire_id):
		return false
	return _is_quenched(fires[fire_id])


func _is_quenched(f: Dictionary) -> bool:
	return not bool(f["alive"]) and not bool(f["damaged"]) and bool(f.get("byPlayer", false))


## 抽走燃料（诡物攻击诡火时用）。燃料归零则熄灭。返回实际抽走的量。
## 与 add_fuel 相对：add_fuel 是玩家续命，drain_fuel 是诡物破坏。
func drain_fuel(fire_id: String, amount: float) -> float:
	if not fires.has(fire_id):
		return 0.0
	var f: Dictionary = fires[fire_id]
	if amount <= 0.0:
		return 0.0
	if not bool(f["alive"]):
		return 0.0
	var capacity := float(f["capacity"])
	var before := float(f["fuel"])
	var after := maxf(before - amount, 0.0)
	f["fuel"] = after
	var old_radius := float(f["radius"])
	game.bus().call("emit", Events.FIRE_FUEL_CHANGED, {"fireId": fire_id, "fuel": after, "capacity": capacity})
	if after <= 0.0:
		_extinguish(f, fire_id, "drained")
		return before
	f["radius"] = float(f["fullRadius"]) * clampf(after / capacity, 0.0, 1.0)
	_refresh_brightness(f)
	if absf(float(f["radius"]) - old_radius) > 0.01:
		game.bus().call("emit", Events.FIRE_RADIUS_CHANGED, {"fireId": fire_id, "radius": float(f["radius"])})
	return before - after


## 指定诡火当前的安全半径。熄灭了返回 0。
func radius_of(fire_id: String) -> float:
	if not fires.has(fire_id):
		return 0.0
	var f: Dictionary = fires[fire_id]
	if not bool(f["alive"]):
		return 0.0
	return float(f["radius"])


## 指定诡火当前的亮度。熄灭为 0。
## 亮度 >= 诡物品级时，该品级的诡物无法进入光圈。
func brightness_of(fire_id: String) -> float:
	if not fires.has(fire_id):
		return 0.0
	var f: Dictionary = fires[fire_id]
	if not bool(f["alive"]):
		return 0.0
	return float(f["brightness"])


## 指定诡火当前的燃料量。
func fuel_of(fire_id: String) -> float:
	if not fires.has(fire_id):
		return 0.0
	var f: Dictionary = fires[fire_id]
	return float(f["fuel"])


## 指定诡火的容量。
func capacity_of(fire_id: String) -> float:
	if not fires.has(fire_id):
		return 0.0
	var f: Dictionary = fires[fire_id]
	return float(f["capacity"])


## 诡火是否还亮着。
func is_alive(fire_id: String) -> bool:
	if not fires.has(fire_id):
		return false
	var f: Dictionary = fires[fire_id]
	return bool(f["alive"])


## 诡火是否已损坏（熄灭即损坏）。
func is_damaged(fire_id: String) -> bool:
	if not fires.has(fire_id):
		return false
	return bool((fires[fire_id] as Dictionary)["damaged"])


## 熄灭原因：burnt_out / drained / pounced / drowned / bolted / manual / 空（未熄灭）。
func damage_reason_of(fire_id: String) -> String:
	if not fires.has(fire_id):
		return ""
	return str((fires[fire_id] as Dictionary)["extinguishReason"])


## 修复花费。
func repair_cost_of(fire_id: String) -> float:
	if not fires.has(fire_id):
		return 0.0
	return float((fires[fire_id] as Dictionary)["repairCost"])


## 所有诡火 id。
func fire_ids() -> Array[String]:
	var result: Array[String] = []
	for id: String in fires.keys():
		result.append(id)
	return result


## 诡火位置。
func pos_of(fire_id: String) -> Vector3:
	if not fires.has(fire_id):
		return Vector3.ZERO
	var f: Dictionary = fires[fire_id]
	var p: Vector3 = f["pos"]
	return p


## 诡火等级。
func level_of(fire_id: String) -> int:
	if not fires.has(fire_id):
		return 0
	var f: Dictionary = fires[fire_id]
	return int(f["level"])


## 升级诡火到指定等级。等级不高于当前则无变化。
func upgrade(fire_id: String, new_level: int) -> bool:
	if not fires.has(fire_id):
		return false
	var f: Dictionary = fires[fire_id]
	var cur := int(f["level"])
	if new_level <= cur:
		return false
	var stats := _stats_for(new_level)
	if stats.is_empty():
		return false
	f["level"] = new_level
	_apply_stats(f, stats, true)
	game.bus().call("emit", Events.BUILDING_UPGRADED, {"id": fire_id, "defId": DEF_ID, "level": new_level})
	game.bus().call("emit", Events.FIRE_RADIUS_CHANGED, {"fireId": fire_id, "radius": float(f["radius"])})
	return true


# ---------- 内部 ----------

## 统一熄灭入口：置损坏态、记原因、清光圈与亮度、发事件。
func _extinguish(f: Dictionary, id: String, reason: String) -> void:
	f["alive"] = false
	f["radius"] = 0.0
	f["brightness"] = 0.0
	f["damaged"] = true
	f["byPlayer"] = false
	f["extinguishReason"] = reason
	game.bus().call("emit", Events.FIRE_RADIUS_CHANGED, {"fireId": id, "radius": 0.0})
	game.bus().call("emit", Events.FIRE_EXTINGUISHED, {"fireId": id, "reason": reason})
	game.bus().call("emit", Events.FIRE_DAMAGED, {"fireId": id, "reason": reason})


func _on_building_placed(payload: Dictionary) -> void:
	if str(payload.get("defId", "")) != DEF_ID:
		return
	var id := str(payload.get("id", ""))
	if id.is_empty():
		return
	var level := int(payload.get("level", 1))
	var pos: Vector3 = payload.get("pos", Vector3.ZERO)
	_place(id, pos, level)


func _on_building_upgraded(payload: Dictionary) -> void:
	if str(payload.get("defId", "")) != DEF_ID:
		return
	var id := str(payload.get("id", ""))
	var level := int(payload.get("level", 1))
	# 自己发的升级事件不重复处理
	if fires.has(id) and int((fires[id] as Dictionary)["level"]) >= level:
		return
	upgrade(id, level)


func _on_building_removed(payload: Dictionary) -> void:
	var id := str(payload.get("id", ""))
	if not fires.has(id):
		return
	fires.erase(id)
	game.bus().call("emit", Events.FIRE_RADIUS_CHANGED, {"fireId": id, "radius": 0.0})


func _place(id: String, pos: Vector3, level: int) -> void:
	var stats := _stats_for(level)
	if stats.is_empty():
		push_error("诡火 %d 级数据缺失，无法放置 %s" % [level, id])
		return
	var f := {
		"pos": pos,
		"level": level,
		"fuel": 0.0,
		"capacity": 0.0,
		"burn": 0.0,
		"fullRadius": 0.0,
		"radius": 0.0,
		"alive": false,
		"radiusMul": 1.0,
		"brightness": 0.0,
		"damaged": false,
		"extinguishReason": "",
		"byPlayer": false,
		"repairCost": 0.0,
		"repairFuelRatio": 0.15,
	}
	fires[id] = f
	_apply_stats(f, stats, false)
	game.bus().call("emit", Events.FIRE_FUEL_CHANGED, {"fireId": id, "fuel": float(f["fuel"]), "capacity": float(f["capacity"])})
	game.bus().call("emit", Events.FIRE_RADIUS_CHANGED, {"fireId": id, "radius": float(f["radius"])})


## 应用某等级的属性。upgrade 时保留燃料比例。
func _apply_stats(f: Dictionary, stats: Dictionary, keep_ratio: bool) -> void:
	var old_capacity := float(f["capacity"])
	var old_fuel := float(f["fuel"])
	var capacity := float(stats.get("capacity", 30.0))
	var radius := float(stats.get("radius", 5.0)) * float(f["radiusMul"])
	# 词条倍率由 build 服务汇总；没有 build 服务时（单模块测试）保持原值
	var build: Object = game.call("service", Services.BUILD)
	if build != null:
		var mods: Dictionary = build.call("stat_modifiers", DEF_ID)
		capacity *= float(mods.get("capacityMul", 1.0))
		radius *= float(mods.get("radiusMul", 1.0))
	f["capacity"] = capacity
	f["burn"] = float(stats.get("burnPerSec", 0.2))
	f["repairCost"] = float(stats.get("repairCost", 3.0))
	f["repairFuelRatio"] = clampf(float(stats.get("repairFuelRatio", 0.15)), 0.0, 1.0)
	f["fullRadius"] = radius
	if keep_ratio and old_capacity > 0.0:
		# 升级后按原比例换算燃料，避免升级瞬间光圈跳变
		f["fuel"] = clampf(old_fuel / old_capacity, 0.0, 1.0) * capacity
	else:
		f["fuel"] = capacity
	# 损坏态不会因升级/加燃料而复活——只有 repair_fire 能修复（原著：熄灭即损坏）。
	# 主动熄火也一样：升级时别偷偷点亮诱饵，必须显式 relight。
	f["alive"] = float(f["fuel"]) > 0.0 and not bool(f["damaged"]) and not _is_quenched(f)
	if bool(f["damaged"]) or _is_quenched(f):
		f["radius"] = 0.0
		f["brightness"] = 0.0
	else:
		f["radius"] = radius * clampf(float(f["fuel"]) / capacity, 0.0, 1.0)
		_refresh_brightness(f)


## 亮度 = 该等级满亮度 × (亮度地板 + (1-地板) × 燃料比例)。
## 熄灭时归零。燃料越少亮度越低，挡不住的诡物会开始往圈里挤。
func _refresh_brightness(f: Dictionary) -> void:
	if not bool(f["alive"]):
		f["brightness"] = 0.0
		return
	var stats := _stats_for(int(f["level"]))
	var full := float(stats.get("brightness", float(int(f["level"]))))
	var capacity := maxf(float(f["capacity"]), 0.0001)
	var ratio := clampf(float(f["fuel"]) / capacity, 0.0, 1.0)
	f["brightness"] = full * (_brightness_floor + (1.0 - _brightness_floor) * ratio)


## 雨天烧得更快；没有天气模块时按 1 倍处理。
func _weather_burn_mul() -> float:
	var mul := 1.0
	var weather: Object = game.call("service", Services.WEATHER)
	if weather != null:
		mul = maxf(float(weather.call("burn_mul")), 0.01)
	# 站点倍率：凶地诡火消耗更快
	var sites: Object = game.call("service", Services.SITES)
	if sites != null:
		mul *= maxf(float(sites.call("modifier", "fuelBurnMul")), 0.1)
	return mul


func _stats_for(level: int) -> Dictionary:
	return game.data().call("building_stats", DEF_ID, level)
