extends "res://tests/testkit.gd"
## 音频模块自测：五条总线、事件映射、3D 衰减、并发上限、BGM、理智与燃料提示。

func _run() -> void:
	_test_buses_and_volume()
	_test_event_mapping()
	_test_3d_attenuation()
	_test_concurrency()
	_test_bgm()
	_test_sanity_and_fuel()


func _audio_game(fuel_ratio: float = 1.0, tweak: Dictionary = {}) -> Object:
	var cfg: Dictionary = {
		"buses": ["Master", "BGM", "SFX", "UI", "Ambient"],
		"volumes": {"Master": 0.9, "BGM": 0.5, "SFX": 0.8, "UI": 0.7, "Ambient": 0.6},
		"maxConcurrent": 3,
		"sfxTtl": 1.0,
		"crossfade": 1.5,
		"listenerDistance": 0.0,
		"refDistance": 6.0,
		"maxDistance": 48.0,
		"muffleStart": 12.0,
		"muffleEnd": 40.0,
		"fuelWarnRatio": 0.25,
		"sounds": {
			"build_place": {"file": "res://assets/audio/sfx/build_place.wav", "bus": "SFX", "loop": false},
			"tower_fire": {"file": "res://assets/audio/sfx/tower_fire.wav", "bus": "SFX", "loop": false},
			"monkey_ghost_cry": {"file": "res://assets/audio/sfx/monkey_ghost_cry.wav", "bus": "SFX", "loop": false},
			"fire_low": {"file": "res://assets/audio/sfx/fire_low.wav", "bus": "SFX", "loop": true},
			"rain": {"file": "res://assets/audio/sfx/rain.wav", "bus": "Ambient", "loop": true},
			"wind": {"file": "res://assets/audio/sfx/wind.wav", "bus": "Ambient", "loop": true},
			"heartbeat": {"file": "res://assets/audio/sfx/heartbeat.wav", "bus": "Ambient", "loop": true},
			"tinnitus": {"file": "res://assets/audio/sfx/tinnitus.wav", "bus": "Ambient", "loop": true},
			"whisper": {"file": "res://assets/audio/sfx/whisper.wav", "bus": "Ambient", "loop": true},
			"ui_upgrade": {"file": "res://assets/audio/sfx/ui_upgrade.wav", "bus": "UI", "loop": false},
			"distant_wave": {"file": "res://assets/audio/sfx/distant_wave.wav", "bus": "Ambient", "loop": false},
			"day_change": {"file": "res://assets/audio/sfx/day_change.wav", "bus": "Ambient", "loop": false},
			"night_change": {"file": "res://assets/audio/sfx/night_change.wav", "bus": "Ambient", "loop": false},
			"fire_out": {"file": "res://assets/audio/sfx/fire_out.wav", "bus": "SFX", "loop": false}
		},
		"eventSfx": {
			"building.placed": "build_place", "tower.fired": "tower_fire",
			"monster.killed": "tower_fire", "player.hurt": "tower_fire",
			"fire.extinguished": "fire_out", "wave.started": "distant_wave",
			"day.started": "day_change", "night.started": "night_change",
			"level.up": "ui_upgrade", "law.unlocked": "ui_upgrade"
		},
		"monsterCry": {"monkey_ghost": "monkey_ghost_cry"},
		"phaseBgm": {"day": "bgm_day", "dusk": "bgm_dusk", "night": "bgm_night"},
		"bossBgm": "bgm_boss",
		"bgm": {
			"bgm_day": {"file": "res://assets/audio/bgm/bgm_day.wav", "loop": true},
			"bgm_dusk": {"file": "res://assets/audio/bgm/bgm_dusk.wav", "loop": true},
			"bgm_night": {"file": "res://assets/audio/bgm/bgm_night.wav", "loop": true},
			"bgm_boss": {"file": "res://assets/audio/bgm/bgm_boss.wav", "loop": true}
		},
		"sanitySfx": {"清醒": "", "动摇": "heartbeat", "幻觉": "tinnitus", "恐慌": "whisper"}
	}
	for key: String in tweak.keys():
		cfg[key] = tweak[key]
	var fire := FakeFire.new()
	fire.add_fire("f1", Vector3.ZERO, 4.0)
	(fire.fires["f1"] as Dictionary)["fuel"] = 4.0 * fuel_ratio
	return make_game([AudioModule.new()], {"fire": fire}, 1, {"audio": cfg})


func _audio(game: Object) -> Object:
	return game.call("service", Services.AUDIO)


func _names(calls: Array[Dictionary]) -> Array[String]:
	var out: Array[String] = []
	for c: Dictionary in calls:
		out.append(str(c.get("name", "")))
	return out


func _test_buses_and_volume() -> void:
	print("=== 音频：五条总线与音量 ===")
	var game := _audio_game()
	var audio := _audio(game)
	check(audio != null, "audio 服务已注册")
	var buses: Array[String] = audio.call("buses")
	check(buses.size() == 5, "五条总线")
	check(buses.has("Master") and buses.has("BGM") and buses.has("SFX") and buses.has("UI") and buses.has("Ambient"),
		"总线名齐全")
	for bus_name: String in buses:
		check(AudioServer.get_bus_index(bus_name) >= 0, "AudioServer 有总线 %s" % bus_name)
	check(is_equal_approx(float(audio.call("volume_of", "Master")), 0.9), "默认主音量 0.9")
	check(bool(audio.call("set_volume", "BGM", 0.3)), "设置 BGM 音量成功")
	check(is_equal_approx(float(audio.call("volume_of", "BGM")), 0.3), "BGM 音量变 0.3")
	check(not bool(audio.call("set_volume", "Nope", 0.5)), "未知总线设置失败")
	check(not bool(audio.call("play_sfx", "not_exist")), "未知音效不播放")


func _test_event_mapping() -> void:
	print("=== 音频：事件映射与 JSON 驱动 ===")
	var game := _audio_game()
	var audio := _audio(game)
	bus().call("emit", Events.BUILDING_PLACED, {"id": "b1", "defId": "fire", "pos": Vector3.ZERO, "level": 1})
	bus().call("emit", Events.TOWER_FIRED, {"id": "t1", "defId": "arrow_tower", "pos": Vector3.ZERO, "targetId": "m1"})
	bus().call("emit", Events.MONSTER_SPAWNED, {"id": "m1", "kind": "monkey_ghost", "pos": Vector3.ZERO})
	var names := _names(audio.call("sfx_calls"))
	check(names.has("build_place"), "building.placed → build_place")
	check(names.has("tower_fire"), "tower.fired → tower_fire")
	check(names.has("monkey_ghost_cry"), "不同诡物用不同叫声")
	check(not names.has("monster_spawned"), "动态键不会当成音效名")

	# 改 JSON 映射就能换音效，不改代码（重新装配实例模拟重新读配置）
	var mapping: Dictionary = (game.call("service", Services.AUDIO) as Object).get("_event_sfx").duplicate()
	mapping["building.placed"] = "ui_upgrade"
	var game2 := _audio_game(1.0, {"eventSfx": mapping})
	var audio2 := _audio(game2)
	bus().call("emit", Events.BUILDING_PLACED, {"id": "b2", "defId": "fire", "pos": Vector3.ZERO, "level": 1})
	check(_names(audio2.call("sfx_calls")).has("ui_upgrade"), "改配置后映射跟着变")


func _test_3d_attenuation() -> void:
	print("=== 音频：3D 距离衰减与闷响 ===")
	var game := _audio_game()
	var audio := _audio(game)
	check(is_equal_approx(float(audio.call("gain_at", Vector3.ZERO)), 1.0), "贴脸满音量")
	var mid := float(audio.call("gain_at", Vector3(27, 0, 0)))
	check(mid > 0.0 and mid < 1.0, "中距离衰减（%.2f）" % mid)
	check(is_equal_approx(float(audio.call("gain_at", Vector3(60, 0, 0))), 0.0), "超距听不见")
	check(is_equal_approx(float(audio.call("muffle_at", Vector3(6, 0, 0))), 0.0), "近处不闷")
	check(float(audio.call("muffle_at", Vector3(30, 0, 0))) > 0.0, "远处变闷")
	check(is_equal_approx(float(audio.call("muffle_at", Vector3(60, 0, 0))), 1.0), "极远处全闷")

	# 带位置的音效调用要把 gain/muffle 写进载荷
	audio.call("play_sfx", "build_place", Vector3(60, 0, 0))
	var calls: Array[Dictionary] = audio.call("sfx_calls")
	var last: Dictionary = calls[calls.size() - 1]
	check(is_equal_approx(float(last.get("gain", -1.0)), 0.0), "圈外诡物声音更小")
	check(is_equal_approx(float(last.get("muffle", -1.0)), 1.0), "圈外诡物声音更闷")

	# 生产参数用例：listenerDistance=42（相机基准），不能被 0 的夹具遮蔽。
	var prod := _audio_game(1.0, {"listenerDistance": 42.0})
	var pa := _audio(prod)
	var near := float(pa.call("gain_at", Vector3.ZERO))
	check(near > 0.0 and near < 1.0, "生产配置 42m 基准下近处可听见但不满音量（%.2f）" % near)
	check(is_equal_approx(float(pa.call("gain_at", Vector3(10, 0, 0))), 0.0),
		"生产配置 10m 处已超距")


func _test_concurrency() -> void:
	print("=== 音频：并发上限 ===")
	var game := _audio_game()
	var audio := _audio(game)
	for i: int in range(3):
		check(bool(audio.call("play_sfx", "build_place")), "第 %d 个音效可播放" % (i + 1))
	check(not bool(audio.call("play_sfx", "build_place")), "超过 3 个并发被拒绝")
	check(int(audio.call("active_count")) == 3, "活跃音效 3 个")
	# 循环音效不占并发槽
	check(bool(audio.call("play_sfx", "rain")), "循环音效不受并发上限影响")
	game.call("step", 1.1)
	check(int(audio.call("active_count")) == 0, "TTL 过后释放并发槽")
	check(bool(audio.call("play_sfx", "build_place")), "释放后又能播放")


func _test_bgm() -> void:
	print("=== 音频：BGM 按时段切换与交叉淡入 ===")
	var game := _audio_game()
	var audio := _audio(game)
	check(is_equal_approx(float(audio.call("crossfade")), 1.5), "交叉淡入 1.5 秒")
	bus().call("emit", Events.PHASE_CHANGED, {"phase": "day", "day": 1})
	check(str(audio.call("current_bgm")) == "bgm_day", "白天播白昼曲")
	bus().call("emit", Events.PHASE_CHANGED, {"phase": "night", "day": 1})
	check(str(audio.call("current_bgm")) == "bgm_night", "夜里播永夜曲")
	bus().call("emit", Events.PHASE_CHANGED, {"phase": "night", "day": 1})
	check((audio.call("bgm_calls") as Array).size() == 2, "同曲重复不产生新调用")
	bus().call("emit", Events.BOSS_SPAWNED, {"id": "k1", "kind": "ghost_king", "pos": Vector3.ZERO, "night": 1})
	check(str(audio.call("current_bgm")) == "bgm_boss", "Boss 登场切战斗曲")

	# 开局首帧自动起 BGM：不依赖 90 秒后的第一次 phase.changed
	var started := _audio_game()
	var started_audio := _audio(started)
	check(str(started_audio.call("current_bgm")).is_empty(), "开局 BGM 尚未指定")
	started.call("step", 0.1)
	check(str(started_audio.call("current_bgm")) == "bgm_day", "首帧按当前时段自动起白昼曲")


func _test_sanity_and_fuel() -> void:
	print("=== 音频：理智分档与低燃料提示 ===")
	var game := _audio_game(0.1)
	var audio := _audio(game)
	game.call("step", 0.1)
	check(_names(audio.call("sfx_calls")).has("fire_low"), "燃料低于 25% 播放噼啪紧迫音")
	game.call("step", 0.1)
	check(_names(audio.call("sfx_calls")).count("fire_low") == 1, "循环音不重复触发")

	bus().call("emit", Events.SANITY_THRESHOLD, {"who": "player", "band": "动摇", "prev": "清醒"})
	check(_names(audio.call("sfx_calls")).has("heartbeat"), "动摇 → 心跳")
	bus().call("emit", Events.SANITY_THRESHOLD, {"who": "player", "band": "幻觉", "prev": "动摇"})
	check(_names(audio.call("sfx_calls")).has("tinnitus"), "幻觉 → 耳鸣")
	bus().call("emit", Events.SANITY_THRESHOLD, {"who": "player", "band": "恐慌", "prev": "幻觉"})
	check(_names(audio.call("sfx_calls")).has("whisper"), "恐慌 → 幻听")
	bus().call("emit", Events.SANITY_THRESHOLD, {"who": "player", "band": "清醒", "prev": "恐慌"})
	check((audio.call("stop_calls") as Array).has("whisper"), "回到清醒停掉幻听")
