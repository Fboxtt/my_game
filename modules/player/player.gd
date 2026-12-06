class_name PlayerModule
extends Module
## 玩家角色模块：位置与移动。
##
## 只管"人在哪、往哪走"。不做寻路（直线移动），不碰节点。
## 表现由 render/ 每帧读 `position()` 画出来。
##
## 对外能力（服务名见 core/services.gd）：
##   - position() -> Vector3        当前位置
##   - move_to(target) -> bool      设移动目标
##   - stop()                       停下
##   - is_moving() -> bool          是否在走
##   - target_pos() -> Vector3      当前移动目标
##   - is_safe() -> bool            是否在诡火光圈内（取用 fire 服务）
##   - place(pos)                   直接摆位（开局用，不算移动）
##
## 不发事件：位置是高频状态，渲染层每帧读即可，不走事件总线。
##
## 数值来自 `data/config/player.json`（speed / assetId）。

## 当前位置
var pos: Vector3 = Vector3.ZERO
## 移动目标
var target: Vector3 = Vector3.ZERO
## 是否正在移动
var moving: bool = false
## 移动速度（米/秒）
var speed: float = 4.0
## 角色资产 ID（渲染层用）
var asset_id: String = "player_survivor"


func _init() -> void:
	module_name = Services.PLAYER


func setup(game: Object) -> void:
	super.setup(game)
	game.register_service(Services.PLAYER, self)
	var cfg: Dictionary = game.data().call("cfg", "player")
	speed = float(cfg.get("speed", 4.0))
	asset_id = str(cfg.get("assetId", "player_survivor"))


func tick(dt: float) -> void:
	if not moving:
		return
	# 只在水平面移动：角色贴地
	var to := Vector3(target.x - pos.x, 0.0, target.z - pos.z)
	var dist := to.length()
	var step := speed * dt
	if dist <= step:
		# 到了（含"一步跨到"的情况，避免停在目标前面一点）
		pos = Vector3(target.x, pos.y, target.z)
		moving = false
		return
	pos += to / dist * step


# ---------- 对外服务 ----------

## 当前位置。
func position() -> Vector3:
	return pos


## 设移动目标。已经在该点则不算移动。成功返回 true。
func move_to(p: Vector3) -> bool:
	target = Vector3(p.x, pos.y, p.z)
	var to := Vector3(target.x - pos.x, 0.0, target.z - pos.z)
	moving = to.length() > 0.001
	return moving


## 立刻停下。
func stop() -> void:
	moving = false
	target = pos


## 是否正在移动。
func is_moving() -> bool:
	return moving


## 当前移动目标。
func target_pos() -> Vector3:
	return target


## 直接摆到某处（开局/传送用）。会清掉移动状态。
func place(p: Vector3) -> void:
	pos = p
	target = p
	moving = false


## 是否在诡火光圈内。诡火服务不在时返回 false。
func is_safe() -> bool:
	var fire: Object = game.call("service", Services.FIRE)
	if fire == null:
		return false
	return bool(fire.call("is_safe", pos))


## 移动速度。
func move_speed() -> float:
	return speed


## 角色资产 ID。
func get_asset_id() -> String:
	return asset_id
