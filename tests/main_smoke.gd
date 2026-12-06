extends Node
## 主场景冒烟测试：在真实运行的场景树里跑一整夜。
##
## 运行（由 tools/check.sh 调用）：
##   godot --headless --path . --fixed-fps 60 res://tests/main_smoke.tscn
##
## 为什么单独一个场景：测试脚本（--script）在 `_initialize` 阶段场景树还没激活，
## 主场景的 `_ready` 拿不到 `/root/Bus`，也跑不了 `_process` / `_unhandled_input`。
## 这里用 `--fixed-fps 60` 让游戏时间按 1/60 秒一帧快进，不等真实时间，
## 所以 200 秒的一夜几秒就跑完。

const TOTAL_TICKS := 1800  # 10 Hz × 180 秒：跨过整夜（108~171 秒）

var main: Node
var game: Node
var bus: Node

var passes := 0
var fails := 0

var _ticks := 0
var _max_nodes := 0
var _killed := 0
var _wave_started := 0
var _wave_ended := 0
var _reeled := false
var _trap_finished := false
var _guishi_before_trap := 0.0
var _net_trap := 0.0
var _refueled := false


func check(cond: bool, label: String) -> void:
	if cond:
		passes += 1
		print("  PASS ", label)
	else:
		fails += 1
		print("  FAIL ", label)


func _ready() -> void:
	print("=== 主场景：装配 ===")
	bus = get_node("/root/Bus")
	game = get_node("/root/Game")

	var packed: PackedScene = load("res://scenes/main.tscn")
	check(packed != null, "主场景可加载")
	main = packed.instantiate()
	add_child(main)

	var counter := func(_payload: Dictionary) -> void:
		_killed += 1
	var wave_start := func(_payload: Dictionary) -> void:
		_wave_started += 1
	var wave_end := func(_payload: Dictionary) -> void:
		_wave_ended += 1
	bus.call("on", Events.MONSTER_KILLED, counter)
	bus.call("on", Events.WAVE_STARTED, wave_start)
	bus.call("on", Events.WAVE_ENDED, wave_end)

	check(bool(game.call("has_service", Services.PLAYER)), "装上了角色模块")
	check(bool(game.call("has_service", Services.MONSTERS)), "装上了诡物模块")
	check(bool(game.call("has_service", Services.WAVES)), "装上了诡潮模块")

	var actors: Node = main.get("actors")
	check(actors != null, "表现层已创建")
	check(int(actors.call("monster_node_count")) == 0, "初始没有诡物节点")

	var fire_nodes: Dictionary = main.get("fire_nodes")
	check(fire_nodes.has("fire_main"), "初始诡火的模型与光圈已创建")

	var fire: Object = game.call("service", Services.FIRE)
	check(bool(fire.call("is_alive", "fire_main")), "初始诡火是亮的")

	var player: Object = game.call("service", Services.PLAYER)
	check(bool(player.call("is_safe")), "开局角色在光圈内")

	var eco: Object = game.call("service", Services.ECONOMY)
	_guishi_before_trap = float(eco.call("get_guishi"))


func _physics_process(_delta: float) -> void:
	_ticks += 1
	var actors: Node = main.get("actors")
	if actors != null:
		_max_nodes = maxi(_max_nodes, int(actors.call("monster_node_count")))

	if _ticks == 3:
		_input_checks()
	# 入夜前续命两次：燃料见底时光圈会缩到比诡物攻击距离还小，
	# 贴上来的诡物就烧不到了——所以必须先把火喂饱。
	if _ticks == 600 and not _refueled:
		_refuel_checks()
	_trap_flow()

	if _ticks >= TOTAL_TICKS:
		_final_checks()
		get_tree().quit(1 if fails > 0 else 0)


func _input_checks() -> void:
	print("=== 主场景：输入 ===")
	var hit: Variant = main.call("_pick_ground", Vector2(640, 360))
	check(hit != null and hit is Vector3, "屏幕点能投到地面")

	var player: Object = game.call("service", Services.PLAYER)
	main.call("_on_click_move", Vector3(2, 0, 0))
	check(bool(player.call("is_moving")), "左键点地后角色开始走")

	# 角色在火旁（圈内），落点在圈外、距离 5.5 米——满足抛夹规则
	main.call("_on_click_throw", Vector3(6, 0, -3))
	var eco: Object = game.call("service", Services.ECONOMY)
	check(str(eco.call("state")) == "waiting", "右键抛夹成功")


## 入夜前续命：点两次"投入诡石"。
func _refuel_checks() -> void:
	print("=== 主场景：续命 ===")
	_refueled = true
	var fire: Object = game.call("service", Services.FIRE)
	var eco: Object = game.call("service", Services.ECONOMY)
	var fuel_before := float(fire.call("fuel_of", "fire_main"))
	var guishi_before := float(eco.call("get_guishi"))
	main.call("_on_add_fuel")
	main.call("_on_add_fuel")
	var fuel_after := float(fire.call("fuel_of", "fire_main"))
	check(fuel_after > fuel_before, "投入诡石后燃料上升（%.1f → %.1f）" % [fuel_before, fuel_after])
	check(is_equal_approx(float(eco.call("get_guishi")), guishi_before - 2.0), "续命两次花 2 诡石")
	check(is_equal_approx(fuel_after, 30.0), "加满到容量上限 30")


## 捕兽夹流程：咬钩后拉回，拖进光圈后补刀。
func _trap_flow() -> void:
	if _trap_finished:
		return
	var eco: Object = game.call("service", Services.ECONOMY)
	var fire: Object = game.call("service", Services.FIRE)
	var state := str(eco.call("state"))
	if state == "sprung" and not _reeled:
		main.call("_on_reel")
		_reeled = true
	elif state == "reeled" and _reeled:
		var pos: Vector3 = eco.get("trap_monster_pos")
		if bool(fire.call("is_safe", pos)):
			main.call("_on_finish")
			_trap_finished = str(eco.call("state")) == "idle"
			# 补刀一结束就记账：之后的续命和击杀收入不算在这一轮里
			_net_trap = float(eco.call("get_guishi")) - _guishi_before_trap


func _final_checks() -> void:
	print("=== 主场景：捕兽夹走完一轮 ===")
	check(_trap_finished, "抛夹 → 咬钩 → 拉回 → 补刀 全部完成")
	check(is_equal_approx(_net_trap, -2.0), "一轮捕兽夹净亏 2（造价 3，收益 1，实际 %.0f）" % _net_trap)

	print("=== 主场景：整夜诡潮 ===")
	check(_wave_started >= 1, "入夜开了波（%d 次）" % _wave_started)
	check(_max_nodes >= 1, "出现过诡物节点（最多 %d 个）" % _max_nodes)
	check(_killed >= 1, "有诡物被光圈烧死（%d 只）" % _killed)
	check(_wave_ended >= 1, "波次结束（%d 次）" % _wave_ended)

	var monsters: Object = game.call("service", Services.MONSTERS)
	check(int(monsters.call("count")) == 0, "结束时场上无诡物")
	var actors: Node = main.get("actors")
	check(int(actors.call("monster_node_count")) == 0, "诡物节点全部移除")

	var fire: Object = game.call("service", Services.FIRE)
	check(bool(fire.call("is_alive", "fire_main")), "续命两次后诡火撑过了整夜")

	print("")
	print("通过 %d 项，失败 %d 项" % [passes, fails])
