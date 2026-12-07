class_name QualityView
extends Node
## 画质表现层：把 quality 模块的档位参数真正应用到渲染管线（WP-06）。
##
## 逻辑模块不持有节点，这里负责：
##   1. Viewport：scaling_3d_scale / msaa_3d / mesh_lod_threshold / debanding / scaling_3d_mode
##   2. RenderingServer：方向光阴影图集尺寸
##   3. 光源：方向光阴影开关、诡火点光源阴影开关（低/中档必须关）
##   4. 每帧用 Performance 采样 FPS / draw call / 面数 / 显存，写回模块供自动降档
##
## 切换档位由 quality.changed 事件驱动，立即生效，不需要重启。

var game: Node
var quality: Object

var _sun: DirectionalLight3D = null
var _fire_lights: Array = []       # Array[OmniLight3D]
var _sample_acc: float = 0.0
const SAMPLE_INTERVAL := 0.5


func setup(game_obj: Node) -> void:
	game = game_obj
	quality = game.call("service", Services.QUALITY)
	var bus: Node = game.call("bus")
	bus.call("on", Events.QUALITY_CHANGED, _on_quality_changed)
	_apply()


## 由主场景注入需要随档位切换的光源引用。
func bind_lights(sun: DirectionalLight3D, fire_lights: Array) -> void:
	_sun = sun
	_fire_lights = fire_lights
	_apply()


func _on_quality_changed(_payload: Dictionary) -> void:
	_apply()


func _apply() -> void:
	if quality == null:
		return
	var p: Dictionary = quality.call("params")
	var vp := get_viewport()
	if vp != null:
		vp.scaling_3d_scale = clampf(float(p.get("scale3d", 1.0)), 0.5, 1.0)
		vp.msaa_3d = _msaa(int(p.get("msaa", 0)))
		vp.mesh_lod_threshold = clampf(float(p.get("lodThreshold", 1.0)), 0.05, 4.0)
		vp.use_debanding = bool(p.get("debanding", true))
		vp.set("scaling_3d_mode", int(p.get("scalingMode", 0)))
	# 方向光阴影图集尺寸（is_16bits=false）
	var shadow_size := int(p.get("dirShadowSize", 2048))
	RenderingServer.directional_shadow_atlas_set_size(shadow_size, false)
	# 光源阴影开关
	if _sun != null:
		_sun.shadow_enabled = bool(p.get("dirShadowEnabled", true))
	var point_shadow := bool(p.get("pointShadowEnabled", false))
	for item: Variant in _fire_lights:
		var light: Variant = item
		if light is OmniLight3D:
			(light as OmniLight3D).shadow_enabled = point_shadow
		elif item is Dictionary:
			var l: Variant = (item as Dictionary).get("light", null)
			if l is OmniLight3D:
				(l as OmniLight3D).shadow_enabled = point_shadow


func _msaa(v: int) -> Viewport.MSAA:
	match v:
		1: return Viewport.MSAA.MSAA_2X
		2: return Viewport.MSAA.MSAA_4X
		4: return Viewport.MSAA.MSAA_8X
		_: return Viewport.MSAA.MSAA_DISABLED


## 每帧调用：采集性能指标写回模块（供自动降档与调试面板）。
func sample(dt: float) -> void:
	if quality == null:
		return
	_sample_acc += maxf(dt, 0.0)
	if _sample_acc < SAMPLE_INTERVAL:
		return
	_sample_acc -= SAMPLE_INTERVAL
	quality.call("set_monitor", "fps", Performance.get_monitor(Performance.TIME_FPS))
	quality.call("set_monitor", "drawCalls", Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	quality.call("set_monitor", "primitives", Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
	quality.call("set_monitor", "videoMem", Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED))


## 取走一次自动降档提示（主场景弹 HUD 用），没有则返回空串。
func pop_prompt() -> String:
	if quality == null:
		return ""
	return str(quality.call("clear_downshift_prompt"))
