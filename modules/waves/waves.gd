class_name WavesModule
extends Module
## 诡潮模块：夜里按波次放出诡物，天亮收波。
##
## 调度规则：
##   - 订阅 night.started：入夜开波，数量随天数递增（封顶 maxCount）
##   - 每晚拆成 wavesPerNight 小波，波间休整 waveInterval 秒
##   - 每隔 spawnInterval 秒放一只，位置在诡火圈外的随机方向
##   - 订阅 phase.changed：离开永夜即收波（剩下的不再放）
##   - 放完且全部死光也会提前收波
##
## 对外能力（服务名见 core/services.gd）：
##   - is_active() -> bool     当前是否有波次在跑
##   - current_wave() -> int   当前波次号（= 第几夜）
##   - sub_wave() -> int       今晚第几小波（1 起）
##   - sub_wave_count() -> int 今晚共几小波
##   - resting() -> bool       是否处于波间休整
##   - total_count() -> int    今晚计划总数
##   - pending_count() -> int  还没放出来的数量
##   - spawned_count() -> int  已经放出来的数量
##   - preview_next(n) -> Array[Dictionary]  未来 n 夜的诡潮预告（守夜人/商会）
##
## 发出事件：wave.started（每小波一次） / wave.ended（每晚一次）
## 订阅事件：night.started / phase.changed
##
## 数值来自 `data/config/waves.json`。诡物的生成走 monsters 服务，
## 本模块不直接持有诡物。

## 是否有波次在跑
var active: bool = false
## 当前波次号（第几夜）
var wave: int = 0
## 本波计划总数
var total: int = 0
## 还没放出来的数量
var pending: int = 0
## 已经放出来的数量
var spawned: int = 0

var _sub_wave: int = 0
var sub_total: int = 1

var _cfg: Dictionary = {}
var _map_def: Dictionary = {}
var _timer: float = 0.0
## 波间休整剩余秒数，>0 时不放怪
var _rest_timer: float = 0.0
## 当前小波还要放几只
var _sub_remaining: int = 0


func _init() -> void:
	module_name = Services.WAVES


func setup(game: Object) -> void:
	super.setup(game)
	game.register_service(Services.WAVES, self)
	_cfg = game.data().call("cfg", "waves")
	var map_id := str(_cfg.get("mapId", ""))
	_map_def = game.data().call("map", map_id) if not map_id.is_empty() else {}
	game.bus().call("on", Events.NIGHT_STARTED, _on_night_started)
	game.bus().call("on", Events.PHASE_CHANGED, _on_phase_changed)


func tick(dt: float) -> void:
	if not active:
		return

	# 波间休整：倒计时结束才进入下一小波
	if _rest_timer > 0.0:
		_rest_timer -= dt
		if _rest_timer > 0.0:
			return
		_rest_timer = 0.0
		_sub_wave += 1
		_sub_remaining = _quota_for(_sub_wave)
		_timer = 0.0
		game.bus().call("emit", Events.WAVE_STARTED, {
			"wave": wave, "count": total, "subWave": _sub_wave,
			"subWaveCount": sub_total, "subCount": _sub_remaining,
		})

	if pending > 0 and _sub_remaining > 0:
		_timer -= dt
		# while 而不是 if：dt 很大时（测试里一次 step 几十秒）要能补放多只
		while _timer <= 0.0 and _sub_remaining > 0 and pending > 0:
			if not _spawn_one():
				# 没有亮着的诡火或没有可用种类：等下一轮再试
				_timer = float(_cfg.get("spawnInterval", 4.0))
				break
			pending -= 1
			spawned += 1
			_sub_remaining -= 1
			_timer += float(_cfg.get("spawnInterval", 4.0))
		# 本小波放完，还有后续小波：进入休整
		if _sub_remaining <= 0 and _sub_wave < sub_total and pending > 0:
			_rest_timer = maxf(float(_cfg.get("waveInterval", 20.0)), 0.0)
	# 放完且死光：提前收波
	if pending <= 0 and _alive_count() == 0:
		_end_wave()


# ---------- 对外服务 ----------

## 当前是否有波次在跑。
func is_active() -> bool:
	return active


## 当前波次号（= 第几夜）。
func current_wave() -> int:
	return wave


## 今晚第几小波（1 起）。
func sub_wave() -> int:
	return _sub_wave


## 今晚共几小波。
func sub_wave_count() -> int:
	return sub_total


## 是否处于波间休整。
func resting() -> bool:
	return active and _rest_timer > 0.0


## 本波计划总数。
func total_count() -> int:
	return total


## 还没放出来的数量。
func pending_count() -> int:
	return pending


## 已经放出来的数量。
func spawned_count() -> int:
	return spawned


## 未来 n 夜的诡潮预告：波次号、数量与诡物种类。不依赖是否已入夜。
func preview_next(n: int = 1) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var day := 1
	if game != null and game.clock != null:
		day = int(game.clock.day)
	for i: int in range(maxi(n, 0)):
		var number := maxi(wave, 0) + i + 1
		out.append({
			"wave": number,
			"count": _count_for(number),
			"kinds": _kinds_for_day(maxi(day, 1) + i),
		})
	return out


# ---------- 内部 ----------

func _on_night_started(payload: Dictionary) -> void:
	wave = int(payload.get("day", 1))
	total = _count_for(wave)
	pending = total
	spawned = 0
	sub_total = maxi(1, int(_cfg.get("wavesPerNight", 1)))
	_sub_wave = 1
	_sub_remaining = _quota_for(1)
	_rest_timer = 0.0
	_timer = 0.0  # 第一只立刻出
	active = true
	game.bus().call("emit", Events.WAVE_STARTED, {
		"wave": wave, "count": total, "subWave": 1,
		"subWaveCount": sub_total, "subCount": _sub_remaining,
	})
	_emit_landings()


func _on_phase_changed(payload: Dictionary) -> void:
	if str(payload.get("phase", "")) == Clock.PHASE_NIGHT:
		return
	# 离开永夜：收波
	if active:
		_end_wave()


func _end_wave() -> void:
	active = false
	pending = 0
	_rest_timer = 0.0
	var survived := _any_fire_alive()
	game.bus().call("emit", Events.WAVE_ENDED, {"wave": wave, "survived": survived})


## 可用的登陆点（配置关闭时为空，回退到随机方向）。
func _landing_points() -> Array:
	if not bool(_cfg.get("landingEnabled", false)):
		return []
	var points: Array = _cfg.get("landingPoints", [])
	var valid: Array = []
	for value: Variant in points:
		if value is Array and (value as Array).size() >= 3:
			valid.append(value)
	return valid


## 诡潮登陆：入夜时预告本夜的登陆点，表现层可据此画警示圈。
func _emit_landings() -> void:
	if not bool(_cfg.get("landingEnabled", false)):
		return
	var points: Array = _cfg.get("landingPoints", [])
	for value: Variant in points:
		if not value is Array:
			continue
		var arr: Array = value
		if arr.size() < 3:
			continue
		var pos := Vector3(float(arr[0]), float(arr[1]), float(arr[2]))
		game.bus().call("emit", Events.WAVE_LANDING, {"pos": pos, "wave": wave})


## 第 n 夜放多少只：首夜 firstWaveCount，之后每夜 +countPerWave，封顶 maxCount。
func _count_for(n: int) -> int:
	var first := float(_cfg.get("firstWaveCount", 3.0))
	var per := float(_cfg.get("countPerWave", 2.0))
	var cap := float(_cfg.get("maxCount", 20.0))
	var count := first + per * float(maxi(n - 1, 0))
	# 站点倍率：凶地来怪更多，安稳站点更少
	var sites: Object = game.call("service", Services.SITES)
	if sites != null:
		count *= maxf(float(sites.call("modifier", "monsterMul")), 0.1)
	return int(clampf(roundf(count), 1.0, cap))


## 第 n 小波结束时累计应该放出多少只，均摊余数给前面的小波。
func _quota_for(n: int) -> int:
	var per := int(ceil(float(total) / float(maxi(sub_total, 1))))
	var target := mini(total, per * maxi(n, 1))
	return maxi(target - spawned, 0)


func _spawn_one() -> bool:
	var monsters: Object = game.call("service", Services.MONSTERS)
	if monsters == null:
		return false
	var fire: Object = game.call("service", Services.FIRE)
	if fire == null:
		return false
	var fire_id := _first_alive_fire(fire)
	if fire_id.is_empty():
		return false
	var kinds := _kinds_for_day(wave)
	if kinds.is_empty():
		return false

	var center: Vector3 = fire.call("pos_of", fire_id)
	var radius := float(fire.call("radius_of", fire_id))
	var margin := float(_cfg.get("spawnMargin", 2.0))
	var pos: Vector3
	if _landing_points().is_empty():
		# 老行为：圈外随机方向。火越大，诡物从越远的地方来。
		var dist := maxf(float(_cfg.get("spawnDistance", 12.0)), radius + margin)
		var angle: float = game.rng.range_f(0.0, TAU)
		pos = Vector3(center.x + cos(angle) * dist, 0.0, center.z + sin(angle) * dist)
	else:
		# 完整版：从地图边缘登陆点涌来，方向固定，玩家可提前布防
		var picked: Variant = game.rng.pick(_landing_points())
		var arr: Array = picked
		var jitter := float(_cfg.get("landingJitter", 3.0))
		pos = Vector3(
			float(arr[0]) + game.rng.range_f(-jitter, jitter), 0.0,
			float(arr[2]) + game.rng.range_f(-jitter, jitter)
		)
		# 登陆点必须仍在光圈外，否则会被直接灼烧
		var d := Vector2(pos.x - center.x, pos.z - center.z).length()
		if d < radius + margin:
			var out := Vector2(pos.x - center.x, pos.z - center.z)
			if out.length() < 0.001:
				out = Vector2.RIGHT
			out = out.normalized() * (radius + margin)
			pos = Vector3(center.x + out.x, 0.0, center.z + out.y)
	pos = _clamp_to_map(pos)

	var picked: Variant = game.rng.pick(kinds)
	var kind := str(picked)
	if kind.is_empty():
		return false
	return not str(monsters.call("spawn", kind, pos)).is_empty()


## 把位置夹回地图范围内。地图读不到时原样返回。
func _clamp_to_map(p: Vector3) -> Vector3:
	var rows: Array = _map_def.get("rows", [])
	if rows.is_empty():
		return p
	var cell := float(_map_def.get("cellSize", 2.0))
	var row_count := rows.size()
	var col_count := str(rows[0]).length()
	if col_count == 0:
		return p
	var margin := float(_cfg.get("spawnMargin", 2.0))
	var half_x := (col_count - 1) * cell * 0.5
	var half_z := (row_count - 1) * cell * 0.5
	# 地图中心在世界原点（与 render/scene_builder.gd 的摆法一致）
	return Vector3(
		clampf(p.x, -half_x + margin, half_x - margin),
		p.y,
		clampf(p.z, -half_z + margin, half_z - margin)
	)


## 高阶诡物有 unlockDay：没到那天不进池子，避免首夜就撞上打不动的东西。
func _kinds_for_day(day: int) -> Array:
	var result: Array = []
	for entry: Variant in _cfg.get("kinds", []):
		var kind := str(entry)
		if kind.is_empty():
			continue
		var def: Dictionary = game.data().call("monster", kind)
		if def.is_empty():
			continue
		if int(def.get("unlockDay", 1)) > day:
			continue
		result.append(kind)
	return result


func _first_alive_fire(fire: Object) -> String:
	var fire_ids: Array = fire.call("fire_ids")
	for id: String in fire_ids:
		if bool(fire.call("is_alive", id)):
			return id
	return ""


func _alive_count() -> int:
	var monsters: Object = game.call("service", Services.MONSTERS)
	if monsters == null:
		return 0
	return int(monsters.call("count"))


func _any_fire_alive() -> bool:
	var fire: Object = game.call("service", Services.FIRE)
	if fire == null:
		return false
	var fire_ids: Array = fire.call("fire_ids")
	for id: String in fire_ids:
		if bool(fire.call("is_alive", id)):
			return true
	return false
