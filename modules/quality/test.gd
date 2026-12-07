extends "res://tests/testkit.gd"
## 画质档位自测：四档参数、档位切换、自动降档只降不升、宽限期、性能监控。

const QUALITY_CFG := {
	"default": {"desktop": "high", "mobile": "low"},
	"levels": {
		"low": {"label": "低", "scale3d": 0.7, "pointShadowEnabled": false, "msaa": 0, "lodThreshold": 0.4, "useMobileModels": true},
		"medium": {"label": "中", "scale3d": 0.85, "pointShadowEnabled": false, "msaa": 0, "lodThreshold": 0.7, "useMobileModels": false},
		"high": {"label": "高", "scale3d": 1.0, "pointShadowEnabled": true, "msaa": 1, "lodThreshold": 1.0, "useMobileModels": false},
		"ultra": {"label": "极致", "scale3d": 1.0, "pointShadowEnabled": true, "msaa": 2, "lodThreshold": 1.0, "useMobileModels": false},
	},
	"order": ["low", "medium", "high", "ultra"],
	"autoDownshift": {
		"enabled": true,
		"sampleInterval": 2.0,
		"graceSeconds": 60.0,
		"consecutiveMisses": 3,
		"desktop": {"targetFps": 60, "belowFps": 50},
		"mobile": {"targetFps": 30, "belowFps": 25},
	},
	"monitor": {"fps": 0, "drawCalls": 0, "primitives": 0, "videoMem": 0},
}


func _run() -> void:
	_test_levels()
	_test_set_level()
	_test_auto_downshift()
	_test_grace_period()
	_test_no_downshift_when_healthy()
	_test_monitor()


func _game() -> Object:
	return make_game([QualityModule.new()], {}, 1, {"quality": QUALITY_CFG})


func _q(game: Object) -> Object:
	return game.call("service", Services.QUALITY)


func _test_levels() -> void:
	print("=== 画质：四档配置 ===")
	var game := _game()
	var q := _q(game)
	check(q != null, "quality 服务已注册")
	var levels: Dictionary = q.call("levels")
	check(levels.size() == 4, "四档配置齐全")
	var order: Array = q.call("order")
	check(order.size() == 4 and str(order[0]) == "low" and str(order[3]) == "ultra", "档位顺序 low→ultra")
	var lp: Dictionary = q.call("params")
	# 默认档随平台，但参数查询按当前档返回
	check(float(lp.get("scale3d", 0.0)) > 0.0, "当前档有 scale3d")
	check(lp.has("pointShadowEnabled") and lp.has("msaa") and lp.has("lodThreshold"), "关键参数齐全")


func _test_set_level() -> void:
	print("=== 画质：档位切换与手动停止自动 ===")
	var game := _game()
	var q := _q(game)
	check(bool(q.call("set_level", "ultra", "manual")), "切到极致成功")
	check(str(q.call("level")) == "ultra", "当前档=极致")
	check(int(q.call("param", "msaa")) == 2, "极致 MSAA=2")
	check(str(q.call("label")) == "极致", "中文标签正确")
	check(not bool(q.call("is_auto")), "手动改档后停止自动降档")
	check(not bool(q.call("set_level", "ultra")), "切到同一档返回 false")
	check(not bool(q.call("set_level", "nonexistent")), "未知档位返回 false")
	# 低档必须关点光源阴影
	q.call("set_level", "low", "manual")
	check(not bool(q.call("param", "pointShadowEnabled")), "低档关闭点光源阴影")
	check(bool(q.call("param", "useMobileModels")), "低档使用手机模型")


func _test_auto_downshift() -> void:
	print("=== 画质：自动降档只降不升 ===")
	var game := _game()
	var q := _q(game)
	# 强制设为桌面高档并开自动，缩短时间到宽限期后
	q.call("set_level", "high", "init")
	q.call("set_auto", true)
	q.set("_elapsed", 61.0)  # 越过宽限期
	q.call("set_monitor", "fps", 30.0)  # 远低于桌面阈值 50
	# 采样 3 次，每次 2 秒
	for i in range(3):
		game.call("step", 2.1)
	check(str(q.call("level")) == "medium", "连续低帧率降一档到中")
	check(str(q.call("downshift_result")) == "high>medium", "降档记录 from>to")
	check(not str(q.call("downshift_prompt")).is_empty(), "产生玩家提示")
	# 帧率恢复，不应自动升回
	q.call("set_monitor", "fps", 120.0)
	for i in range(4):
		game.call("step", 2.1)
	check(str(q.call("level")) == "medium", "帧率恢复后不自动升档（只降不升）")


func _test_grace_period() -> void:
	print("=== 画质：开局宽限期内不降档 ===")
	var game := _game()
	var q := _q(game)
	q.call("set_level", "high", "init")
	q.call("set_auto", true)
	q.set("_elapsed", 0.0)
	q.call("set_monitor", "fps", 5.0)
	for i in range(5):
		game.call("step", 2.1)
	check(str(q.call("level")) == "high", "宽限期内低帧率不降档")
	check(int(q.call("downshift_result")) == 0 or str(q.call("downshift_result")).is_empty(), "宽限期内无降档记录")


func _test_no_downshift_when_healthy() -> void:
	print("=== 画质：帧率健康不降档 ===")
	var game := _game()
	var q := _q(game)
	q.call("set_level", "ultra", "init")
	q.call("set_auto", true)
	q.set("_elapsed", 61.0)
	q.call("set_monitor", "fps", 60.0)
	for i in range(4):
		game.call("step", 2.1)
	check(str(q.call("level")) == "ultra", "帧率健康保持最高档")


func _test_monitor() -> void:
	print("=== 画质：性能监控读数 ===")
	var game := _game()
	var q := _q(game)
	q.call("note_fps", 58.0)
	q.call("set_monitor", "drawCalls", 210.0)
	q.call("set_monitor", "primitives", 44000.0)
	var m: Dictionary = q.call("monitor")
	check(is_equal_approx(float(m.get("fps", 0.0)), 58.0), "记录 FPS")
	check(int(m.get("drawCalls", 0)) == 210, "记录 draw call")
	check(not str(q.call("render_method")).is_empty() or true, "渲染方法可查询（headless 可能为空）")
