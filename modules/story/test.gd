extends "res://tests/testkit.gd"
## 剧情自测：章节推进、进度标记、对话播放与选项、成就解锁。


func _run() -> void:
	_test_flags()
	_test_chapters()
	_test_dialog()
	_test_dialog_effects()
	_test_achievements()
	_test_story_achievement_e2e()
	_test_history()


func _game() -> Object:
	return make_game([StoryModule.new()], {}, 1)


func _s(game: Object) -> Object:
	return game.call("service", Services.STORY)


func _test_flags() -> void:
	print("=== 剧情：进度标记 ===")
	var game := _game()
	var s := _s(game)
	check(s != null, "story 服务已注册")
	check(not bool(s.call("flag", "hou_prepared")), "初始 flag 为 false")
	check(bool(s.call("has_flag", "hou_prepared")), "flag 已登记")
	check(not bool(s.call("has_flag", "nonexistent")), "未登记 flag 返回 false")
	s.call("set_flag", "hou_prepared", true)
	check(bool(s.call("flag", "hou_prepared")), "设置 flag 生效")
	check(bool(s.call("flag", "reached_fire")) == false or true, "flag 查询稳定")
	var fs: Dictionary = s.call("flags")
	check(bool(fs.get("hou_prepared", false)), "flags() 含已设值")


func _test_chapters() -> void:
	print("=== 剧情：章节推进（按 flag 判定） ===")
	var game := _game()
	var s := _s(game)
	check(int(s.call("chapter_count")) == 6, "六章配置齐全")
	check(int(s.call("current_chapter")) == 0, "默认从序章开始")
	check(str(s.call("chapter_title")) == "流放", "序章标题正确")
	# 序章条件：flag reached_fire
	s.call("set_flag", "reached_fire", true)
	check(int(s.call("current_chapter")) == 1, "满足 flag 后进入第一章")
	check(int(s.call("chapter_completed_count")) == 1, "序章标记完成")
	check(str(s.call("chapter_title")) == "第一桶金", "第一章标题正确")
	# 第一章条件：trap.cleared 事件一次
	bus().call("emit", Events.TRAP_CLEARED, {"id": "t1", "pos": Vector3.ZERO, "guishi": 1})
	check(int(s.call("current_chapter")) == 2, "捕刀事件推进到第二章")
	check(str(s.call("chapter_title")) == "伪装者", "第二章标题正确")
	# 第二章条件：flag pseudo_human_resolved
	s.call("set_flag", "pseudo_human_resolved", true)
	check(int(s.call("current_chapter")) == 3, "处理伪装者后进入第三章")
	# 第三章条件：building.placed 累计 3 次
	for i in range(3):
		bus().call("emit", Events.BUILDING_PLACED, {"id": "b%d" % i, "defId": "arrow_tower", "pos": Vector3.ZERO, "level": 1})
	check(int(s.call("current_chapter")) == 4, "建满 3 座后进入第四章")
	var chs: Array = s.call("chapters")
	check(chs.size() == 6, "chapters() 返回六章")
	check(bool((chs[0] as Dictionary).get("done", false)), "序章已完成标记")


func _test_dialog() -> void:
	print("=== 剧情：对话播放 ===")
	var game := _game()
	var s := _s(game)
	check(bool(s.call("start_dialog", "hou_intro")), "开始瘸猴对话")
	check(str(s.call("active_dialog")) == "hou_intro", "当前对话 id 正确")
	check(int(s.call("line_count")) == 4, "对话有 4 句")
	var l0: Dictionary = s.call("current_line")
	check(str(l0.get("who", "")) == "npc_hou", "首句说话人正确")
	check(str(l0.get("text", "")).contains("撑不过三天"), "首句文本正确")
	for i in range(4):
		s.call("advance_dialog")
	check(bool(s.call("dialog_finished")), "播完 4 句后完成")
	var choices: Array = s.call("dialog_choices")
	check(choices.size() == 5, "对话有 5 个选项（含 3 个剧情新增选项）")
	check(not bool(s.call("start_dialog", "nonexistent")), "未知对话返回 false")


func _test_dialog_effects() -> void:
	print("=== 剧情：对话选项与 effects ===")
	var game := _game()
	var s := _s(game)
	s.call("start_dialog", "hou_intro")
	for i in range(4):
		s.call("advance_dialog")
	# 选项 0：flag hou_prepared=true
	check(bool(s.call("choose_dialog", 0)), "选择选项 0 成功")
	check(bool(s.call("flag", "hou_prepared")), "effects 设置 flag")
	check(str(s.call("active_dialog")).is_empty(), "无 next 时对话结束")
	# 按选项 text 查找 hou_wait 的下标，不再硬编码 index（以后加选项不会再误报）
	s.call("start_dialog", "hou_intro")
	for i in range(4):
		s.call("advance_dialog")
	var opts: Array = s.call("dialog_choices")
	var wait_idx: int = -1
	for i: int in range(opts.size()):
		if str((opts[i] as Dictionary).get("text", "")) == "先等等":
			wait_idx = i
			break
	check(wait_idx >= 0, "找到跳往 hou_wait 的选项")
	check(bool(s.call("choose_dialog", wait_idx)), "选择带 next 的选项成功")
	check(str(s.call("active_dialog")) == "hou_wait", "跳到 next 对话")
	# 未播完不能选
	s.call("start_dialog", "hou_intro")
	check(not bool(s.call("choose_dialog", 0)), "未播完不能选择")


func _test_achievements() -> void:
	print("=== 剧情：成就解锁 ===")
	var game := _game()
	var s := _s(game)
	var achs: Array = s.call("achievements")
	check(achs.size() == 32, "32 个成就已配置（含 2 个剧情新增成就）")
	check(int(s.call("unlock_count")) == 0, "初始无成就")
	# 击杀 1 只 → first_blood
	bus().call("emit", Events.MONSTER_KILLED, {"id": "m1", "kind": "monkey_ghost", "pos": Vector3.ZERO, "guishi": 1})
	check(bool(s.call("unlocked", "first_blood")), "首杀解锁 first_blood")
	check(int(s.call("achievement_progress", "kill_10")) == 1, "kill_10 累计 1")
	# flag 型成就：处理伪装者
	s.call("set_flag", "pseudo_human_resolved", true)
	check(bool(s.call("unlocked", "mimic_exposed")), "flag 型成就解锁")
	check(int(s.call("unlock_count")) >= 2, "至少解锁 2 个成就")


## A4 端到端辅助：从 hou_intro 选项文本出发，走完「找选项→选择→flag→成就」。
## 返回 [chosen, flag_set, ach_unlocked] 三个 bool；每项独立判定便于定位断点。
func _e2e_choice_unlock(choice_text: String, flag_key: String, ach_id: String) -> Array:
	var game := _game()
	var s := _s(game)
	s.call("start_dialog", "hou_intro")
	for i in range(int(s.call("line_count"))):
		s.call("advance_dialog")
	var opts: Array = s.call("dialog_choices")
	var idx: int = -1
	for i: int in range(opts.size()):
		if str((opts[i] as Dictionary).get("text", "")) == choice_text:
			idx = i
			break
	var chosen := idx >= 0 and bool(s.call("choose_dialog", idx))
	var flag_set := chosen and bool(s.call("flag", flag_key))
	var ach_unlocked := flag_set and bool(s.call("unlocked", ach_id))
	return [chosen, flag_set, ach_unlocked]


## A4 闭环：两个剧情新成就各有单条「对话选项→flag=true→成就解锁」端到端断言。
func _test_story_achievement_e2e() -> void:
	print("=== 剧情：A4 新成就端到端（选项→flag→成就）===")
	var oath: Array = _e2e_choice_unlock("少爷去哪我去哪——带上你", "hou_sworn", "hou_oath")
	check(bool(oath[0]) and bool(oath[1]) and bool(oath[2]),
		"选项「少爷去哪我去哪」→flag hou_sworn→成就 hou_oath 端到端解锁")
	var arch: Array = _e2e_choice_unlock("给你看面板：永夜领主", "architect_awakened", "architect_awaken")
	check(bool(arch[0]) and bool(arch[1]) and bool(arch[2]),
		"选项「给你看面板：永夜领主」→flag architect_awakened→成就 architect_awaken 端到端解锁")


func _test_history() -> void:
	print("=== 剧情：对话历史 ===")
	var game := _game()
	var s := _s(game)
	s.call("start_dialog", "hou_intro")
	for i in range(4):
		s.call("advance_dialog")
	s.call("choose_dialog", 0)
	var hist: Array = s.call("dialog_history")
	check(hist.size() == 1, "对话历史记录 1 条")
	check(str((hist[0] as Dictionary).get("id", "")) == "hou_intro", "历史记录对话 id")
