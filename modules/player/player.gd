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
##   hp / max_hp / damage / is_dead / move_speed / get_asset_id / attack
##   charm / is_charmed / charm_left（诡王魅惑：移动方向反转）
##   add_bonus / bonus_of / drain_max_hp（修行与守夜人的寿命代价）
##
## 人物互动：建筑师肉体孱弱但能近战自卫——attack() 打贴身最近的诡物，
## 有冷却，伤害/范围/冷却都来自 data/config/player.json。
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

## 近战自卫：伤害 / 范围 / 冷却
var _attack_damage: float = 8.0
var _attack_range: float = 2.0
var _attack_cooldown: float = 0.8
var _attack_cd: float = 0.0

## 诡王魅惑：持续时间内朝目标的反方向走（完整版 Boss 技能）
var _charm_left: float = 0.0

## 修行永久加成：stat -> 累加值（moveSpeed / attackDamage / maxHp）
var bonuses: Dictionary = {}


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
	_attack_damage = maxf(float(cfg.get("attackDamage", 8.0)), 0.0)
	_attack_range = maxf(float(cfg.get("attackRange", 2.0)), 0.0)
	_attack_cooldown = maxf(float(cfg.get("attackCooldown", 0.8)), 0.0)
	_attack_cd = 0.0


func tick(dt: float) -> void:
	_attack_cd = maxf(_attack_cd - dt, 0.0)
	_charm_left = maxf(_charm_left - dt, 0.0)
	if not moving or dead:
		return
	# 地形互动：踩进肉虫诡自爆留下的绿粘液会减速（小说设定）
	var mul := 1.0
	var monsters: Object = game.call("service", Services.MONSTERS)
	if monsters != null:
		mul = maxf(float(monsters.call("slow_mul_at", pos)), 0.01)
	var remaining := speed * dt * mul
	while remaining > 0.0 and moving:
		var waypoint: Vector3 = target
		if not _path.is_empty():
			if _path_index >= _path.size():
				_clear_path()
				moving = false
				break
			waypoint = _path[_path_index]
		var to := Vector3(waypoint.x - pos.x, 0.0, waypoint.z - pos.z)
		# 魅惑：方向反转，且不会"走到"目标点——只能被推着远离
		var charmed := _charm_left > 0.0
		if charmed:
			to = -to
		var dist := to.length()
		if not charmed and dist <= remaining:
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
	return speed + bonus_of("moveSpeed")


## 修行吸收：给某项属性加永久值。stat 用稳定字符串，重复修行累加。
func add_bonus(stat: String, value: float) -> void:
	if value <= 0.0:
		return
	var before := float(bonuses.get(stat, 0.0))
	bonuses[stat] = before + value
	# 加 HP 上限时同步补血，否则新上限没有实际意义
	if stat == "maxHp":
		_hp = mini(_hp + value, max_hp())


## 直接设定某属性加成的绝对值（成长模块的派生层用）。
## 与 add_bonus 不同，负数也允许——洗点/疯狂扣属性时要把旧加成撤掉。
func set_bonus(stat: String, value: float) -> void:
	if value == 0.0:
		bonuses.erase(stat)
	else:
		bonuses[stat] = value
	_hp = mini(_hp, max_hp())


## 某属性的累计修行加成。
func bonus_of(stat: String) -> float:
	return float(bonuses.get(stat, 0.0))


## 守夜人"向后看"的寿命代价：永久扣 HP 上限，当前 HP 同步夹住。
func drain_max_hp(amount: float) -> bool:
	if dead or amount <= 0.0:
		return false
	_max_hp = maxf(1.0, _max_hp - amount)
	_hp = mini(_hp, max_hp())
	return true


## 诡王魅惑：让角色在 duration 秒内反向移动。重复施加取较长时间。
func charm(duration: float, _source: String = "boss") -> bool:
	if dead or duration <= 0.0:
		return false
	_charm_left = maxf(_charm_left, duration)
	return true


func is_charmed() -> bool:
	return _charm_left > 0.0


func charm_left() -> float:
	return _charm_left


func get_asset_id() -> String:
	return asset_id


# ---------- 生命服务 ----------

func hp() -> float:
	return _hp


func max_hp() -> float:
	return _max_hp + bonus_of("maxHp")


func is_dead() -> bool:
	return dead


## 受伤。死亡只发一次 player.died。source 是稳定字符串（如 "monster"）。
func damage(amount: float, source: String = "unknown") -> bool:
	if dead or amount <= 0.0:
		return false
	_hp = maxf(_hp - amount, 0.0)
	game.bus().call("emit", Events.PLAYER_HURT, {
		"hp": _hp, "maxHp": max_hp(), "amount": amount, "source": source,
	})
	if _hp <= 0.0:
		dead = true
		game.bus().call("emit", Events.PLAYER_DIED, {"reason": source})
	return true


## 近战攻击：打范围内最近的诡物。返回是否命中（冷却中/无目标返回 false）。
func attack() -> bool:
	var damage := _attack_damage + bonus_of("attackDamage")
	if dead or _attack_cd > 0.0 or damage <= 0.0:
		return false
	var monsters: Object = game.call("service", Services.MONSTERS)
	if monsters == null:
		return false
	var best := ""
	var best_dist := _attack_range
	for id: String in monsters.call("ids"):
		var target: Vector3 = monsters.call("pos_of", id)
		var d := Vector2(target.x - pos.x, target.z - pos.z).length()
		if d <= best_dist:
			best = id
			best_dist = d
	if best.is_empty():
		return false
	_attack_cd = _attack_cooldown
	monsters.call("damage", best, damage)
	return true


# ---------- 内部 ----------

func _clear_path() -> void:
	_path.clear()
	_path_index = 0
