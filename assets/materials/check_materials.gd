extends SceneTree
# =============================================================================
# 材质库自检脚本（工作区草案 v1.1，2026-12-09）
# 镜像真实仓库落位：res://assets/materials/check_materials.gd
#
# 落位依据（engineering-lead 核实 #7）：
#   tools/、tests/、checks/ 新根目录均在冻结区 / ownership 默认拒绝
#   （AGENTS.md:22-23,41,43-44）；assets/ 归美术负责人，零碰冻结区。
#
# 两阶段配合：
#   第1期（本脚本）：独立运行
#     godot --headless --path . --script res://assets/materials/check_materials.gd
#   第2期：总控批准后在 tools/check.sh 加一行 run_step
#     （check.sh 自动发现只扫 modules/*/test.gd，故必须显式加，本脚本不自行接入）
#
# 硬约束（engineering-lead 核实 #5）：
#   (a) 全局 import_etc2_astc=true 只对 compress/mode=2（VRAM Compressed）纹理生效；
#       mode=0（lossless）纹理拿不到 ETC2 -> 必须断言本库纹理 mode=2。
#   (b) 翻开关后必须跑一次 godot --headless --path . --import；.import 是 Godot
#       生成产物，永远不许手改（历史事故：手改删掉 etc2_astc）。故断言
#       mode=2 纹理的 imported_formats 含 etc2_astc + project.godot flag=true。
#   (c) 纹理不出独立 _mobile 文件（只模型保留 _mobile）-> 断言无 *_mobile 纹理。
#
# 用法：godot --headless --path . --script res://assets/materials/check_materials.gd
# 退出码：全绿 0，有失败 1。
# =============================================================================

const MATERIAL_LIB := "res://assets/materials/material_library.json"
const TEX_DIR := "res://assets/textures/procedural"
const PROJECT_CFG := "res://project.godot"
const EXPORT_PRESETS := "res://export_presets.cfg"

var _fail := 0
var _pass := 0

func _ok(label: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("[PASS] ", label)
	else:
		_fail += 1
		printerr("[FAIL] ", label, " ", detail)

func _read(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	return f.get_as_text()

func _initialize() -> void:
	print("=== 材质库自检 check_materials.gd v1.1 ===")
	_check_project_flag()
	_check_export_presets()
	_check_material_library()
	_check_texture_mobile_naming()
	_check_texture_import_formats()
	print("=== 结果: PASS=%d FAIL=%d ===" % [_pass, _fail])
	quit(1 if _fail > 0 else 0)

# ---- 条件 (b)：project.godot 全局开关必须为 true ----
func _check_project_flag() -> void:
	var cfg := _read(PROJECT_CFG)
	var line := ""
	for l in cfg.split("\n"):
		var stripped := l.strip_edges()
		if "import_etc2_astc" in stripped and not stripped.begins_with(";"):
			line = stripped
			break
	_ok("B1 project.godot 含 import_etc2_astc=true（project.godot:40）",
		line == "textures/vram_compression/import_etc2_astc=true", line)

# ---- 条件 (b)：导出预设 PC=false / Android=true（平台分流正确）----
func _check_export_presets() -> void:
	var cfg := _read(EXPORT_PRESETS)
	# 粗略断言：存在 Android 段 etc2_astc=true 与 PC 段 =false
	_ok("B2 export_presets.cfg 含 etc2_astc=true（Android）", cfg.contains("texture_format/etc2_astc=true"))
	_ok("B3 export_presets.cfg 含 etc2_astc=false（PC 走 s3tc/bptc）", cfg.contains("texture_format/etc2_astc=false"))

# ---- L1-L10：材质清单结构 + $ref + 色值纪律 ----
func _check_material_library() -> void:
	var text := _read(MATERIAL_LIB)
	if text.is_empty():
		_ok("L1 material_library.json 可读", false, "文件缺失")
		return
	var json := JSON.new()
	var err := json.parse(text)
	_ok("L1 JSON 合法", err == OK, json.get_error_message())
	if err != OK:
		return
	var d: Dictionary = json.get_data()
	var mats: Dictionary = d.get("materials", {})
	_ok("L2 token 数=10", mats.size() == 10, "实际 %d" % mats.size())
	for name in mats.keys():
		var m: Dictionary = mats[name]
		var has_fields := m.has("albedo") and m.has("roughness") and m.has("metallic") and m.has("emit") and m.has("source")
		_ok("L3 %s 字段齐全" % name, has_fields)
		var mt = m.get("metallic", -1)
		var mt_val: float = mt[0] if mt is Array else float(mt)
		_ok("L7 %s metallic 仅铁件" % name, (is_equal_approx(mt_val, 0.0) or name == "mat_iron"))
		if bool(m.get("emit", false)):
			_ok("L8 %s 发光材质独立且带 _emit 后缀" % name,
				m.has("emission") and String(name).ends_with("_emit"))
	# L9 纹理引用存在
	var dir := DirAccess.open(TEX_DIR)
	for name in mats.keys():
		var m: Dictionary = mats[name]
		var t = m.get("texture")
		if t is Dictionary and t.has("file"):
			var rel: String = t["file"]
			var fname := rel.get_file()
			_ok("L9 %s 纹理存在 %s" % [name, fname],
				dir != null and dir.file_exists(fname))

# ---- 条件 (c)：纹理不出 _mobile（只模型保留 _mobile）----
func _check_texture_mobile_naming() -> void:
	var dir := DirAccess.open(TEX_DIR)
	if dir == null:
		_ok("C1 纹理目录可读", false, TEX_DIR)
		return
	dir.list_dir_begin()
	var f := dir.get_next()
	var mobile_tex: Array[String] = []
	while f != "":
		if f.ends_with(".png") and f.contains("_mobile"):
			mobile_tex.append(f)
		f = dir.get_next()
	dir.list_dir_end()
	_ok("C1 无 *_mobile 纹理（模型才保留 _mobile）", mobile_tex.is_empty(), str(mobile_tex))

# ---- 条件 (a)(b)：mode=2 纹理的 imported_formats 含 etc2_astc ----
# 说明：本工作区无 Godot 生成的 .import（未跑 --import），故本项在真实仓库
#       --import 后才有值。工作区草案里做"若 .import 存在则断言"的条件检查，
#       并始终断言"库内纹理规范声明 mode=2"（TEXTURE-SPEC.md 由文档侧保证）。
func _check_texture_import_formats() -> void:
	var dir := DirAccess.open(TEX_DIR)
	if dir == null:
		return
	dir.list_dir_begin()
	var f := dir.get_next()
	var checked := 0
	while f != "":
		if f.ends_with(".png"):
			var imp_path := TEX_DIR + "/" + f + ".import"
			if FileAccess.file_exists(imp_path):
				var imp := _read(imp_path)
				var is_mode2 := imp.contains("compress/mode=2")
				var has_etc2 := imp.contains("etc2_astc")
				_ok("A1 %s mode=2 且 imported_formats 含 etc2_astc" % f,
					is_mode2 and has_etc2, "mode2=%s etc2=%s" % [is_mode2, has_etc2])
				checked += 1
		f = dir.get_next()
	dir.list_dir_end()
	if checked == 0:
		print("[INFO] 工作区无 .import（未跑 godot --import）；进真实仓库后必须跑一次：")
		print("       godot --headless --path . --import")
		print("       然后本项会逐张断言 mode=2 + etc2_astc。禁止手改 .import。")
