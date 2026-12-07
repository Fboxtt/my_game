class_name Contract
extends RefCounted
## 契约版本（冻结区）。
##
## 契约 = `core/events.gd` + `core/services.gd`。改任何一个都要升版本号：
##   - 新增事件 / 服务 / 字段（向后兼容）→ 升 MINOR
##   - 删除或改字段含义（破坏性）→ 升 MAJOR
##
## 模块在 `module.json` 里写 `"contract": "1.2"`，意思是
## "我需要 1.2 及以上，且 MAJOR 必须相同"。
## `tools/check.gd` 会校验，不兼容直接报错——这样别的 AI 升契约时，
## 不兼容的模块会立刻被指出来，而不是等到运行时才崩。

const MAJOR := 1
const MINOR := 14
const PATCH := 0
const VERSION := "1.14.0"


## required 形如 "1.2" / "1.2.0" / "^1.2"。
## MAJOR 必须相同，且要求的 MINOR 不能高于当前。
static func is_compatible(required: String) -> bool:
	var parts := _parse(required)
	if parts.size() < 2:
		return false
	return int(parts[0]) == MAJOR and int(parts[1]) <= MINOR


static func _parse(v: String) -> Array[int]:
	var s := v.strip_edges()
	for prefix: String in ["^", "~", ">=", "=="]:
		if s.begins_with(prefix):
			s = s.substr(prefix.length())
	var out: Array[int] = []
	for piece: String in s.split("."):
		var t := piece.strip_edges()
		if not t.is_valid_int():
			return []
		out.append(int(t))
	return out
