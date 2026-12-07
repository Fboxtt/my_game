class_name QualityModule
extends Module
## 画质模块：四档档位管理、运行时渲染参数查询、自动降档状态机（WP-06）。
##
## 设计依据 docs/QUALITY_SETTINGS.md / PERF_BUDGET.md：
##   - 模块只做「当前是哪档、这档参数是多少、要不要降档」的判定，不碰任何节点
##   - 表现层（render/quality_view.gd）读 params/level 真正改 Viewport/光源
##   - 所有档位参数来自 data/config/quality.json，改 JSON 就能调画质
##
## 对外服务：Services.QUALITY
##   level() / label() / params() / param(key) / set_level(id, reason)
##   levels() / order() / is_auto() / set_auto(bool) / default_level()
##   note_fps(fps) / auto_enabled() / downshift_result() / render_method() / is_mobile()
##   monitor() / set_monitor(key, value) / downshift_prompt() / clear_downshift_prompt()
##
## 发出事件：quality.changed / quality.autoDownshift
## 订阅事件：无（画质是玩家设置，不被玩法事件驱动）

const LEVEL_LOW := "low"
const LEVEL_MEDIUM := "medium"
const LEVEL_HIGH := "high"
const LEVEL_ULTRA := "ultra"

var _cfg: Dictionary = {}
var _levels: Dictionary = {}
var _order: Array[String] = []
var _auto_cfg: Dictionary = {}
var _current: String = LEVEL_HIGH
var _auto_enabled: bool = true
var _elapsed: float = 0.0          # 开局以来经过的秒数（宽限期用）
var _sample_acc: float = 0.0       # 距上次采样的累计秒数
var _misses: int = 0               # 连续低于阈值的次数
var _monitor: Dictionary = {}
var _last_downshift: String = ""   # 「from>to」，供表现层弹提示
var _prompt: String = ""           # 一次性提示文本，表现层取走后清空
var _mobile: bool = false
var _render_method: String = ""


func _init() -> void:
	module_name = Services.QUALITY


func setup(game_obj: Object) -> void:
	super.setup(game_obj)
	game.register_service(Services.QUALITY, self)
	_cfg = game.data().call("cfg", "quality")
	_levels = _dict_of(_cfg.get("levels", {})).duplicate()
	_auto_cfg = _dict_of(_cfg.get("autoDownshift", {})).duplicate()
	_order.clear()
	for lv: Variant in _cfg.get("order", []):
		_order.append(str(lv))
	if _order.is_empty():
		_order = [LEVEL_LOW, LEVEL_MEDIUM, LEVEL_HIGH, LEVEL_ULTRA]
	_monitor = _dict_of(_cfg.get("monitor", {})).duplicate()
	_auto_enabled = bool(_auto_cfg.get("enabled", true))
	_elapsed = 0.0
	_sample_acc = 0.0
	_misses = 0
	_last_downshift = ""
	_prompt = ""
	_mobile = _detect_mobile()
	_render_method = _detect_render_method()
	# 首次按平台选默认档位
	var defaults: Dictionary = _dict_of(_cfg.get("default", {}))
	var want := str(defaults.get("mobile" if _mobile else "desktop", LEVEL_HIGH))
	_current = want if _levels.has(want) else LEVEL_HIGH


func _dict_of(v: Variant) -> Dictionary:
	return v if v is Dictionary else {}


func _detect_mobile() -> bool:
	if OS.has_feature("mobile"):
		return true
	if OS.has_feature("android") or OS.has_feature("ios"):
		return true
	return false


func _detect_render_method() -> String:
	# 4.4+ 可查询实际渲染方法（含 CLI 覆盖与自动回退）
	if RenderingServer.has_method("get_current_rendering_method"):
		return str(RenderingServer.call("get_current_rendering_method"))
	return ""


func tick(dt: float) -> void:
	_elapsed += maxf(dt, 0.0)
	if not _auto_enabled:
		return
	# 开局宽限期内不检测；加载资源导致的临时卡顿不该降档
	if _elapsed < float(_auto_cfg.get("graceSeconds", 60.0)):
		return
	_sample_acc += maxf(dt, 0.0)
	var interval := maxf(float(_auto_cfg.get("sampleInterval", 2.0)), 0.1)
	if _sample_acc < interval:
		return
	_sample_acc -= interval
	var platform: Dictionary = _dict_of(_auto_cfg.get("mobile" if _mobile else "desktop", {}))
	var below := float(platform.get("belowFps", 25.0 if _mobile else 50.0))
	var fps := float(_monitor.get("fps", 0.0))
	# fps 为 0 表示还没采到有效值，不算 miss
	if fps <= 0.0:
		return
	if fps < below:
		_misses += 1
	else:
		_misses = 0
	var need := maxi(int(_auto_cfg.get("consecutiveMisses", 3)), 1)
	if _misses >= need:
		_misses = 0
		_auto_downshift()


func _auto_downshift() -> void:
	var idx := _order.find(_current)
	if idx <= 0:
		return  # 已经是最低档，无可降
	var to := _order[idx - 1]
	var from := _current
	_current = to
	_last_downshift = from + ">" + to
	_prompt = "已自动降低画质以保证流畅：" + str(_levels.get(to, {}).get("label", to))
	game.bus().call("emit", Events.QUALITY_CHANGED, {"level": to, "reason": "auto"})
	game.bus().call("emit", Events.QUALITY_AUTO_DOWNSHIFT, {"from": from, "to": to})


# ---------- 对外查询 ----------

func level() -> String:
	return _current


func label() -> String:
	var lv: Dictionary = _dict_of(_levels.get(_current, {}))
	return str(lv.get("label", _current))


func params() -> Dictionary:
	return _dict_of(_levels.get(_current, {})).duplicate()


func param(key: String) -> Variant:
	var lv: Dictionary = _dict_of(_levels.get(_current, {}))
	return lv.get(key, null)


func levels() -> Dictionary:
	return _levels.duplicate()


func order() -> Array[String]:
	return _order.duplicate()


func is_auto() -> bool:
	return _auto_enabled


func set_auto(v: bool) -> void:
	_auto_enabled = v
	if v:
		_misses = 0
		_sample_acc = 0.0


func set_level(id: String, reason: String = "manual") -> bool:
	if not _levels.has(id):
		return false
	if id == _current:
		return false
	_current = id
	_misses = 0
	_sample_acc = 0.0
	# 玩家手动改档后停止自动降档，尊重玩家选择（文档规则）
	if reason == "manual":
		_auto_enabled = false
	game.bus().call("emit", Events.QUALITY_CHANGED, {"level": id, "reason": reason})
	return true


func default_level() -> String:
	var defaults: Dictionary = _dict_of(_cfg.get("default", {}))
	return str(defaults.get("mobile" if _mobile else "desktop", LEVEL_HIGH))


func is_mobile() -> bool:
	return _mobile


func render_method() -> String:
	return _render_method


func auto_enabled() -> bool:
	return _auto_enabled


func note_fps(fps: float) -> void:
	_monitor["fps"] = fps


func monitor() -> Dictionary:
	return _monitor.duplicate()


func set_monitor(key: String, value: float) -> void:
	_monitor[key] = value


func downshift_result() -> String:
	return _last_downshift


func downshift_prompt() -> String:
	return _prompt


func clear_downshift_prompt() -> String:
	var p := _prompt
	_prompt = ""
	return p
