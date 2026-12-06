class_name PlayerModule
extends Module
## 玩家角色模块：位置、移动、生命值。
##
## 有 nav 服务时沿寻路结果走，没有则直线走（兼容单模块测试）。
## 受伤只由本模块改 hp：诡物通过 player.damage() 施加伤害，
## 本模块发 player.hurt / player.died，失败结算监听 player.died。
##
## 对外能力（服务名见 core/services.gd）：
##   position / move_to / stop / is_moving / target_pos / is_safe / place
##   hp / max_hp / damage / is_dead / move_speed / get_asset_id
##
## 数值来自 data/config/player.json（speed / maxHp / assetId）。

var pos: Vector3 = Vector3.ZERO
var target: Vector3 = Vector3.ZERO
var moving: bool = false
var speed: float = 4.0
var asset_id: String = "player_survivor"

var _hp: float = 20.0
var _max_hp: float = 20.0
var dead: bool = false

var _path: Array[Vector3] = []
var _path_index: int = 0


func _init() -> void:
	module_name = Services.PLAYER


func setup(game: Object) -> void:
	super.setup(game)
	game.register_service(Services.PLAYER, self)
	var cfg: Dictionary = game.data().call("cfg", "player")
	speed = float(cfg.get("speed", 4.0))
	asset_id = str(cfg.get("assetId", "player_survivor"))
	_max_hp = float(cfg.get("maxHp", 20.0))
	_hp = _max_hp
	dead = false


func tick(dt: float) -> void:
	if not moving or dead:
		return
	var remaining := speed * dt
	while remaining > 0.0 and moving:
		var waypoint: Vector3 = target
		if not _path.is_empty():
			if _path_index >= _path.size():
				_clear_path()
				moving = false
				break
			waypoint = _path[_path_index]
		var to := Vector3(waypoint.x - pos.x, 0.0, waypoint.z - pos.z)
		var dist := to.length()
		if dist <= remaining:
			pos = Vector3(waypoint.x, pos.y, waypoint.z)
			remaining -= dist
			if _path.is_empty():
				moving = false
			else:
				_path_index += 1
				if _path_index >= _path.size():
					_clear_path()
					moving = false
		else:
			pos += to / dist * remaining
			remaining = 0.0


# ---------- 位置服务 ----------

func position() -> Vector3:
	return pos


## 设移动目标。有 nav 时走路径；不可达则原地不动。成功返回 true。
func move_to(p: Vector3) -> bool:
	if dead:
		return false
	target = Vector3(p.x, pos.y, p.z)
	var nav: Object = game.call("service", Services.NAV)
	if nav != null:
		var found: Array = nav.call("find_path", pos, target)
		_path.clear()
		for value: Variant in found:
			var wp: Vector3 = value
			_path.append(wp)
		_path_index = 0
		moving = not _path.is_empty()
		if not moving:
			target = pos
		return moving
	var to := Vector3(target.x - pos.x, 0.0, target.z - pos.z)
	moving = to.length() > 0.001
	return moving


func stop() -> void:
	moving = false
	target = pos
	_clear_path()


func is_moving() -> bool:
	return moving


func target_pos() -> Vector3:
	return target


## 直接摆到某处（开局/传送用）。会清掉移动状态。
func place(p: Vector3) -> void:
	pos = p
	target = p
	moving = false
	_clear_path()


## 是否在诡火光圈内。诡火服务不在时返回 false。
func is_safe() -> bool:
	var fire: Object = game.call("service", Services.FIRE)
	if fire == null:
		return false
	return bool(fire.call("is_safe", pos))


func move_speed() -> float:
	return speed


func get_asset_id() -> String:
	return asset_id


# ---------- 生命服务 ----------

func hp() -> float:
	return _hp


func max_hp() -> float:
	return _max_hp


func is_dead() -> bool:
	return dead


## 受伤。死亡只发一次 player.died。source 是稳定字符串（如 "monster"）。
func damage(amount: float, source: String = "unknown") -> bool:
	if dead or amount <= 0.0:
		return false
	_hp = maxf(_hp - amount, 0.0)
	game.bus().call("emit", Events.PLAYER_HURT, {
		"hp": _hp, "maxHp": _max_hp, "amount": amount, "source": source,
	})
	if _hp <= 0.0:
		dead = true
		game.bus().call("emit", Events.PLAYER_DIED, {"reason": source})
	return true


# ---------- 内部 ----------

func _clear_path() -> void:
	_path.clear()
	_path_index = 0
