extends SceneTree
## X-03 资产校验：面数预算、文件存在、原点/朝向/尺寸规格。
##
## 运行：godot --headless --path . --script res://tools/check_assets.gd
##
## 硬规则来自 docs/ART_ASSET_LIST.md 与 docs/PERF_BUDGET.md：
##   - 每个资产必须有 size / anchor / facing / proxy / color
##   - 锚点必须在底面中心（anchor.y ~= 0）
##   - 朝向必须是 +x
##   - 手机 100K 三角面红线：登记资产 tris 总和超线报警
##   - 声明了 file 的模型文件必须存在

const MOBILE_TRI_LIMIT := 100000

var problems: Array[String] = []
var warnings: Array[String] = []
var total_tris := 0
var count := 0


func _initialize() -> void:
	print("=== X-03 资产校验 ===")
	var raw := FileAccess.get_file_as_string("res://assets/manifest.json")
	if raw.is_empty():
		problems.append("assets/manifest.json 为空")
		_finish()
		return
	var parsed: Variant = JSON.parse_string(raw)
	if typeof(parsed) != TYPE_DICTIONARY:
		problems.append("manifest 不是 JSON 对象")
		_finish()
		return
	var assets: Variant = (parsed as Dictionary).get("assets", {})
	if not assets is Dictionary:
		problems.append("manifest.assets 不是对象")
		_finish()
		return
	for id: String in (assets as Dictionary).keys():
		_check_one(id, (assets as Dictionary)[id])
	if total_tris > MOBILE_TRI_LIMIT:
		warnings.append("登记资产三角面合计 %d 超过手机红线 %d" % [total_tris, MOBILE_TRI_LIMIT])
	_finish()


func _check_one(id: String, value: Variant) -> void:
	if not value is Dictionary:
		problems.append("%s：资产条目不是对象" % id)
		return
	count += 1
	var d: Dictionary = value
	var spec: Variant = d.get("spec", {})
	if not spec is Dictionary:
		problems.append("%s：spec 不是对象" % id)
		return
	var s: Dictionary = spec
	for field: String in ["size", "anchor", "facing", "proxy", "color"]:
		if not s.has(field):
			problems.append("%s：spec 缺字段 %s" % [id, field])
	var anchor: Variant = s.get("anchor", [])
	if anchor is Array and (anchor as Array).size() >= 3:
		if not is_equal_approx(float((anchor as Array)[1]), 0.0):
			problems.append("%s：锚点不在底面（anchor.y=%.2f）" % [id, float((anchor as Array)[1])])
	var facing := str(s.get("facing", ""))
	if not facing.is_empty() and facing != "+x":
		problems.append("%s：朝向不是 +x（%s）" % [id, facing])
	var file_path := str(d.get("file", ""))
	if not file_path.is_empty() and not FileAccess.file_exists(file_path):
		problems.append("%s：声明的模型文件不存在 %s" % [id, file_path])
	total_tris += int(d.get("tris", 0))


func _finish() -> void:
	print("检查 %d 个资产，登记三角面合计 %d" % [count, total_tris])
	for w: String in warnings:
		print("  ! " + w)
	if problems.is_empty():
		print("  OK 资产规格全部合规")
		quit(0)
	else:
		print("校验失败，%d 个问题：" % problems.size())
		for p: String in problems:
			print("  x " + p)
		quit(1)
