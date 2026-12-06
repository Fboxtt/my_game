class_name SaveGame
extends RefCounted
## 存档编解码（核心层 · 冻结区）。
##
## 职责：把任意 Variant 编码成可 JSON 化的结构（Dictionary/Array/数字/字符串/bool/null），
## 以及解码回 Vector3/Vector2。模块状态快照由 Module 基类的反射实现提供。
##
## 为什么不用 JSON 直接存：Vector3 / Vector2 不是 JSON 类型，必须显式转成数组。

const PREFIX_V3 := "v3:"
const PREFIX_V2 := "v2:"


## 编码为可 JSON 化的值。
static func encode(value: Variant) -> Variant:
	if value is Vector3:
		var v: Vector3 = value
		return {"__v": PREFIX_V3, "x": v.x, "y": v.y, "z": v.z}
	if value is Vector2:
		var v: Vector2 = value
		return {"__v": PREFIX_V2, "x": v.x, "y": v.y}
	if value is Dictionary:
		var out: Dictionary = {}
		for key: Variant in (value as Dictionary).keys():
			out[str(key)] = encode((value as Dictionary)[key])
		return out
	if value is Array:
		var out: Array = []
		for entry: Variant in value:
			out.append(encode(entry))
		return out
	# PackedVector3Array / PackedStringArray 等按 Array 处理
	if value is PackedVector3Array:
		var out: Array = []
		for v: Vector3 in value:
			out.append(encode(v))
		return out
	return value


## 解码 encode() 的结果。
static func decode(value: Variant) -> Variant:
	if value is Dictionary:
		var dict: Dictionary = value
		if dict.has("__v"):
			var tag := str(dict["__v"])
			if tag == PREFIX_V3:
				return Vector3(
					float(dict.get("x", 0.0)), float(dict.get("y", 0.0)), float(dict.get("z", 0.0))
				)
			if tag == PREFIX_V2:
				return Vector2(float(dict.get("x", 0.0)), float(dict.get("y", 0.0)))
		var out: Dictionary = {}
		for key: Variant in dict.keys():
			out[key] = decode(dict[key])
		return out
	if value is Array:
		var out: Array = []
		for entry: Variant in value:
			out.append(decode(entry))
		return out
	return value


## 序列化为 JSON 字符串。
static func to_json(value: Variant) -> String:
	var data: Dictionary = {
		"version": 1,
		"state": encode(value),
	}
	return JSON.stringify(data)


## 从 JSON 字符串反序列化；失败返回空字典。
static func from_json(text: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	var data: Dictionary = parsed
	if int(data.get("version", 0)) != 1:
		return {}
	var state: Variant = data.get("state", {})
	var decoded: Variant = decode(state)
	return decoded if decoded is Dictionary else {}
