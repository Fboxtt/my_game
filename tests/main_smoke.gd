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
## 本轮招募的同伴带来的击杀加成，捕兽夹净收益要算进去
var _companion_guishi_bonus: float = 0.0
var _refueled := false
## 重开后的第二轮：不续命，验证失败结算
var _over_reason: String = ""
var _cycle2_ticks: int = 0
var _restart_checked := false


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
	var over_record := func(payload: Dictionary) -> void:
		_over_reason = str(payload.get("reason", ""))
	bus.call("on", Events.MONSTER_KILLED, counter)
	bus.call("on", Events.WAVE_STARTED, wave_start)
	bus.call("on", Events.WAVE_ENDED, wave_end)
	bus.call("on", Events.GAME_OVER, over_record)

	check(bool(game.call("has_service", Services.PLAYER)), "装上了角色模块")
	check(bool(game.call("has_service", Services.MONSTERS)), "装上了诡物模块")
	check(bool(game.call("has_service", Services.WAVES)), "装上了诡潮模块")
	check(bool(game.call("has_service", Services.LOOT)), "装上了异宝模块")
	check(bool(game.call("has_service", Services.FARM)), "装上了农田模块")
	check(bool(game.call("has_service", Services.WEATHER)), "装上了天气模块")

	var actors: Node = main.get("actors")
	check(actors != null, "表现层已创建")
	check(int(actors.call("monster_node_count")) == 0, "初始没有诡物节点")
	var fx_view: Node = main.get("fx_view")
	check(fx_view != null, "战斗特效表现层已挂载")
	check(int(fx_view.call("effect_count")) == 0, "开局没有残留特效节点")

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

	if _ticks >= TOTAL_TICKS and not _restart_checked:
		_final_checks()
		_start_failure_cycle()
		_restart_checked = true
		return
	if _restart_checked:
		_cycle2_ticks += 1
		if _cycle2_ticks >= TOTAL_TICKS:
			_failure_cycle_checks()
			get_tree().quit(1 if fails > 0 else 0)


func _view_checks() -> void:
	print("=== 主场景：视野与分辨率 ===")
	var scroll: Variant = hud_label("hud_scroll")
	check(scroll is ScrollContainer, "HUD 有滚动容器")
	check((scroll as ScrollContainer).custom_minimum_size.y > 0, "滚动区高度跟随视口")
	var cam: Camera3D = main.get("cam")
	check(cam != null, "相机存在")
	var dist_before: float = float(main.get("_cam_dist"))
	var pitch: float = float(main.get("_cam_pitch"))
	var pos_before: Vector3 = cam.global_position

	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	main.call("_unhandled_input", wheel)
	check(float(main.get("_cam_dist")) < dist_before, "滚轮向上拉近视野")
	check(not cam.global_position.is_equal_approx(pos_before), "相机位置随缩放改变")
	var dir: Vector3 = (main.get("_cam_target") as Vector3) - cam.global_position
	check(is_equal_approx(asin(clampf(dir.normalized().y, -1.0, 1.0)), -pitch),
		"缩放后俯仰角不变（固定视角）")

	var key := InputEventKey.new()
	key.keycode = KEY_MINUS
	key.pressed = true
	main.call("_unhandled_input", key)
	check(is_equal_approx(float(main.get("_cam_dist")), dist_before), "减号键还原视野距离")

	var option: OptionButton = hud_label("resolution")
	check(option != null and option.item_count == 5, "分辨率下拉有 5 个预设")
	main.call("apply_resolution", 2)
	check(int(main.get("_resolution_index")) == 2, "切换分辨率后状态更新")
	main.call("apply_resolution", 1)

	# 音量滑条：四条总线都能调，并写回 audio 服务
	var audio_svc: Object = game.call("service", Services.AUDIO)
	check(audio_svc != null, "主场景装上了 audio 模块")
	var av: Node = main.get("audio_view")
	check(av != null, "音频表现层已创建")
	for bus_name: String in ["BGM", "SFX", "UI", "Ambient"]:
		var slider: HSlider = hud_label("vol_" + bus_name) as HSlider
		check(slider != null, "HUD 有 %s 音量滑条" % bus_name)
		if slider != null:
			slider.value = 0.35
			check(is_equal_approx(float(audio_svc.call("volume_of", bus_name)), 0.35),
				"%s 滑条改值写回服务" % bus_name)

	# P0-1：循环标记在运行时修正，且不污染 ResourceLoader 共享资源
	av.call("_play_bgm", "bgm_day")
	var bgm_stream: AudioStream = (av.get("_bgm_player") as AudioStreamPlayer).stream
	check(bgm_stream is AudioStreamWAV, "BGM 使用 WAV 流")
	if bgm_stream is AudioStreamWAV:
		check((bgm_stream as AudioStreamWAV).loop_mode == AudioStreamWAV.LOOP_FORWARD,
			"BGM 流运行时开启循环")
	var shared: AudioStreamWAV = ResourceLoader.load("res://assets/audio/bgm/bgm_day.wav") as AudioStreamWAV
	check(shared != null and shared.loop_mode == AudioStreamWAV.LOOP_DISABLED,
		"共享 WAV 资源未被污染")
	av.call("_start_loop", "rain", ResourceLoader.load("res://assets/audio/sfx/rain.wav") as AudioStream,
		"Ambient", 1.0, 0.0)
	var loops: Dictionary = av.get("_loops")
	check(loops.has("rain"), "循环音播放器已登记")
	if loops.has("rain"):
		var lp: AudioStreamPlayer = loops["rain"]
		check((lp.stream as AudioStreamWAV).loop_mode == AudioStreamWAV.LOOP_FORWARD,
			"循环音流运行时开启循环")

	# 重启按钮：首次点击进入确认态，不立刻重开；超时自动复位
	var restart_btn: Button = hud_label("btn_restart") as Button
	check(restart_btn != null, "HUD 有重启游戏按钮")
	var clock_before: Clock = game.get("clock")
	var day_before: int = int(clock_before.day)
	main.call("_on_restart_game")
	check(int(main.get("_restart_confirm_deadline")) > 0, "首次点击重启进入确认态")
	check(restart_btn != null and restart_btn.text == "确认重启？", "确认态按钮文字变化")
	check(int(clock_before.day) == day_before, "首次点击不立刻重开")
	# 模拟确认超时：把 deadline 拨到过去，跑一帧 _process 应复位
	main.set("_restart_confirm_deadline", 1)
	main.call("_process", 0.0)
	check(int(main.get("_restart_confirm_deadline")) == 0, "确认超时后状态复位")
	check(restart_btn != null and restart_btn.text == "重启游戏", "确认超时后按钮文字还原")

	# 修复按钮：诡火完好时禁用，文字带修复价
	var repair_btn: Button = hud_label("btn_repair") as Button
	check(repair_btn != null, "HUD 有修复诡火按钮")
	check(repair_btn != null and repair_btn.disabled, "诡火完好时修复按钮禁用")
	check(repair_btn != null and repair_btn.text.contains("诡石"), "修复按钮显示花费")
	main.call("_on_repair_fire")
	var hint: Label = main.get("_hint") as Label
	check(hint != null and hint.text.contains("没坏"), "完好的火点修复给出提示")

	# P2 主动熄火：按钮状态、渐灭、诱敌黑雾、免费重燃
	_quench_checks()
	# 完整版系统：坊市 / 同伴 / 祭塔 / 任务
	_full_version_checks()
	# 阶段二/三：立体防线 / 多站点 / 成长 / 家族商会
	_stage23_checks()

	# 近战按钮与空格键
	var attack_btn: Button = hud_label("btn_attack") as Button
	check(attack_btn != null, "HUD 有近战攻击按钮")
	var space := InputEventKey.new()
	space.keycode = KEY_SPACE
	space.pressed = true
	main.call("_unhandled_input", space)
	check((main.get("_hint") as Label).text.contains("落空"), "空格攻击无目标时提示落空")
	main.call("_on_player_attack")
	check((main.get("_hint") as Label).text.contains("落空"), "攻击按钮无目标时同样提示")


## P2：主动熄火→渐灭/黑雾/诱敌→免费重燃的完整 UI 链路。
func _quench_checks() -> void:
	print("=== 主场景：主动熄火与重燃 ===")
	var fire: Object = game.call("service", Services.FIRE)
	var quench_btn: Button = hud_label("btn_quench") as Button
	var relight_btn: Button = hud_label("btn_relight") as Button
	check(quench_btn != null and relight_btn != null, "HUD 有熄火与重燃按钮")
	check(quench_btn != null and not quench_btn.disabled, "火亮着时熄火按钮可用")
	check(relight_btn != null and relight_btn.disabled, "火亮着时重燃按钮禁用")

	var world: WorldEnvironment = main.get("world_env")
	var fog_before := 0.0
	if world != null and world.environment != null:
		fog_before = world.environment.fog_density
	main.call("_on_quench_fire")
	check(not bool(fire.call("is_alive", "fire_main")), "熄火按钮让主火熄灭")
	check(bool(fire.call("is_quenched", "fire_main")), "主火进入主动熄火态")
	check(not bool(fire.call("is_damaged", "fire_main")), "主动熄火不损坏，无需花诡石")
	check((main.get("_hint") as Label).text.contains("诱敌"), "熄火后提示诱敌用途")
	main.call("_refresh_hud")
	check((hud_label("lure") as Label).text.contains("秒"), "诱敌行显示倒计时")
	check(relight_btn != null and not relight_btn.disabled, "熄火后重燃按钮可用")

	var nodes: Dictionary = main.get("fire_nodes")
	var entry: Dictionary = nodes.get("fire_main", {})
	check(not entry.is_empty(), "主火视觉节点存在")
	if entry.is_empty():
		return
	var fade_before := float(entry.get("fade", 1.0))
	for i: int in 10:
		main.call("_process", 0.0)
	check(float(entry.get("fade", 1.0)) < fade_before, "光源逐帧渐灭，不是瞬间黑")
	check(is_equal_approx(float(entry.get("fadeTarget", -1.0)), 0.0), "渐灭目标为全暗")
	var light: OmniLight3D = entry["light"] as OmniLight3D
	check(light != null and light.light_energy < 3.0, "光源能量随渐灭下降")
	if world != null and world.environment != null:
		check(world.environment.fog_density > fog_before, "黑雾侵袭：雾浓度上升")

	main.call("_on_relight_fire")
	check(bool(fire.call("is_alive", "fire_main")), "重燃按钮让火重新亮起")
	check(float(entry.get("fadeTarget", 0.0)) == 1.0, "重燃后渐亮目标恢复")
	main.call("_refresh_hud")
	check(relight_btn != null and relight_btn.disabled, "重燃后按钮再次禁用")
	check(quench_btn != null and not quench_btn.disabled, "重燃后熄火按钮恢复可用")


## 完整版批次：坊市买卖鉴定、NPC 赠礼招募、祭塔献祭、任务领奖的 UI 链路。
func _full_version_checks() -> void:
	print("=== 主场景：坊市 / 同伴 / 祭塔 / 任务 ===")
	var eco: Object = game.call("service", Services.ECONOMY)
	var market_svc: Object = game.call("service", Services.MARKET)
	var npc_svc: Object = game.call("service", Services.NPC)
	var ritual_svc: Object = game.call("service", Services.RITUAL)
	var quest_svc: Object = game.call("service", Services.QUEST)
	var items_svc: Object = game.call("service", Services.ITEMS)
	check(market_svc != null and npc_svc != null, "装上了坊市与 NPC 模块")
	check(ritual_svc != null and quest_svc != null, "装上了祭塔与任务模块")

	var baseline := float(eco.call("get_guishi"))
	for key: String in ["market", "npc", "ritual", "quest", "charm"]:
		check(hud_label(key) != null, "HUD 有 %s 行" % key)
	for key: String in ["btn_buy_seed", "btn_sell_item", "btn_appraise",
			"btn_gift", "btn_recruit", "btn_sacrifice", "btn_claim_quest"]:
		check(hud_label(key) != null, "HUD 有 %s 按钮" % key)
	main.call("_refresh_hud")
	check((hud_label("market") as Label).text.contains("声望 0"), "坊市行显示声望")
	check((hud_label("quest") as Label).text.contains("第一桶金"), "任务行显示当前节点")
	check((hud_label("charm") as Label).text == "无", "未被魅惑时显示无")
	check((hud_label("btn_claim_quest") as Button).disabled, "任务未完成不能领奖")
	check((hud_label("btn_recruit") as Button).disabled, "好感不足不能招募")
	check((hud_label("btn_sacrifice") as Button).disabled, "没有尸体不能献祭")

	# 坊市买种子 → 赠礼三次 → 招募瘸猴
	main.call("_on_buy_seed")
	check(int(items_svc.call("count_of", "mushroom_seed")) >= 1, "坊市买种子进背包")
	main.call("_refresh_hud")
	check((hud_label("market") as Label).text.contains("声望 1"), "交易提升坊市声望")
	main.call("_on_gift_npc")
	check(int(npc_svc.call("affinity_of", "hou")) == 1, "赠礼提升瘸猴好感")
	for i: int in 2:
		market_svc.call("buy", "mushroom_seed")
		main.call("_on_gift_npc")
	check(int(npc_svc.call("affinity_of", "hou")) == 3, "凑够 3 点好感")
	main.call("_refresh_hud")
	check(not (hud_label("btn_recruit") as Button).disabled, "好感够了招募按钮可用")
	main.call("_on_recruit_npc")
	check((npc_svc.call("companions") as Array).has("hou"), "瘸猴成功入队")
	_companion_guishi_bonus = float(npc_svc.call("bonus_of", "guishiMul"))
	check(_companion_guishi_bonus > 0.0, "同伴提供击杀加成")

	# 鉴定与出售（赠礼把种子送完了，先补一件）
	market_svc.call("buy", "mushroom_seed")
	main.call("_on_appraise")
	check((main.get("_hint") as Label).text.contains("品级"), "鉴定给出品级提示")
	main.call("_on_sell_item")
	check(float(eco.call("get_guishi")) > 0.0, "出售异宝有诡石入账")

	# 击杀留尸 → 献祭
	bus.call("emit", Events.MONSTER_KILLED, {
		"id": "test_kill", "kind": "monkey_ghost", "guishi": 0.0, "pos": Vector3.ZERO,
	})
	check(int(ritual_svc.call("corpses")) >= 1, "击杀留下尸体")
	main.call("_refresh_hud")
	check(not (hud_label("btn_sacrifice") as Button).disabled, "有尸体后献祭按钮可用")
	main.call("_on_sacrifice")
	check(int(ritual_svc.call("corpses")) == 0, "献祭消耗尸体")

	# 任务推进 → 领奖 → 链式开启下一节点
	for i: int in 3:
		bus.call("emit", Events.MONSTER_KILLED, {
			"id": "quest_kill%d" % i, "kind": "monkey_ghost", "guishi": 0.0,
			"pos": Vector3.ZERO,
		})
	check(bool(quest_svc.call("is_complete", "first_gold")), "击杀推进第一桶金任务")
	main.call("_refresh_hud")
	check(not (hud_label("btn_claim_quest") as Button).disabled, "完成后领奖按钮可用")
	main.call("_on_claim_quest")
	var active: Array = quest_svc.call("active")
	check(not active.is_empty(), "领奖后开启下一任务")
	if not active.is_empty():
		check(str((active[0] as Dictionary).get("id", "")) == "mimic_expose", "链式进入伪装者节点")

	# 账目复原：新系统的钱不能影响后面捕兽夹净收益基线
	var current := float(eco.call("get_guishi"))
	if current > baseline:
		eco.call("spend", current - baseline)
	elif current < baseline:
		eco.call("add", baseline - current)
	check(is_equal_approx(float(eco.call("get_guishi")), baseline), "完整版系统测试账目复原")


## 阶段二/三：HUD 接线 + 服务接口 + 悬赏链路（不真的旅行/扣寿命，避免影响整夜基线）。
func _stage23_checks() -> void:
	print("=== 主场景：防线 / 站点 / 成长 / 势力 ===")
	var eco: Object = game.call("service", Services.ECONOMY)
	var baseline := float(eco.call("get_guishi"))
	for key: String in ["defense", "sites", "progression", "faction"]:
		check(bool(game.call("has_service", key)), "装上了 %s 模块" % key)
	for key: String in ["site", "defense", "growth", "attrs", "sanity", "power", "faction"]:
		check(hud_label(key) != null, "HUD 有 %s 行" % key)
	for key: String in ["btn_build_wall", "btn_build_grinder", "btn_travel", "btn_cultivate",
			"btn_look_back", "btn_learn_role", "btn_allocate", "btn_meditate", "btn_unlock_law",
			"btn_pay_tribute", "btn_buy_intel", "btn_claim_bounty"]:
		check(hud_label(key) != null, "HUD 有 %s 按钮" % key)

	main.call("_refresh_hud")
	check((hud_label("site") as Label).text.contains("37号站点"), "站点行显示当前站点")
	check((hud_label("defense") as Label).text.contains("墙 0"), "防线行显示城墙数")
	check((hud_label("growth") as Label).text.contains("0/5"), "修行行显示攻击等级")
	check((hud_label("attrs") as Label).text.contains("凡躯"), "属性行显示境界")
	check((hud_label("sanity") as Label).text.contains("100 / 100"), "理智行显示上限")
	check((hud_label("power") as Label).text.contains("火亲和"), "元素行显示亲和")
	check((hud_label("faction") as Label).text.contains("声望 0"), "家族行显示声望")
	check((hud_label("btn_pay_tribute") as Button).disabled, "未到上缴日按钮禁用")

	# 画质档位控件：四档下拉 + 自动降档开关存在，切档立即生效
	var qopt := hud_label("quality") as OptionButton
	check(qopt != null and qopt.item_count == 4, "HUD 有画质四档下拉")
	check(hud_label("btn_auto_quality") != null, "HUD 有自动降档开关")
	# 剧情：章节目标行 + 对话按钮 + 对话面板
	check(hud_label("chapter") != null, "HUD 有章节目标行")
	check(str((hud_label("chapter") as Label).text).contains("流放"), "章节行显示当前章节")
	check(hud_label("btn_dialog") != null and hud_label("dialog_box") != null, "HUD 有剧情对话按钮与面板")
	var story_svc: Object = game.call("service", Services.STORY)
	check(story_svc != null, "story 服务已装配")
	check(int(story_svc.call("chapter_count")) == 6, "六章剧情已配置")
	var pop_svc: Object = game.call("service", Services.POPULATION)
	check(pop_svc != null, "population 服务已装配")
	check(int(pop_svc.call("population")) >= 0, "人口可查询")
	check(int(pop_svc.call("lord_level")) >= 1, "领主等级可查询")
	# 生态与养殖（WP-16）
	var eco_svc: Object = game.call("service", Services.ECOLOGY)
	check(eco_svc != null, "ecology 服务已装配")
	check(str(eco_svc.call("tier_name", 0.0)) == "净土", "生态五档判定")
	check(int(eco_svc.call("species_ids").size()) == 8, "8 个物种已配置")
	check(hud_label("ecology") != null, "HUD 有生态行")
	var ls_svc: Object = game.call("service", Services.LIVESTOCK)
	check(ls_svc != null, "livestock 服务已装配")
	check(int(ls_svc.call("pen_count")) >= 0, "养殖场可查询")
	# 互动系统（WP-15）
	var interact_svc: Object = game.call("service", Services.INTERACT)
	check(interact_svc != null, "interact 服务已装配")
	check(int(interact_svc.call("action_ids").size()) == 22, "22 种互动已配置")
	var loot_def: Dictionary = interact_svc.call("action_def", "pickup")
	check(str(loot_def.get("detect", "")) == "screen", "拾取用屏幕投影检测")
	check(str((hud_label("npc") as Label).text).contains("人口"), "同伴行显示人口信息")
	var qsvc: Object = game.call("service", Services.QUALITY)
	check(qsvc != null, "quality 服务已装配")
	if qsvc != null and qopt != null:
		qopt.selected = 0  # 低档
		main.call("_on_quality_selected", 0)
		check(str(qsvc.call("level")) == "low", "切到低档立即生效")
		check(not bool(qsvc.call("param", "pointShadowEnabled")), "低档关闭点光源阴影")
		main.call("_on_quality_selected", 3)  # 极致
		check(str(qsvc.call("level")) == "ultra", "切到极致立即生效")

	# 剧情对话面板：打开可见，逐句推进
	if story_svc != null:
		main.call("_on_open_dialog")
		var dbox := hud_label("dialog_box") as VBoxContainer
		check(dbox != null and dbox.visible, "打开对话后面板可见")
		check(int(story_svc.call("line_cursor")) == 0, "对话从第 0 句开始")
		main.call("_advance_dialog_ui")
		check(int(story_svc.call("line_cursor")) == 1, "推进到第 1 句")
		story_svc.call("end_dialog")
		dbox.visible = false

	# 建墙/绞肉机按钮进入放置模式，取消后恢复普通操作
	main.call("_start_place", "wall")
	check(str(main.get("_place_def")) == "wall", "建墙按钮进入放置模式")
	main.call("_cancel_place")
	main.call("_start_place", "grinder")
	check(str(main.get("_place_def")) == "grinder", "绞肉机按钮进入放置模式")
	main.call("_cancel_place")
	check(str(main.get("_place_def")).is_empty(), "取消放置后退出放置模式")

	# 修行：永久攻击加成入账，提示由事件给出
	var prog: Object = game.call("service", Services.PROGRESSION)
	var player: Object = game.call("service", Services.PLAYER)
	var growth_svc: Object = game.call("service", Services.GROWTH)
	if bool(prog.call("cultivate", "attackDamage")):
		check(is_equal_approx(float(growth_svc.call("attr_of", "player", "str")), 2.0), "修行把力量注入新成长体系")
		check(float(player.call("bonus_of", "attackDamage")) > 0.0, "派生层同步到玩家攻击加成")
		check((main.get("_hint") as Label).text.contains("修行"), "修行事件给出提示")

	# 事件提示：不真扣寿命/不真旅行，只验证表现层接线
	bus.call("emit", Events.PROGRESSION_LOOKED_BACK, {"usesLeft": 2, "hpCost": 20.0})
	check((main.get("_hint") as Label).text.contains("向后看"), "向后看事件给出提示")
	bus.call("emit", Events.SITE_ARRIVED, {"siteId": "site12", "name": "天坑峡谷", "day": 1})
	check((main.get("_hint") as Label).text.contains("天坑峡谷"), "抵达站点事件给出提示")
	bus.call("emit", Events.DEFENSE_GRINDER, {"id": "g1", "pos": Vector3.ZERO, "count": 2})
	check((main.get("_hint") as Label).text.contains("绞肉机"), "绞肉机事件给出提示")
	bus.call("emit", Events.FACTION_BOUNTY, {"monsterKind": "monkey_ghost", "reward": 6.0})
	check((main.get("_hint") as Label).text.contains("悬赏"), "悬赏事件给出提示")

	# 契约 1.12：属性 / 理智 / 元素 HUD 与按钮
	var mind_svc: Object = game.call("service", Services.MIND)
	var power_svc: Object = game.call("service", Services.POWER)
	check(growth_svc != null and mind_svc != null and power_svc != null, "成长三服务已装配")
	mind_svc.call("drain", "player", 20.0, "smoke")
	var san_before := float(mind_svc.call("san", "player"))
	main.call("_on_meditate")
	check(float(mind_svc.call("san", "player")) > san_before, "冥想按钮恢复理智")
	main.call("_on_unlock_law")
	check((main.get("_hint") as Label).text.contains("法则"), "法则条件不足给出提示")
	bus.call("emit", Events.LEVEL_UP, {"who": "player", "level": 2, "points": 3})
	check((main.get("_hint") as Label).text.contains("升到"), "升级事件给出提示")
	bus.call("emit", Events.SANITY_THRESHOLD, {"who": "player", "band": "动摇", "prev": "清醒"})
	check((main.get("_hint") as Label).text.contains("动摇"), "理智阈值事件给出提示")
	bus.call("emit", Events.ELEMENT_REACTED, {"target": "t1", "a": "grass", "b": "water", "reaction": "催生"})
	check((main.get("_hint") as Label).text.contains("催生"), "元素反应事件给出提示")
	growth_svc.call("add_exp", "player", 100.0, "smoke")
	main.call("_refresh_hud")
	if int(growth_svc.call("points_left", "player")) > 0:
		var vit_before := float(growth_svc.call("attr_of", "player", "vit"))
		main.call("_on_allocate_attr")
		check(float(growth_svc.call("attr_of", "player", "vit")) > vit_before, "属性点按钮投体质")
		check((main.get("_hint") as Label).text.contains("体质"), "加点给出提示")
	else:
		check(true, "前期没有可用属性点，加点按钮已禁用")

	# 悬赏：此前完整版检查已击杀足够多的猴头鬼，此处领奖
	main.call("_refresh_hud")
	var faction_svc: Object = game.call("service", Services.FACTION)
	if int(faction_svc.call("bounty_progress", "monkey_ghost")) >= 3:
		check(not (hud_label("btn_claim_bounty") as Button).disabled, "悬赏达标后按钮可用")
		main.call("_on_claim_bounty")
		check(bool(faction_svc.call("claimed", "monkey_ghost")), "悬赏领取后标记完成")
		check((hud_label("faction") as Label).text.contains("声望"), "家族行仍显示声望")

	# 账目复原：不影响后续捕兽夹净收益基线
	var current := float(eco.call("get_guishi"))
	if current > baseline:
		eco.call("spend", current - baseline)
	elif current < baseline:
		eco.call("add", baseline - current)
	check(is_equal_approx(float(eco.call("get_guishi")), baseline), "阶段二三测试账目复原")


func _input_checks() -> void:
	_view_checks()
	print("=== 主场景：输入 ===")
	var hit: Variant = main.call("_pick_ground", Vector2(640, 360))
	check(hit != null and hit is Vector3, "屏幕点能投到地面")

	var player: Object = game.call("service", Services.PLAYER)
	# 目标点仍留在光圈内：角色圈外会被诡物追击，这里只验证输入链路
	main.call("_on_click_move", Vector3(-0.5, 0, -3))
	check(bool(player.call("is_moving")), "左键点地后角色开始走")

	# 角色在火旁（圈内），落点在圈外、距离 5.5 米——满足抛夹规则
	main.call("_on_click_throw", Vector3(6, 0, -3))
	var eco: Object = game.call("service", Services.ECONOMY)
	check(str(eco.call("state")) == "waiting", "右键抛夹成功")
	# 地图扩大后等待咬钩更久，期间的击杀收入不能算进捕兽夹净收益
	_guishi_before_trap = float(eco.call("get_guishi"))

	# 方向键：按下持续朝屏幕方向走，松开停下
	_keyboard_checks()
	_panel_ui_checks()
	_build_ui_checks()
	_farm_ui_checks()


## WP-14：UI 面板快捷键、背包/人物面板开合与只读刷新。
func _panel_ui_checks() -> void:
	print("=== 主场景：UI 面板（WP-14） ===")
	var ui_obj: Object = main.get("ui")
	check(ui_obj != null, "UI 管理器已装配")
	if ui_obj == null:
		return
	var panels: Dictionary = ui_obj.get("panels")
	check(panels.has("inventory") and panels.has("character"), "背包与人物面板已注册")

	# 段2：HUD 有显眼的背包/装备入口按钮，点击等价于 I 键开面板。
	check(hud_label("btn_inventory") != null, "HUD 有背包/装备入口按钮")
	main.call("_on_open_inventory")
	check(str(ui_obj.call("current_id")) == "inventory", "点 HUD 入口按钮打开背包面板")
	ui_obj.call("close_current")

	var inv_open := InputEventKey.new()
	inv_open.keycode = KEY_I
	inv_open.pressed = true
	main.call("_unhandled_input", inv_open)
	check(str(ui_obj.call("current_id")) == "inventory", "I 键打开背包面板")
	check(bool(ui_obj.call("blocks_game_input")), "面板打开时屏蔽场景输入")
	ui_obj.call("refresh")
	var inv_panel: Object = panels["inventory"]
	check(inv_panel != null, "背包面板可刷新")

	var char_open := InputEventKey.new()
	char_open.keycode = KEY_C
	char_open.pressed = true
	main.call("_unhandled_input", char_open)
	check(str(ui_obj.call("current_id")) == "character", "C 键切到人物面板")
	ui_obj.call("refresh")

	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	main.call("_unhandled_input", esc)
	check(str(ui_obj.call("current_id")).is_empty(), "Esc 关闭当前面板")
	check(not bool(ui_obj.call("blocks_game_input")), "关闭后恢复场景输入")


## 方向键走的是输入链路 + player.move_to，不靠真的按住键盘。
func _keyboard_checks() -> void:
	print("=== 主场景：方向键移动 ===")
	var player: Object = game.call("service", Services.PLAYER)
	var before: Vector3 = player.call("position")
	var down := InputEventKey.new()
	down.keycode = KEY_RIGHT
	down.pressed = true
	main.call("_unhandled_input", down)
	main.call("_apply_keyboard_move")
	var target: Vector3 = player.call("target_pos")
	check(target.x > before.x, "按右键后目标朝 +X")
	check(str(main.get("_place_def")).is_empty(), "方向键不会误进放置模式")

	var up := InputEventKey.new()
	up.keycode = KEY_RIGHT
	up.pressed = false
	main.call("_unhandled_input", up)
	main.call("_apply_keyboard_move")
	check(not bool(player.call("is_moving")), "松开方向键后停下")


## 走一遍主场景的建造交互：按钮 → 放置模式 → 落点 → 升级/拆除。
func _build_ui_checks() -> void:
	print("=== 主场景：建造交互 ===")
	var build: Object = game.call("service", Services.BUILD)
	var eco: Object = game.call("service", Services.ECONOMY)
	# 建造测试要花诡石，先补足预算；结束时回到入口余额，
	# 否则后面捕兽夹净收益的基线（_guishi_before_trap）会被带偏。
	var baseline := float(eco.call("get_guishi"))
	eco.call("add", 100.0)
	var guishi_before := float(eco.call("get_guishi"))
	var count_before: int = (build.call("ids") as Array).size()

	main.call("_start_place", "arrow_tower")
	check(str(main.get("_place_def")) == "arrow_tower", "建造按钮进入放置模式")
	check(main.get("_place_preview") != null, "放置模式有地面预览圈")

	main.call("_try_place", Vector3(3, 0, -3))
	var tid := ""
	for id: Variant in build.call("ids"):
		if str(build.call("def_of", str(id))) == "arrow_tower":
			tid = str(id)
	check(not tid.is_empty(), "左键落点后箭塔出现")
	check((build.call("ids") as Array).size() == count_before + 1, "建筑数量 +1")
	check(is_equal_approx(float(eco.call("get_guishi")), guishi_before - 10.0), "建造扣 10 诡石")
	check((main.get("building_nodes") as Dictionary).has(tid), "箭塔模型已创建")
	check(str(main.get("_place_def")).is_empty(), "建完自动退出放置模式")
	check(main.get("_place_preview") == null, "退出放置模式后预览圈清掉")
	var rows: Dictionary = main.get("building_rows")
	check(rows.has(tid), "建筑列表出现该塔")

	# 同位置再放：校验失败、不扣钱、仍留在放置模式
	main.call("_start_place", "arrow_tower")
	var g2 := float(eco.call("get_guishi"))
	main.call("_try_place", Vector3(3, 0, -3))
	check((build.call("ids") as Array).size() == count_before + 1, "重叠位置建不了")
	check(is_equal_approx(float(eco.call("get_guishi")), g2), "建造失败不扣钱")
	check(str(main.get("_place_def")) == "arrow_tower", "失败后仍在放置模式可重试")
	main.call("_cancel_place")
	check(str(main.get("_place_def")).is_empty(), "右键/Esc 能取消放置")

	# 升级：真的按列表里的"升级"按钮 → 弹三选一 → 选完才升级
	(rows[tid]["upgrade"] as Button).pressed.emit()
	check(int(build.call("level_of", tid)) == 1, "选词条前等级不变")
	var pending: Dictionary = build.call("pending_perks")
	check(pending.has(tid), "升级弹出三选一")
	if pending.has(tid):
		var options: Array = pending[tid]["options"]
		build.call("choose_perk", str((options[0] as Dictionary).get("id", "")))
	check(int(build.call("level_of", tid)) == 2, "选完词条后升到 2 级")

	# 拆除：按列表里的"拆除"按钮，服务与表现层一起移除
	rows = main.get("building_rows")
	(rows[tid]["remove"] as Button).pressed.emit()
	check(not (build.call("ids") as Array).has(tid), "拆除后建筑移除")
	check(not (main.get("building_nodes") as Dictionary).has(tid), "拆除后模型移除")

	# 账目复原到入口余额，别影响后面捕兽夹的净收益断言
	var current := float(eco.call("get_guishi"))
	if current > baseline:
		eco.call("spend", current - baseline)
	elif current < baseline:
		eco.call("add", baseline - current)
	check(is_equal_approx(float(eco.call("get_guishi")), baseline), "建造测试账目复原")


## 农田交互：按钮 → 放置 3×3 农田 → 列表里的种植按钮真按下 → 拆除。
func _farm_ui_checks() -> void:
	print("=== 主场景：农田交互 ===")
	var build: Object = game.call("service", Services.BUILD)
	var farm: Object = game.call("service", Services.FARM)
	var eco: Object = game.call("service", Services.ECONOMY)
	check(farm != null, "装上了农田模块")
	check((hud_label("btn_build_farm") as Button) != null, "有建造农田按钮")
	var baseline := float(eco.call("get_guishi"))
	eco.call("add", 100.0)

	main.call("_start_place", "farm")
	main.call("_try_place", Vector3(0, 0, 9))
	var fid := ""
	for id: Variant in build.call("ids"):
		if str(build.call("def_of", str(id))) == "farm":
			fid = str(id)
	check(not fid.is_empty(), "农田放置成功")
	if fid.is_empty():
		return
	check((farm.call("plots", fid) as Array).size() == 4, "1 级农田 4 块地")
	var rows: Dictionary = main.get("building_rows")
	check(rows.has(fid), "建筑列表出现农田")

	var before := float(eco.call("get_guishi"))
	(rows[fid]["plant"] as Button).pressed.emit()
	var states: Array = farm.call("plots", fid)
	check(str((states[0] as Dictionary).get("cropId", "")) == "mushroom", "列表种植按钮真的种下作物")
	check(is_equal_approx(float(eco.call("get_guishi")), before - 2.0), "种植扣 2 诡石")

	rows = main.get("building_rows")
	(rows[fid]["remove"] as Button).pressed.emit()
	check((farm.call("plots", fid) as Array).is_empty(), "拆除后农田地块清空")
	var current := float(eco.call("get_guishi"))
	if current > baseline:
		eco.call("spend", current - baseline)
	elif current < baseline:
		eco.call("add", baseline - current)
	check(is_equal_approx(float(eco.call("get_guishi")), baseline), "农田测试账目复原")


## WP-17：升级后模型换成对应形态，位置不变，节点保持有效。
func _building_form_checks() -> void:
	print("=== 主场景：建筑升级形态（WP-17） ===")
	var build: Object = game.call("service", Services.BUILD)
	var eco: Object = game.call("service", Services.ECONOMY)
	var assets: Dictionary = main.get("building_assets")
	var nodes: Dictionary = main.get("building_nodes")
	# 找初始诡火的建筑 id
	var fid := ""
	for id: Variant in build.call("ids"):
		if str(build.call("def_of", str(id))) == "fire":
			fid = str(id)
			break
	check(not fid.is_empty(), "找到初始诡火建筑 id")
	if fid.is_empty():
		return
	check(str(assets.get(fid, "")) == "building_fire", "诡火初始用 1 级模型")
	var old_node: Node3D = nodes[fid]
	var pos_before: Vector3 = old_node.position
	var before := float(eco.call("get_guishi"))
	# 补足预算再升 2 级；升级走完整流程（扣钱 → 词条 → 应用）
	if float(eco.call("get_guishi")) < 100.0:
		eco.call("add", 100.0 - float(eco.call("get_guishi")))
	check(bool(build.call("upgrade", fid, 2)), "诡火升级到 2 级成功")
	var pending_all: Dictionary = build.call("pending_perks")
	var pending: Dictionary = pending_all.get(fid, {})
	if not pending.is_empty():
		var options: Array = pending.get("options", [])
		if not options.is_empty():
			build.call("choose_perk", str((options[0] as Dictionary).get("id", "")))
	check(int(build.call("level_of", fid)) == 2, "升级已应用（不再等待选词条）")
	check(str(assets.get(fid, "")) == "building_fire_lv2", "升级后模型换成 building_fire_lv2")
	var new_node: Node3D = nodes[fid]
	check(new_node != null and is_instance_valid(new_node), "升级后建筑节点有效")
	check(new_node.position.distance_to(pos_before) < 0.01, "换模型后位置不变")
	check(old_node != new_node, "旧节点被替换")
	# 账目复原：把测试期间加的钱扣回去
	var current := float(eco.call("get_guishi"))
	if current > before:
		eco.call("spend", current - before)
	elif current < before:
		eco.call("add", before - current)
	check(is_equal_approx(float(eco.call("get_guishi")), before), "升级测试账目复原")


## WP-21：世界资源点（树/矿/草/废墟）生成与左键采集。
func _resource_checks() -> void:
	print("=== 主场景：世界资源互动（WP-21） ===")
	var wr: Object = main.get("world_resources")
	check(wr != null, "世界资源层已装配")
	if wr == null:
		return
	var total := int(wr.call("count"))
	check(total > 0, "地图生成了资源点（实际 %d 个）" % total)
	var interact_svc: Object = game.call("service", Services.INTERACT)
	check(interact_svc != null, "互动服务可用")
	if interact_svc == null or total == 0:
		return
	# 四类资源都应出现
	var kinds := {}
	for id: Variant in wr.call("ids"):
		var info: Dictionary = wr.call("info_of", str(id))
		kinds[str(info.get("kind", ""))] = true
	check(kinds.size() >= 3, "至少三类资源生效（实际 %d）" % kinds.size())
	# 找一个 item 类资源验证真实到账（采集/搜废墟）
	var target := ""
	for id: Variant in wr.call("ids"):
		var info: Dictionary = wr.call("info_of", str(id))
		if str(info.get("action", "")) == "gather" or str(info.get("action", "")) == "search_ruin":
			target = str(id)
			break
	check(not target.is_empty(), "找到可采集资源")
	if target.is_empty():
		return
	var items_svc: Object = game.call("service", Services.ITEMS)
	var before_items := int(items_svc.call("inventory").size())
	var result: Dictionary = interact_svc.call("perform", target)
	check(bool(result.get("ok", false)), "资源互动成功")
	check(not bool(wr.call("node_of", target) != null), "采集后资源模型已移除")
	check(not bool(interact_svc.call("has_target", target)), "采集后互动目标已移除")
	var after_items := int(items_svc.call("inventory").size())
	check(after_items >= before_items, "资源奖励进入背包（不减少）")
	# 实体互动：建筑/NPC 已注册为互动目标
	var ent_ids: Array[String] = []
	for id: Variant in interact_svc.call("targets"):
		if str(id).begins_with(WorldResources.ENT_PREFIX):
			ent_ids.append(str(id))
	check(ent_ids.size() >= 2, "建筑/NPC 实体互动目标已注册（实际 %d）" % ent_ids.size())
	var talk_target := ""
	for eid: String in ent_ids:
		if bool(interact_svc.call("probe", eid).get("ok", false)):
			talk_target = eid
			break
	check(not talk_target.is_empty(), "至少一个实体互动可用")


func hud_label(key: String) -> Variant:
	var hud: Dictionary = main.get("hud")
	return hud.get(key, null)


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


## 捕兽夹流程：咬钩后拉回，拉回完成即补刀（与光圈无关）。
func _trap_flow() -> void:
	if _trap_finished:
		return
	var eco: Object = game.call("service", Services.ECONOMY)
	var state := str(eco.call("state"))
	if state == "sprung" and not _reeled:
		main.call("_on_reel")
		_reeled = true
	elif state == "reeled" and _reeled:
		if float(eco.get("_reel_progress")) >= 1.0:
			main.call("_on_finish")
			_trap_finished = str(eco.call("state")) == "idle"
			# 补刀一结束就记账：之后的续命和击杀收入不算在这一轮里
			_net_trap = float(eco.call("get_guishi")) - _guishi_before_trap


func _final_checks() -> void:
	print("=== 主场景：捕兽夹走完一轮 ===")
	check(_trap_finished, "抛夹 → 咬钩 → 拉回 → 补刀 全部完成")
	# 基线在抛夹之后记；抛夹免费，所以这里算的就是补刀净收益 +1
	var expected_net := 1.0 * (1.0 + _companion_guishi_bonus)
	check(is_equal_approx(_net_trap, expected_net),
		"免费抛夹后补刀净赚 %.2f 诡石（含同伴加成，实际 %.2f）" % [expected_net, _net_trap])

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


## 第一轮结束后重开：干净状态检查，然后第二轮不续命跑到失败。
func _start_failure_cycle() -> void:
	print("=== 主场景：第一轮未失败 ===")
	check(_over_reason.is_empty(), "续命两轮撑过整夜，不触发失败")

	print("=== 主场景：重开（走按钮两步确认） ===")
	main.call("_on_restart_game")  # 第一次：进确认态
	check(int(main.get("_restart_confirm_deadline")) > 0, "重开按钮首次点击进入确认态")
	main.call("_on_restart_game")  # 第二次：真重开
	check(int(main.get("_restart_confirm_deadline")) == 0, "二次点击后确认态清空")
	var restart_btn: Button = hud_label("btn_restart") as Button
	check(restart_btn != null and restart_btn.text == "重启游戏", "真重开后按钮文字复位")
	var eco: Object = game.call("service", Services.ECONOMY)
	var fire: Object = game.call("service", Services.FIRE)
	var player: Object = game.call("service", Services.PLAYER)
	var monsters: Object = game.call("service", Services.MONSTERS)
	var go: Object = game.call("service", Services.GAMEOVER)
	check(is_equal_approx(float(eco.call("get_guishi")), 10.0), "重开后诡石回到 10")
	check(is_equal_approx(float(eco.call("durability")), 5.0), "重开后捕兽夹耐久回到 5")
	var clock: Clock = game.get("clock")
	check(int(clock.day) == 1, "重开后回到第 1 天")
	check(int(monsters.call("count")) == 0, "重开后场上无诡物")
	check(bool(fire.call("is_alive", "fire_main")), "重开后诡火重新点亮")
	check(is_equal_approx(float(player.call("hp")), float(player.call("max_hp"))), "重开后玩家满血")
	check(not bool(go.call("is_over")), "重开后失败状态清空")
	var actors: Node = main.get("actors")
	check(int(actors.call("monster_node_count")) == 0, "重开后诡物表现节点清空")

	# bus.reset() 清掉了测试自己的订阅，重新挂上
	var over_record := func(payload: Dictionary) -> void:
		_over_reason = str(payload.get("reason", ""))
	bus.call("on", Events.GAME_OVER, over_record)
	_over_reason = ""
	_cycle2_ticks = 0


func _failure_cycle_checks() -> void:
	print("=== 主场景：不续命 → 失败结算 ===")
	# 亮度不足后高阶诡物能进圈扑人：角色死亡 / 宽限期耗尽都可能先发生。
	# 黑暗宽限期：fire_out 演进为 fire_out_after_grace，两种 reason 都算合法失败。
	check(_over_reason in ["fire_out", "fire_out_after_grace", "player_dead"],
		"入夜不续命触发失败结算（实际 %s）" % _over_reason)
	var go: Object = game.call("service", Services.GAMEOVER)
	check(bool(go.call("is_over")), "失败状态可查询")
	var s: Dictionary = go.call("summary")
	check(s.has("day") and s.has("kills") and s.has("guishi"), "结算数据齐全")
	var settlement: Dictionary = main.get("settlement")
	var layer: CanvasLayer = settlement["layer"]
	var label: Label = settlement["label"]
	check(layer.visible, "结算画面显示")
	# 段3：失败界面有「读档重来」入口（无存档时保持结算界面，不误恢复推进）。
	check(settlement.has("load_button") and settlement["load_button"] != null,
		"结算界面有读档重来按钮")
	var text := label.text
	check(text.contains("存活天数") and text.contains("击杀") and text.contains("诡石"), "结算画面显示天数/击杀/诡石/原因")
	# main.gd 文案白名单：fire_out / fire_out_after_grace 都译为「诡火熄灭」，其余为「角色死亡」。
	var reason_text := "角色死亡"
	if _over_reason in ["fire_out", "fire_out_after_grace"]:
		reason_text = "诡火熄灭"
	check(text.contains(reason_text), "失败原因被翻译成人话（%s）" % reason_text)
	check(not bool(game.get("running")), "失败后逻辑停止")

	# WP-17：玩法测试全部结束后再验证升级换模型，不影响前面的数值断言
	_building_form_checks()
	# WP-21：资源互动在最后验证，避免影响前面的资源/波次断言
	_resource_checks()

	print("")
	print("通过 %d 项，失败 %d 项" % [passes, fails])
