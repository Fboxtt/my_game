class_name AudioView
extends Node
## 音频表现层：消费 audio 模块的调用记录，创建一次性 AudioStreamPlayer 真正出声。
##
## 逻辑模块不持有节点，所以这里做两件事：
##   1. setup() 用 AudioServer 建五条总线（模块侧已建，这里幂等兜底）
##   2. flush() 每帧把 sfx_calls / bgm_calls / stop_calls 的新增部分转成播放器
##
## 循环音效（燃烧、雨、心跳）用 loop 标志的单一播放器，停止时淡出并释放；
## 非循环音效播完自动 queue_free。并发上限由逻辑模块控制，这里只管播放。

var game: Node
var audio: Object

var _sfx_cursor: int = 0
var _bgm_cursor: int = 0
var _stop_cursor: int = 0
var _loops: Dictionary = {}  # name -> AudioStreamPlayer
var _bgm_player: AudioStreamPlayer
var _voices: Array[AudioStreamPlayer] = []
const MAX_VOICES: int = 16


func setup(game_obj: Node) -> void:
	game = game_obj
	audio = game.call("service", Services.AUDIO)
	for bus_name: String in ["Master", "BGM", "SFX", "UI", "Ambient"]:
		if AudioServer.get_bus_index(bus_name) == -1:
			AudioServer.add_bus()
			AudioServer.set_bus_name(AudioServer.bus_count - 1, bus_name)
	_bgm_player = AudioStreamPlayer.new()
	_bgm_player.bus = "BGM"
	add_child(_bgm_player)


## 每帧调用：把模块新增的音效/BGM 请求转成实际播放。
func flush() -> void:
	if audio == null:
		return
	var calls: Array[Dictionary] = audio.call("sfx_calls")
	while _sfx_cursor < calls.size():
		var c: Dictionary = calls[_sfx_cursor]
		_sfx_cursor += 1
		_play_one(c)
	var bgms: Array[String] = audio.call("bgm_calls")
	while _bgm_cursor < bgms.size():
		_play_bgm(str(bgms[_bgm_cursor]))
		_bgm_cursor += 1
	var stops: Array[String] = audio.call("stop_calls")
	while _stop_cursor < stops.size():
		_stop_loop(str(stops[_stop_cursor]))
		_stop_cursor += 1


func _resource(path: String) -> AudioStream:
	if path.is_empty() or not ResourceLoader.exists(path):
		return null
	return ResourceLoader.load(path) as AudioStream


## 运行时修正循环标记：ResourceLoader 返回的是共享资源（.import 的 loop_mode 全为 0），
## 直接改会污染其他播放器，所以先 duplicate() 再改副本。兼容 Phase 7 的 OGG。
func _set_stream_loop(stream: AudioStream, loop: bool) -> AudioStream:
	if stream == null:
		return null
	var copy: AudioStream = stream.duplicate()
	if copy is AudioStreamWAV:
		(copy as AudioStreamWAV).loop_mode = (
			AudioStreamWAV.LOOP_FORWARD if loop else AudioStreamWAV.LOOP_DISABLED
		)
	elif copy is AudioStreamOggVorbis:
		(copy as AudioStreamOggVorbis).loop = loop
	return copy


func _play_one(c: Dictionary) -> void:
	var name := str(c.get("name", ""))
	var key := str(c.get("bus", "SFX"))
	var def: Variant = (audio.get("_sounds") as Dictionary).get(name, {})
	var path := str((def as Dictionary).get("file", ""))
	var stream := _resource(path)
	if stream == null:
		return
	var gain := clampf(float(c.get("gain", 1.0)), 0.0, 1.0)
	var muffle := clampf(float(c.get("muffle", 0.0)), 0.0, 1.0)
	if bool(c.get("loop", false)):
		_start_loop(name, stream, key, gain, muffle)
		return
	# 非循环音效：一次性播放器，播完回收。
	if _voices.size() >= MAX_VOICES:
		var oldest: AudioStreamPlayer = _voices.pop_front()
		if is_instance_valid(oldest):
			oldest.stop()
			oldest.queue_free()
	var player := AudioStreamPlayer.new()
	player.stream = _set_stream_loop(stream, false)
	player.bus = key
	player.volume_db = linear_to_db(maxf(gain * (1.0 - 0.5 * muffle), 0.0001))
	add_child(player)
	_voices.append(player)
	player.play()
	player.finished.connect(func() -> void:
		_voices.erase(player)
		player.queue_free()
	)


func _start_loop(name: String, stream: AudioStream, bus_name: String, gain: float, muffle: float) -> void:
	if _loops.has(name) and is_instance_valid(_loops[name]):
		return
	var player := AudioStreamPlayer.new()
	player.stream = _set_stream_loop(stream, true)
	player.bus = bus_name
	player.volume_db = linear_to_db(maxf(gain * (1.0 - 0.5 * muffle), 0.0001))
	add_child(player)
	_loops[name] = player
	player.play()


func _stop_loop(name: String) -> void:
	if not _loops.has(name):
		return
	var player: AudioStreamPlayer = _loops[name]
	_loops.erase(name)
	if is_instance_valid(player):
		player.stop()
		player.queue_free()


func _play_bgm(name: String) -> void:
	var def: Variant = (audio.get("_bgm") as Dictionary).get(name, {})
	var stream := _resource(str((def as Dictionary).get("file", "")))
	if stream == null or _bgm_player == null:
		return
	# BGM 必须循环：从 audio 服务的 _bgm 定义取 loop 标记（audio.json 中为 true）。
	_bgm_player.stream = _set_stream_loop(stream, bool((def as Dictionary).get("loop", true)))
	_bgm_player.play()
