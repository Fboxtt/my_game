class_name VisionModule
extends Module
## 迷雾与视野：双燃料分离、照明范围、遮罩、浓雾与理智缩视野。
##
## 设计依据 docs/FOG_AND_VISION.md WP-05（F-01~F-12）：
##   - 硬规则：木材管"照明"，诡晶管"驱邪/安全圈"，两者不能互相替代
##   - 木材烧完 → 看不见，但诡物仍在被诡火烧（安全但盲）
##   - 诡晶烧完 → 光圈没了，诡物进圈（危险），但木材照明还在（看得见）
##   - 遮罩用贴地网格参数表达，表现层据此画黑幕，不用全屏后期
##
## 对外服务：Services.VISION
##   wood_fuel() / add_wood(amount) / light_radius() / vision_range()
##   visible_at(pos) / fog_density() / masks() / add_mask(id,center,radius,duration)
##   has_night_vision() / set_eye_equipped(bool)
##
## 订阅事件：weather.changed（浓雾）、sanity.threshold（缩视野）、class.changed（夜行者）、
##           item.equipped/unequipped（诡眼）、fire.extinguished（诡晶灭不影响照明）

const BAND_CLEAR := "clear"
const BAND_RAIN := "rain"

var _cfg: Dictionary = {}
var _wood: float = 0.0
var _wood_capacity: float = 20.0
var _eye_equipped: bool = false
var _night_class: bool = false
var _san_band: String = "清醒"
var _weather: String = BAND_CLEAR
var _masks: Array[Dictionary] = []
var _entity_masks: Dictionary = {}


func _init() -> void:
	module_name = Services.VISION


func setup(game_obj: Object) -> void:
	super.setup(game_obj)
	game.register_service(Services.VISION, self)
	_cfg = game.data().call("cfg", "vision")
	_wood_capacity = maxf(float(_cfg.get("woodCapacity", 20.0)), 1.0)
	_wood = _wood_capacity
	_masks.clear()
	_entity_masks.clear()
	var bus: Node = game.bus()
	bus.call("on", Events.WEATHER_CHANGED, _on_weather_changed)
	bus.call("on", Events.SANITY_THRESHOLD, _on_sanity_threshold)
	bus.call("on", Events.CLASS_CHANGED, _on_class_changed)
	bus.call("on", Events.ITEM_EQUIPPED, _on_item_equipped)
	bus.call("on", Events.ITEM_UNEQUIPPED, _on_item_unequipped)


func tick(dt: float) -> void:
	# 木材照明随时间消耗；烧完只是看不见，不影响诡火安全圈
	if _wood > 0.0:
		var burn := maxf(float((_cfg.get("woodLight", {}) as Dictionary).get("burnPerSec", 0.08)), 0.0)
		_wood = maxf(_wood - burn * dt, 0.0)
	# 临时遮罩倒计时
	for i: int in range(_masks.size() - 1, -1, -1):
		var mask: Dictionary = _masks[i]
		mask["left"] = float(mask.get("left", 0.0)) - dt
		if float(mask["left"]) <= 0.0:
			_masks.remove_at(i)
			game.bus().call("emit", Events.VISION_MASK_REMOVED, {"id": str(mask.get("id", ""))})


# ---------- 对外能力 ----------

## 木材燃料量（只决定照明，不决定诡火安全）。
func wood_fuel() -> float:
	return _wood


func wood_capacity() -> float:
	return _wood_capacity


## 加木材。返回实际加入量。
func add_wood(amount: float) -> float:
	if amount <= 0.0:
		return 0.0
	var before := _wood
	_wood = minf(_wood + amount, _wood_capacity)
	return _wood - before


## 木材照明半径：燃料越多照得越远，烧完为 0（但诡火安全圈仍在）。
func light_radius() -> float:
	var base := maxf(float((_cfg.get("woodLight", {}) as Dictionary).get("range", 10.0)), 0.0)
	if _wood <= 0.0:
		return 0.0
	return base * clampf(_wood / _wood_capacity, 0.0, 1.0)


## 玩家可见距离：照明半径 + 诡眼/夜行者加成，再乘理智系数与 per 属性。
func vision_range() -> float:
	var range := light_radius()
	if _eye_equipped:
		range = maxf(range, float((_cfg.get("eyeLight", {}) as Dictionary).get("range", 10.0)))
	if _night_class:
		range = maxf(range, float(_cfg.get("nightClassVision", 12.0)))
	var sanity: Dictionary = _cfg.get("sanityVision", {})
	range *= clampf(float(sanity.get(_san_band, 1.0)), 0.0, 1.0)
	# growth 的 vision 派生值是绝对感知距离（默认 10 米），取较大者而非乘倍率
	var growth: Object = game.call("service", Services.GROWTH)
	if growth != null and growth.has_method("derived_of"):
		var perception := float(growth.call("derived_of", "player", "vision"))
		if perception > 0.0:
			range = maxf(range, perception * clampf(float(sanity.get(_san_band, 1.0)), 0.0, 1.0))
	return range


## 某位置是否在照明范围内（可见）。
func visible_at(pos: Vector3) -> bool:
	var player: Object = game.call("service", Services.PLAYER)
	if player == null:
		return false
	var d := Vector2(pos.x - float(player.call("position").x), pos.z - float(player.call("position").z)).length()
	return d <= vision_range()


## 当前雾浓度（表现层据此调 fog_density）。
func fog_density() -> float:
	var fog: Dictionary = _cfg.get("fog", {})
	var density := float(fog.get(_weather, fog.get("clear", 0.012)))
	# 临时遮罩（血雾）叠加，最多不超过 extreme
	for mask: Dictionary in _masks:
		density = maxf(density, float(mask.get("density", float(fog.get("dense", 0.05)))))
	return minf(density, float(fog.get("extreme", 0.08)))


func masks() -> Array[Dictionary]:
	return _masks.duplicate()


## 添加临时视野遮罩（血雾等）。返回是否添加成功。
func add_mask(id: String, center: Vector3, radius: float, duration: float) -> bool:
	if id.is_empty() or _masks.size() >= int(_cfg.get("maxMasks", 8)):
		return false
	_entity_masks[id] = true
	_masks.append({
		"id": id, "center": center, "radius": radius,
		"left": maxf(duration, 0.0),
		"density": float((_cfg.get("fog", {}) as Dictionary).get("dense", 0.05)),
	})
	game.bus().call("emit", Events.VISION_MASK_ADDED, {
		"id": id, "center": center, "radius": radius, "duration": duration,
	})
	return true


func has_night_vision() -> bool:
	return _eye_equipped or _night_class


func set_eye_equipped(on: bool) -> void:
	_eye_equipped = on


func weather() -> String:
	return _weather


func sanity_band() -> String:
	return _san_band


# ---------- 内部 ----------

func _on_weather_changed(payload: Dictionary) -> void:
	var kind := str(payload.get("kind", "clear"))
	_weather = kind if ["clear", "rain"].has(kind) else BAND_CLEAR


func _on_sanity_threshold(payload: Dictionary) -> void:
	_san_band = str(payload.get("band", "清醒"))


func _on_class_changed(payload: Dictionary) -> void:
	var role := str(payload.get("class", payload.get("role", "")))
	_night_class = role == "night_walker" or role == "夜行者"


func _on_item_equipped(payload: Dictionary) -> void:
	if str(payload.get("itemId", "")) == "item_eye":
		_eye_equipped = true


func _on_item_unequipped(payload: Dictionary) -> void:
	if str(payload.get("itemId", "")) == "item_eye":
		_eye_equipped = false
