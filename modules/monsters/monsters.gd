class_name MonstersModule
extends Module
## 诡物模块：生成、趋光/追人移动、光圈灼烧、攻击诡火与玩家、死亡结算、天亮撤退。
##
## 核心规则（来自原著）：诡物怕光。夜里诡物从圈外扑向诡火，
## 但光够亮就进不去——诡火亮度 >= 诡物品级时，诡物被挡在光圈外；
## 亮度不足时才能进圈，进圈会被灼烧，贴近诡火就抽燃料。
## 圈外的玩家会被追击；玩家所在光圈亮度够挡住该品级才免疫。
##
## 对外能力（服务名见 core/services.gd）：
##   spawn / count / ids / pos_of / kind_of / hp_of / state_of / tier_of /
##   repelled_count / damage / clear / slime_zones / slow_mul_at / lure_left /
##   light_suppress_of / attack_mul_of / move_mul_of / attack_interval_of /
##   tags_of / has_tag / element_of / damage_with / activity_ok / phase_of /
##   attrs_of / sanity_of（WP-19 属性接线）
##
## 特殊行为（数据驱动，来自原著）：
##   - 肉虫诡死亡自爆：范围伤害玩家 + 留下绿粘液减速区（地形互动）
##   - 伪人鬼存活一段时间后繁殖：分裂出小怪（子代不再繁殖，防无限）
##   - 玩家主动熄火后，诡物在一段时间内聚向旧火位置（诱敌集火）
##   - 诡火压制：光圈内按亮度/品级降低怪的攻击、移速、攻频；熄火只解除压制，
##     不会立刻杀死怪（压制是削弱，不是秒杀）
##
## 状态：walk / attack / chase / hit / repelled（被亮度挡在圈外）/ lured（被诱向旧火点）/
##       windup（冲锋蓄力）/ charge（冲锋）/ root（被缠绕）
##
## 行为标签（data/monsters/*.json 的 tags）真正驱动行为：
##   charger 冲建筑、ranged 远程不进圈、armored 灼烧减半、dual_form 双形态、
##   root 缠绕定身、diurnal 只在白昼、swarm 成群、splitter 死亡分裂、
##   boss 阶段、multi_attack 多目标、vision_block 遮视野、migration 迁移摧毁建筑。
##
## 发出事件：monster.spawned / monster.killed / monster.removed
## 订阅事件：phase.changed（天亮撤退）、fire.extinguished（reason=manual 时诱敌）
##
## 数值来自 data/config/combat.json 与 data/monsters/*.json（hp/speed/guishi/attack/altitude）。
## 有 nav 服务时地面诡物沿路径走，飞行诡物直线飞；没有 nav 服务时全部直线走。

const STATE_WALK := "walk"
const STATE_ATTACK := "attack"
const STATE_CHASE := "chase"
const STATE_HIT := "hit"
const STATE_REPELLED := "repelled"
const STATE_LURED := "lured"

var monsters: Dictionary = {}
var _next_id: int = 1
var _light_burn: float = 6.0
var _attack_range: float = 1.5
var _fire_drain: float = 0.5
var _chase_radius: float = 8.0
var _player_range: float = 1.5
## 被挡在光圈外时停在圈边多远处，避免贴着边界抖动
var _repel_standoff: float = 0.35
## 扑火：高阶怪贴火时累积进度，满阈值把火扑灭（P1 敌对熄灭）
var _pounce_tier: float = 2.0
var _pounce_rate: float = 0.6
var _pounce_decay: float = 0.35
var _pounce_resist: Array = [0.0, 2.0, 4.0, 6.0]
## fire_id -> 当前扑火进度
var pounce_progress: Dictionary = {}
## 绿粘液减速区：[{"pos": Vector3, "radius": float, "mul": float, "left": float}]
var _slime_zones: Array = []
## 玩家主动熄火后的诱敌点：诡物暂时聚向旧火位置，方便地刺/箭塔集火
var _lure_pos: Vector3 = Vector3.ZERO
var _lure_left: float = 0.0
var _lure_duration: float = 12.0
var _lure_radius: float = 2.5
## 诡光压制：亮度/品级越高，怪在圈内的攻击、移速、攻频越低。
var _attack_interval: float = 1.0
var _suppress_attack_mul: float = 0.5
var _suppress_speed_mul: float = 0.6
var _suppress_interval_mul: float = 2.0


func _init() -> void:
	module_name = Services.MONSTERS


func setup(game: Object) -> void:
	super.setup(game)
	game.register_service(Services.MONSTERS, self)
	var combat: Dictionary = game.data().call("cfg", "combat")
	_light_burn = float(combat.get("lightBurnPerSec", 6.0))
	_attack_range = float(combat.get("attackRange", 1.5))
	_fire_drain = float(combat.get("fireDrainPerSec", 0.5))
	_chase_radius = float(combat.get("chaseRadius", 8.0))
	_player_range = float(combat.get("playerAttackRange", _attack_range))
	_repel_standoff = maxf(float(combat.get("repelStandOff", 0.35)), 0.0)
	_pounce_tier = float(combat.get("pounceTier", 2.0))
	_pounce_rate = maxf(float(combat.get("pounceRatePerSec", 0.6)), 0.0)
	_pounce_decay = maxf(float(combat.get("pounceDecayPerSec", 0.35)), 0.0)
	var resist: Variant = combat.get("pounceResistByLevel", [])
	if resist is Array and not (resist as Array).is_empty():
		_pounce_resist = resist as Array
	_lure_duration = maxf(float(combat.get("lureDuration", 12.0)), 0.0)
	_lure_radius = maxf(float(combat.get("lureRadius", 2.5)), 0.0)
	_attack_interval = maxf(float(combat.get("attackInterval", 1.0)), 0.01)
	_suppress_attack_mul = clampf(float(combat.get("lightSuppressAttackMul", 0.5)), 0.0, 1.0)
	_suppress_speed_mul = clampf(float(combat.get("lightSuppressSpeedMul", 0.6)), 0.0, 1.0)
	_suppress_interval_mul = maxf(float(combat.get("lightSuppressIntervalMul", 2.0)), 1.0)
	game.bus().call("on", Events.PHASE_CHANGED, _on_phase_changed)
	game.bus().call("on", Events.FIRE_EXTINGUISHED, _on_fire_extinguished)


func tick(dt: float) -> void:
	# 诱敌点在时间内有效，过期后诡物恢复趋光
	if _lure_left > 0.0:
		_lure_left = maxf(_lure_left - dt, 0.0)
	# 绿粘液区随时间衰减，过期移除
	for i: int in range(_slime_zones.size() - 1, -1, -1):
		var zone: Dictionary = _slime_zones[i]
		zone["left"] = float(zone["left"]) - dt
		if float(zone["left"]) <= 0.0:
			_slime_zones.remove_at(i)

	# 扑火进度随时间衰减：没有高阶怪持续贴火就慢慢恢复，避免低级怪磨灭高级火
	for fid: String in pounce_progress.keys():
		var left := float(pounce_progress[fid]) - _pounce_decay * dt
		if left <= 0.0:
			pounce_progress.erase(fid)
		else:
			pounce_progress[fid] = left
	if monsters.is_empty():
		return
	var fire: Object = game.call("service", Services.FIRE)
	var player: Object = game.call("service", Services.PLAYER)
	var weather: Object = game.call("service", Services.WEATHER)
	var speed_mul := 1.0
	var wind := Vector2.ZERO
	if weather != null:
		speed_mul = maxf(float(weather.call("speed_mul")), 0.01)
		wind = weather.call("wind")
	var ids: Array = monsters.keys()
	var pending_breeds: Array = []
	for id: String in ids:
		if not monsters.has(id):
			continue
		var m: Dictionary = monsters[id]
		var pos: Vector3 = m["pos"]
		var tier := float(m["tier"])

		# WP-02 标签行为：这些分支优先于原有趋光/追人逻辑，且只在配了对应标签/参数时生效。
		if _tick_tagged(id, m, dt):
			continue

		# 攻击冷却每步递减；被光压制时重置得更慢，表现为攻频下降
		m["attackTimer"] = maxf(float(m.get("attackTimer", 0.0)) - dt, 0.0)
		# 光压制强度：0 = 没进光圈/火已灭，1 = 亮度完全压住该品级。
		# 只削弱，不直接掉血；火灭了压制立刻消失，怪不会因此死亡。
		var suppress := _light_suppression(fire, pos, tier)
		m["suppress"] = suppress
		var light_speed_mul := lerpf(1.0, _suppress_speed_mul, suppress)

		# 0b) 伪人鬼繁殖：存活够久分裂小怪，子代不再繁殖（防无限增殖）
		if bool(m.get("canBreed", false)):
			m["age"] = float(m.get("age", 0.0)) + dt
			if float(m["age"]) >= float(m.get("breedTime", 0.0)):
				m["canBreed"] = false
				pending_breeds.append({
					"kind": str(m.get("breedKind", "")),
					"pos": pos,
					"count": int(m.get("breedCount", 1)),
				})

		# 0) 雨天飞行诡物被风吹偏（地面诡物不受影响）
		if weather != null and bool(m["flying"]) and wind != Vector2.ZERO:
			pos.x += wind.x * dt * 0.5
			pos.z += wind.y * dt * 0.5
			m["pos"] = pos

		# 1) 亮度威慑：站在亮度 >= 自己品级的光圈里是不允许的；
		#    若火刚升级/刚补满燃料，把已经闯进来的诡物推到圈外。
		if _repelled_by(fire, pos, tier):
			var blocker := _blocking_fire(fire, pos, tier)
			if not blocker.is_empty():
				var center: Vector3 = fire.call("pos_of", blocker)
				var radius := _radius_of(fire, blocker)
				var d := _flat_distance(pos, center)
				if d < radius:
					_step_away(m, center, radius - d + _repel_standoff)
			m["state"] = STATE_REPELLED
			continue

		# 2) 光圈灼烧：只有亮度低于自己品级的光圈才烧得到
		if fire != null and _weak_light_at(fire, pos, tier):
			m["hp"] = float(m["hp"]) - _light_burn * dt
			if float(m["hp"]) <= 0.0:
				_kill(id, m)
				continue

		# 3) 圈外遇玩家：追击/攻击。玩家所在光圈够亮挡住该品级才免疫
		if player != null and not bool(player.call("is_dead")) \
				and not _player_protected(player, tier, fire):
			var ppos: Vector3 = player.call("position")
			var pdist := _flat_distance(pos, ppos)
			if pdist <= _chase_radius:
				if pdist <= _player_range:
					m["state"] = STATE_HIT
					# 离散攻击 + 冷却：被光压制时单次伤害更低、间隔更长。
					# 用 1e-4  epsilon 吸收连续 0.1 递减的浮点残差。
					if float(m["attackTimer"]) <= 0.0001:
						var hit_damage := float(m["attack"]) * lerpf(1.0, _suppress_attack_mul, suppress)
						player.call("damage", hit_damage, "monster")
						m["attackTimer"] = _attack_interval * lerpf(1.0, _suppress_interval_mul, suppress)
				else:
					m["state"] = STATE_CHASE
					_step_toward(m, ppos, float(m["speed"]) * dt * speed_mul * light_speed_mul)
				continue

		# 3.5) 玩家主动熄火诱敌：在诱敌有效期内，诡物优先聚向旧火位置。
		#      已经追玩家的怪仍先追玩家（上面的分支会 continue），
		#      光圈灼烧也照常生效——诱来的怪一样会被防线打死。
		if _lure_left > 0.0:
			var lure_dist := _flat_distance(pos, _lure_pos)
			m["state"] = STATE_LURED
			if lure_dist > _lure_radius:
				_step_toward(m, _lure_pos, float(m["speed"]) * dt * speed_mul * light_speed_mul)
			continue

		if fire == null:
			continue

		# 4) 找最近且还亮着的诡火
		var target_id := _nearest_alive_fire(fire, pos)
		m["targetFire"] = target_id
		if target_id.is_empty():
			m["state"] = STATE_WALK
			continue

		var center: Vector3 = fire.call("pos_of", target_id)
		var dist := _flat_distance(pos, center)
		var radius := _radius_of(fire, target_id)
		var bright := _brightness_of(fire, target_id)
		var boundary := radius + _repel_standoff

		# 5) 亮度够：停在光圈外，进不去也抽不到燃料
		if radius > 0.0 and bright >= tier and dist <= boundary:
			if dist < radius:
				_step_away(m, center, radius - dist + _repel_standoff)
			m["state"] = STATE_REPELLED
			continue

		# 6) 贴上了：抽燃料（只有亮度不足时才可能走到这一步）
		if dist <= _attack_range:
			m["state"] = STATE_ATTACK
			# 攻频/伤害一起被光压低：连续抽燃料的速率也按这个倍率缩
			var rate := _attack_rate_mul(suppress)
			fire.call("drain_fuel", target_id, _fire_drain * dt * rate)
			# 高阶怪额外累积扑火值：满阈值直接扑灭（P1）
			if tier >= _pounce_tier:
				_accumulate_pounce(fire, target_id, dt * rate)
			continue

		# 7) 没贴上：趋光移动。被挡时最多走到边界，别越过再被推来推去
		var step := float(m["speed"]) * dt * speed_mul * light_speed_mul
		if radius > 0.0 and bright >= tier:
			step = minf(step, maxf(dist - boundary, 0.0))
		if step <= 0.0:
			m["state"] = STATE_REPELLED
			continue
		m["state"] = STATE_WALK
		_step_toward(m, center, step)

	# 繁殖延后到遍历结束，避免在迭代 monsters 时改字典
	for req: Dictionary in pending_breeds:
		var kind := str(req.get("kind", ""))
		if kind.is_empty():
			continue
		for n: int in range(int(req.get("count", 1))):
			var offset := Vector3(float(n) * 0.8 - 0.4, 0.0, 0.0)
			spawn(kind, (req["pos"] as Vector3) + offset)


# ---------- 对外服务 ----------

## 生成一只诡物。kind 不存在返回 ""。pos 的 y 会被换成该种类的飞行高度。
func spawn(kind: String, pos: Vector3) -> String:
	var def: Dictionary = game.data().call("monster", kind)
	if def.is_empty():
		return ""
	var id := "m%d" % _next_id
	_next_id += 1
	var hp := float(def.get("hp", 10.0))
	# M-16 tierBase：只有 attrs 全 0（或没配）时才保持 JSON 原值，旧怪数值不变。
	# 配了 attrs 的怪按 vit 加成 HP、str 加成攻击、agi 加成移速。
	var attrs: Dictionary = def.get("attrs", {})
	var vit := float(attrs.get("vit", 0.0))
	var str_attr := float(attrs.get("str", 0.0))
	var agi := float(attrs.get("agi", 0.0))
	var base_hp := hp * (1.0 + vit / 100.0)
	var base_attack := float(def.get("attack", 1.0)) * (1.0 + str_attr / 100.0)
	var base_speed := float(def.get("speed", 2.0)) * (1.0 + agi / 100.0)
	var start := Vector3(pos.x, float(def.get("altitude", 0.0)), pos.z)
	var tags: Array = def.get("tags", [])
	monsters[id] = {
		"id": id,
		"kind": kind,
		"pos": start,
		"hp": base_hp,
		"maxHp": base_hp,
		"speed": base_speed,
		"attack": base_attack,
		## 品级：1 低级、2 中级、3 高阶。诡火亮度 >= 品级就进不了光圈
		"tier": float(def.get("tier", 1.0)),
		"flying": bool(def.get("flying", false)) or float(def.get("altitude", 0.0)) > 0.0,
		"state": STATE_WALK,
		"targetFire": "",
		## 诡火压制状态（tick 更新）：0~1；attackTimer 是离散攻击冷却
		"suppress": 0.0,
		"attackTimer": 0.0,
		"path": [],
		"pathIndex": 0,
		"pathKey": "",
		## 繁殖：只有定义里配了 breedTime 的怪才会分裂，子代由 spawn 生成但不带此字段
		"canBreed": float(def.get("breedTime", 0.0)) > 0.0,
		"age": 0.0,
		"breedTime": float(def.get("breedTime", 0.0)),
		"breedKind": str(def.get("breedKind", "")),
		"breedCount": int(def.get("breedCount", 1)),
		## WP-02：行为标签与机制参数（都是可选字段，旧怪读不到就走默认行为）
		"tags": tags.duplicate(),
		"element": str(def.get("element", "")),
		"resist": (def.get("resist", {}) as Dictionary).duplicate(),
		"weakness": (def.get("weakness", {}) as Dictionary).duplicate(),
		"burnMul": clampf(float(def.get("burnMul", 1.0)), 0.0, 1.0),
		"xml_charge": (def.get("charge", {}) as Dictionary).duplicate(),
		"xml_ranged": (def.get("ranged", {}) as Dictionary).duplicate(),
		"xml_split": (def.get("split", {}) as Dictionary).duplicate(),
		"xml_dual": (def.get("dualForm", {}) as Dictionary).duplicate(),
		"xml_root": (def.get("root", {}) as Dictionary).duplicate(),
		"xml_boss": (def.get("boss", {}) as Dictionary).duplicate(),
		"xml_activity": (def.get("activity", {}) as Dictionary).duplicate(),
		"xml_vision": (def.get("visionBlock", {}) as Dictionary).duplicate(),
		"xml_migration": (def.get("migration", {}) as Dictionary).duplicate(),
		"form": "black",
		"formTimer": 0.0,
		"chargeTimer": 0.0,
		"chargeCooldown": 0.0,
		"rootTimer": 0.0,
		"rangedTimer": 0.0,
		"bossPhase": 1,
		"migrationIndex": 0,
	}
	game.bus().call("emit", Events.MONSTER_SPAWNED, {"id": id, "kind": kind, "pos": start})
	return id


func count() -> int:
	return monsters.size()


func ids() -> Array[String]:
	var result: Array[String] = []
	for id: String in monsters.keys():
		result.append(id)
	return result


func pos_of(id: String) -> Vector3:
	if not monsters.has(id):
		return Vector3.ZERO
	var p: Vector3 = (monsters[id] as Dictionary)["pos"]
	return p


func kind_of(id: String) -> String:
	if not monsters.has(id):
		return ""
	return str((monsters[id] as Dictionary)["kind"])


## 状态：walk / attack / chase / hit / repelled。不存在返回空。
func state_of(id: String) -> String:
	if not monsters.has(id):
		return ""
	return str((monsters[id] as Dictionary)["state"])


func hp_of(id: String) -> float:
	if not monsters.has(id):
		return 0.0
	return float((monsters[id] as Dictionary)["hp"])


## 诡物品级（1 低级 / 2 中级 / 3 高阶）。
func tier_of(id: String) -> float:
	if not monsters.has(id):
		return 0.0
	return float((monsters[id] as Dictionary)["tier"])


## 当前被亮度挡在光圈外的诡物数量（HUD 用）。
func repelled_count() -> int:
	var n := 0
	for id: String in monsters.keys():
		if str((monsters[id] as Dictionary)["state"]) == STATE_REPELLED:
			n += 1
	return n


## 当前所有绿粘液减速区（只读副本）。
func slime_zones() -> Array:
	return _slime_zones.duplicate()


## 诱敌剩余时间（秒），0 表示没有诱敌点。HUD 用。
func lure_left() -> float:
	return _lure_left


## 当前诱敌点（玩家主动熄灭的旧火位置）。
func lure_pos() -> Vector3:
	return _lure_pos


## 当前受诡火压制强度（0~1）。熄火或离开光圈后归 0，怪不会因此死亡。
func light_suppress_of(id: String) -> float:
	if not monsters.has(id):
		return 0.0
	return clampf(float((monsters[id] as Dictionary).get("suppress", 0.0)), 0.0, 1.0)


## 当前攻击伤害倍率（1 = 未压制）。
func attack_mul_of(id: String) -> float:
	return lerpf(1.0, _suppress_attack_mul, light_suppress_of(id))


## 当前移动速度倍率（1 = 未压制）。
func move_mul_of(id: String) -> float:
	return lerpf(1.0, _suppress_speed_mul, light_suppress_of(id))


## 当前攻击间隔（秒）；越大表示攻击频率越低。
func attack_interval_of(id: String) -> float:
	return _attack_interval * lerpf(1.0, _suppress_interval_mul, light_suppress_of(id))


## WP-02：行为标签（只读副本）。没有标签的旧怪返回空数组。
func tags_of(id: String) -> Array:
	if not monsters.has(id):
		return []
	return (monsters[id] as Dictionary).get("tags", []).duplicate()


## 是否有某行为标签。
func has_tag(id: String, tag: String) -> bool:
	return tags_of(id).has(tag)


## 诡物元素属性。
func element_of(id: String) -> String:
	if not monsters.has(id):
		return ""
	return str((monsters[id] as Dictionary).get("element", ""))


## 当前形态（dual_form 诡物：black / white），其他诡物为空。
func phase_of(id: String) -> String:
	if not monsters.has(id):
		return ""
	return str((monsters[id] as Dictionary).get("form", ""))


## 该诡物在指定时段是否可以活动。activity 未配置时任何时段都出现。
func activity_ok(id: String, period: String) -> bool:
	if not monsters.has(id):
		return false
	var a: Dictionary = (monsters[id] as Dictionary).get("xml_activity", {})
	var want := str(a.get("period", "any"))
	return want == "any" or want.is_empty() or want == period


## 带元素的伤害：power 服务在场时按元素亲和/抗性结算；不在时按原值。
## 双形态按"黑吃物理、白吃灼烧"过滤；armored 灼烧减半。
func damage_with(id: String, amount: float, element: String) -> bool:
	if not monsters.has(id) or amount <= 0.0:
		return false
	var m: Dictionary = monsters[id]
	if str(m.get("element", "")) == "dark" and not str(m.get("form", "")).is_empty():
		if str(m.get("form", "")) == "white" and element == "physical":
			return false
		if str(m.get("form", "")) == "black" and element == "fire":
			return false
	var value := amount
	# 灼烧专属减伤（巨鳖等 burnMul）：已有机制保留，避免与 resist.fire 双重减免
	if element == "fire":
		value *= clampf(float(m.get("burnMul", 1.0)), 0.0, 1.0)
	# WP-19 TA-04：弱点加伤 / 抗性减伤，来自怪物自身 def（不经过 power 的全局抗性表）
	var weakness: Dictionary = m.get("weakness", {})
	if weakness.has(element):
		value *= 1.0 + clampf(float(weakness[element]), 0.0, 1.0)
	var resist: Dictionary = m.get("resist", {})
	if resist.has(element) and element != "fire":
		# fire 已由 burnMul 表达时不再减一次；其他元素走 resist
		value *= 1.0 - clampf(float(resist[element]), 0.0, 1.0)
	# WP-19：元素反应附着走 power.apply 的正确签名 apply(who, target, element, base)。
	# who=攻击者 player，target=怪物实例 id；power 内部 damage_of 用玩家亲和 × 目标抗性，
	# 怪物抗性未在 power 注册（默认 0），所以不会改变上面的弱点/抗性计算。
	var power_svc: Object = game.call("service", Services.POWER)
	if power_svc != null and power_svc.has_method("apply"):
		var result: Dictionary = power_svc.call("apply", "player", id, element, value)
		value = float(result.get("damage", value))
	return damage(id, value)


## 某位置受到的粘液减速倍率（1.0 = 正常；多个粘液区取最慢的）。
func slow_mul_at(pos: Vector3) -> float:
	var mul := 1.0
	for zone: Dictionary in _slime_zones:
		var center: Vector3 = zone["pos"]
		var radius := float(zone["radius"])
		if Vector2(pos.x - center.x, pos.z - center.z).length() <= radius:
			mul = minf(mul, float(zone["mul"]))
	return mul


## WP-19 TA-02：怪物属性快照（attrs + 派生），UI 图鉴与调试用。
func attrs_of(id: String) -> Dictionary:
	if not monsters.has(id):
		return {}
	var m: Dictionary = monsters[id]
	var def: Dictionary = game.data().call("monster", str(m.get("kind", "")))
	return (def.get("attrs", {}) as Dictionary).duplicate()


## WP-19 TA-06/07：怪物理智。普通怪固定 0（免疫精神攻击与魅惑）；
## 带 deceptive 标签的伪人鬼模拟正常理智（识破伪装玩法的依据）。
func sanity_of(id: String) -> float:
	if not monsters.has(id):
		return 0.0
	var m: Dictionary = monsters[id]
	var tags: Array = m.get("tags", [])
	if tags.has("deceptive"):
		return 100.0
	return 0.0


## 造成伤害。死亡时只发一次 monster.killed，供箭塔/地刺调用。
func damage(id: String, amount: float) -> bool:
	if not monsters.has(id) or amount <= 0.0:
		return false
	var m: Dictionary = monsters[id]
	m["hp"] = float(m["hp"]) - amount
	if float(m["hp"]) <= 0.0:
		_kill(id, m)
	return true


## 清场：移除所有诡物，不算击杀（不给诡石）。reason 写进 monster.removed 事件。
func clear(reason: String = "cleared") -> void:
	var ids: Array = monsters.keys()
	for id: String in ids:
		monsters.erase(id)
		game.bus().call("emit", Events.MONSTER_REMOVED, {"id": id, "reason": reason})


# ---------- WP-02 标签行为 ----------

## 处理带标签的怪。返回 true 表示本步已消费（主循环 continue）。
## 只处理"能独立判定"的标签；没配参数的怪一律返回 false 走原逻辑。
func _tick_tagged(id: String, m: Dictionary, dt: float) -> bool:
	var tags: Array = m.get("tags", [])
	if tags.is_empty():
		return false

	# diurnal：白日鬼只在白昼活动，夜里直接离场（不算击杀）
	if tags.has("diurnal"):
		var clock: Object = game.get("clock")
		if clock != null and str(clock.call("phase")) != "day":
			game.bus().call("emit", Events.MONSTER_REMOVED, {"id": id, "reason": "daylight_only"})
			monsters.erase(id)
			return true

	# dual_form：黑吃物理、白吃灼烧，每 6 秒切换
	if tags.has("dual_form"):
		var cfg: Dictionary = m.get("xml_dual", {})
		m["formTimer"] = float(m.get("formTimer", 0.0)) + dt
		var interval := maxf(float(cfg.get("interval", 6.0)), 0.1)
		if float(m["formTimer"]) >= interval:
			m["formTimer"] = 0.0
			m["form"] = "white" if str(m.get("form", "")) == "black" else "black"

	# root：荆棘诡缠绕定身玩家，灼烧时反伤（抽燃料加倍由 damage_with 处理）
	if tags.has("root"):
		m["rootTimer"] = maxf(float(m.get("rootTimer", 0.0)) - dt, 0.0)

	# charger：冲锋前蓄力，蓄力完朝建筑方向高速冲一段
	if tags.has("charger"):
		var cfg: Dictionary = m.get("xml_charge", {})
		m["chargeCooldown"] = maxf(float(m.get("chargeCooldown", 0.0)) - dt, 0.0)
		if float(m.get("chargeTimer", 0.0)) > 0.0:
			m["chargeTimer"] = float(m["chargeTimer"]) - dt
			m["state"] = STATE_WALK
			var build_svc: Object = game.call("service", Services.BUILD)
			var target := _nearest_building(build_svc, m["pos"])
			if not target.is_empty():
				var speed := float(m["speed"]) * maxf(float(cfg.get("speedMul", 2.5)), 1.0)
				_step_toward(m, build_svc.call("pos_of", target), speed * dt)
			# 撞到建筑：发建筑受击事件（表现层/防线可响应）
			if float(m["chargeTimer"]) <= 0.0 and not target.is_empty():
				game.bus().call("emit", Events.BUILDING_DAMAGED, {
					"id": target, "amount": float(cfg.get("damage", 40)), "source": id,
				})
				m["chargeCooldown"] = float(cfg.get("cooldown", 4.0))
			return true
		if float(m["chargeCooldown"]) <= 0.0:
			m["chargeTimer"] = maxf(float(cfg.get("windup", 1.2)), 0.1)
			m["state"] = STATE_HIT
			return true

	# ranged：远程诡物保持距离，不进光圈，隔一段时间打一下诡火/玩家
	if tags.has("ranged"):
		var cfg: Dictionary = m.get("xml_ranged", {})
		m["rangedTimer"] = maxf(float(m.get("rangedTimer", 0.0)) - dt, 0.0)
		var range := maxf(float(cfg.get("range", 8.0)), 1.0)
		var fire: Object = game.call("service", Services.FIRE)
		var target_id := _nearest_alive_fire(fire, m["pos"])
		if target_id.is_empty():
			return false
		var center: Vector3 = fire.call("pos_of", target_id)
		var dist := _flat_distance(m["pos"], center)
		m["state"] = STATE_ATTACK
		if dist < range:
			_step_away(m, center, (range - dist) * 0.5)
		elif float(m["rangedTimer"]) <= 0.0:
			fire.call("drain_fuel", target_id, float(cfg.get("damage", 5.0)) * 0.1)
			m["rangedTimer"] = maxf(float(cfg.get("cooldown", 2.0)), 0.1)
		return true

	# migration：地龙沿固定路线横穿，摧毁路径建筑
	if tags.has("migration"):
		_tick_migration(m, dt)
		return true

	return false


## 地龙迁移：沿 JSON 给的折线路线走，路过建筑发拆除事件（建筑模块订阅）。
func _tick_migration(m: Dictionary, dt: float) -> void:
	var cfg: Dictionary = m.get("xml_migration", {})
	var route: Array = cfg.get("route", [])
	if route.is_empty():
		return
	var idx := clampi(int(m.get("migrationIndex", 0)), 0, route.size() - 1)
	var cell: Variant = route[idx]
	if not cell is Array or (cell as Array).size() < 2:
		return
	var c: Array = cell
	var target := Vector3(float(c[0]), float(m["pos"].y), float(c[1]))
	var step := float(m["speed"]) * dt
	if _flat_distance(m["pos"], target) <= step:
		m["pos"] = target
		# 摧毁路径上的建筑（半径由 JSON 配）
		var build_svc: Object = game.call("service", Services.BUILD)
		var radius := maxf(float(cfg.get("destroyRadius", 1.5)), 0.0)
		for bid: String in _buildings_in_radius(build_svc, m["pos"], radius):
			game.bus().call("emit", Events.BUILDING_DAMAGED, {
				"id": bid, "amount": 9999.0, "source": str(m.get("id", "")),
			})
		m["migrationIndex"] = int(m.get("migrationIndex", 0)) + 1
		if int(m["migrationIndex"]) >= route.size():
			m["migrationIndex"] = 0
	else:
		_step_toward(m, target, step)
	m["state"] = STATE_WALK


func _nearest_building(build_svc: Object, pos: Vector3) -> String:
	if build_svc == null or not build_svc.has_method("ids"):
		return ""
	var best := ""
	var best_dist := INF
	for bid: String in build_svc.call("ids"):
		var d := _flat_distance(pos, build_svc.call("pos_of", bid))
		if d < best_dist:
			best_dist = d
			best = bid
	return best


func _buildings_in_radius(build_svc: Object, pos: Vector3, radius: float) -> Array[String]:
	var out: Array[String] = []
	if build_svc == null or not build_svc.has_method("ids"):
		return out
	for bid: String in build_svc.call("ids"):
		if _flat_distance(pos, build_svc.call("pos_of", bid)) <= radius:
			out.append(bid)
	return out


# ---------- 内部 ----------

## 高阶怪贴火累积扑火值，满阈值时扑灭该火（P1 敌对熄灭）。
func _accumulate_pounce(fire: Object, fire_id: String, dt: float) -> void:
	if fire == null or not bool(fire.call("is_alive", fire_id)):
		return
	var level := int(fire.call("level_of", fire_id))
	var resist := float(_pounce_resist[clampi(level, 1, _pounce_resist.size() - 1)])
	var progress := float(pounce_progress.get(fire_id, 0.0)) + _pounce_rate * dt
	if progress >= resist:
		pounce_progress.erase(fire_id)
		fire.call("extinguish", fire_id, "pounced")
	else:
		pounce_progress[fire_id] = progress


func _kill(id: String, m: Dictionary) -> void:
	var kind := str(m["kind"])
	var pos: Vector3 = m["pos"]
	var def: Dictionary = game.data().call("monster", kind)
	var reward := float(def.get("guishi", 0.0))
	monsters.erase(id)
	game.bus().call("emit", Events.MONSTER_KILLED, {
		"id": id, "kind": kind, "pos": pos, "guishi": reward,
	})
	# 肉虫诡自爆：范围伤害玩家 + 留绿粘液减速区（原著设定）
	var explode_damage := float(def.get("explodeDamage", 0.0))
	if explode_damage > 0.0:
		_explode(pos, explode_damage, def)


## 自爆：对范围内玩家造成伤害，并留下绿粘液减速区。
func _explode(pos: Vector3, damage: float, def: Dictionary) -> void:
	var radius := maxf(float(def.get("explodeRadius", 3.0)), 0.0)
	var player: Object = game.call("service", Services.PLAYER)
	if player != null and not bool(player.call("is_dead")):
		var ppos: Vector3 = player.call("position")
		# 原著：光圈内是安全的——被火护着的玩家免疫自爆冲击
		var protected := bool(player.call("is_safe"))
		if not protected and Vector2(ppos.x - pos.x, ppos.z - pos.z).length() <= radius:
			player.call("damage", damage, "explode")
	var slow := clampf(float(def.get("slimeSlowMul", 1.0)), 0.0, 1.0)
	var duration := maxf(float(def.get("slimeDuration", 0.0)), 0.0)
	if duration > 0.0:
		_slime_zones.append({
			"pos": pos, "radius": radius, "mul": slow, "left": duration,
		})


func _flat_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func _step_toward(m: Dictionary, target: Vector3, step: float) -> void:
	var pos: Vector3 = m["pos"]
	var nav: Object = game.call("service", Services.NAV)
	if nav == null or bool(m["flying"]):
		var to := Vector3(target.x - pos.x, 0.0, target.z - pos.z)
		var dist := to.length()
		if dist <= step:
			pos = Vector3(target.x, pos.y, target.z)
		elif dist > 0.0001:
			pos += to / dist * step
		m["pos"] = pos
		return

	var key := "%.2f,%.2f" % [target.x, target.z]
	var path: Array = m["path"]
	if str(m["pathKey"]) != key or path.is_empty():
		var found: Array = nav.call("find_path", Vector3(pos.x, 0.0, pos.z), Vector3(target.x, 0.0, target.z))
		m["path"] = found
		m["pathIndex"] = 0
		m["pathKey"] = key
		path = found
	if path.is_empty():
		return

	var idx := int(m["pathIndex"])
	var remaining := step
	while remaining > 0.0 and idx < path.size():
		var wp: Vector3 = path[idx]
		var to := Vector3(wp.x - pos.x, 0.0, wp.z - pos.z)
		var dist := to.length()
		if dist <= remaining:
			pos = Vector3(wp.x, pos.y, wp.z)
			remaining -= dist
			idx += 1
		elif dist > 0.0001:
			pos += to / dist * remaining
			remaining = 0.0
		else:
			idx += 1
	m["pos"] = pos
	m["pathIndex"] = idx
	if idx >= path.size():
		m["path"] = []


## 兼容没有 brightness_of 的假服务：视为亮度 0（老行为：能进圈）。
func _brightness_of(fire: Object, fire_id: String) -> float:
	if fire == null or not fire.has_method("brightness_of"):
		return 0.0
	return maxf(float(fire.call("brightness_of", fire_id)), 0.0)


func _radius_of(fire: Object, fire_id: String) -> float:
	if fire == null:
		return 0.0
	return maxf(float(fire.call("radius_of", fire_id)), 0.0)


## 位置是否落在某座亮度 >= 品级的诡火圈内。
func _repelled_by(fire: Object, pos: Vector3, tier: float) -> bool:
	return not _blocking_fire(fire, pos, tier).is_empty()


## 返回把该位置挡住的那座诡火 id，没有则空。
func _blocking_fire(fire: Object, pos: Vector3, tier: float) -> String:
	if fire == null:
		return ""
	for id: String in fire.call("fire_ids"):
		if not bool(fire.call("is_alive", id)):
			continue
		if _brightness_of(fire, id) < tier:
			continue
		var radius := _radius_of(fire, id)
		var center: Vector3 = fire.call("pos_of", id)
		if _flat_distance(pos, center) <= radius:
			return id
	return ""


## 光圈对该诡物的压制强度：亮度/品级越高压制越强，最多取最强的那座火。
## 只削弱属性，不造成伤害——所以熄火只是解除压制，不是把怪秒掉。
func _light_suppression(fire: Object, pos: Vector3, tier: float) -> float:
	if fire == null or tier <= 0.0:
		return 0.0
	var best := 0.0
	for id: String in fire.call("fire_ids"):
		if not bool(fire.call("is_alive", id)):
			continue
		var radius := _radius_of(fire, id)
		if radius <= 0.0:
			continue
		var center: Vector3 = fire.call("pos_of", id)
		if _flat_distance(pos, center) > radius:
			continue
		var ratio := clampf(_brightness_of(fire, id) / tier, 0.0, 1.0)
		best = maxf(best, ratio)
	return best


## 攻击相关综合倍率：伤害倍率 / 间隔倍率，间隔越大频率越低。
func _attack_rate_mul(suppress: float) -> float:
	return lerpf(1.0, _suppress_attack_mul, suppress) / lerpf(1.0, _suppress_interval_mul, suppress)


## 位置是否落在某座亮度低于品级的诡火圈内（这种圈才烧得到）。
func _weak_light_at(fire: Object, pos: Vector3, tier: float) -> bool:
	if fire == null:
		return false
	for id: String in fire.call("fire_ids"):
		if not bool(fire.call("is_alive", id)):
			continue
		if _brightness_of(fire, id) >= tier:
			continue
		var radius := _radius_of(fire, id)
		var center: Vector3 = fire.call("pos_of", id)
		if _flat_distance(pos, center) <= radius:
			return true
	return false


## 玩家所在位置若有亮度够的光圈护着，这只诡物就碰不到他。
func _player_protected(player: Object, tier: float, fire: Object) -> bool:
	if not bool(player.call("is_safe")):
		return false
	return _repelled_by(fire, player.call("position"), tier)


## 直接沿水平面远离某点（不走寻路，用于把诡物推出光圈）。
func _step_away(m: Dictionary, center: Vector3, step: float) -> void:
	var pos: Vector3 = m["pos"]
	var away := Vector3(pos.x - center.x, 0.0, pos.z - center.z)
	var d := away.length()
	if d <= 0.0001:
		# 正好站在火心：随便选个方向推出去
		away = Vector3.RIGHT
		d = 1.0
	pos += away / d * step
	m["pos"] = pos
	m["path"] = []


func _nearest_alive_fire(fire: Object, pos: Vector3) -> String:
	var best := ""
	var best_dist := INF
	var fire_ids: Array = fire.call("fire_ids")
	for id: String in fire_ids:
		if not bool(fire.call("is_alive", id)):
			continue
		var center: Vector3 = fire.call("pos_of", id)
		var d := _flat_distance(center, pos)
		if d < best_dist:
			best_dist = d
			best = id
	return best


func _on_phase_changed(payload: Dictionary) -> void:
	if str(payload.get("phase", "")) == Clock.PHASE_DAY:
		clear("dawn")


## 只有玩家主动熄火才制造诱敌点；敌对熄灭是事故，诡物不会被"旧火"吸引。
func _on_fire_extinguished(payload: Dictionary) -> void:
	if str(payload.get("reason", "")) != "manual":
		return
	var fire: Object = game.call("service", Services.FIRE)
	if fire == null:
		return
	_lure_pos = fire.call("pos_of", str(payload.get("fireId", "")))
	_lure_left = _lure_duration
