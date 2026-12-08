class_name UITheme
extends RefCounted
## 统一主题：颜色 / 字号 / 间距 / 面板样式（UI_STANDARDS 第 2 节）。
##
## 所有面板必须从这里取样式，禁止散写颜色和字号。
## 配色来自 assets/style.json 的 palette，语义色按 UI_STANDARDS 补充。

const TITLE_SIZE := 20
const BODY_SIZE := 15
const NOTE_SIZE := 12
const PAD := 8
const GAP := 4
const SLOT_SIZE := 48

static func color(key: String) -> Color:
	match key:
		"panel": return Color.html("17140f")
		"panelBorder": return Color.html("4a4338")
		"text": return Color.html("e8e2d4")
		"gold": return Color.html("ffb347")
		"danger": return Color.html("c0392b")
		"positive": return Color.html("7fb069")
		"muted": return Color.html("8a8376")
		"highlight": return Color.html("ffd9a0")
		"rare": return Color.html("5b9bd5")
		"normal": return Color.html("e8e2d4")
		"white": return Color.html("e8e2d4")
		"green": return Color.html("7fb069")
		"blue": return Color.html("5b9bd5")
		"yellow": return Color.html("ffd166")
		"purple": return Color.html("a67cc4")
		"red": return Color.html("d9534f")
		"rainbow": return Color.html("ffd9a0")
		_: return Color.html("e8e2d4")


## 品级 -> 颜色键。loot 七级：white/green/blue/yellow/purple/red/rainbow。
static func grade_color_key(grade: String) -> String:
	match grade:
		"white", "green", "blue", "yellow", "purple", "red", "rainbow":
			return grade
		"normal", "rare", "mutation":
			return {"normal": "white", "rare": "blue", "mutation": "yellow"}.get(grade, "white")
		_:
			return "white"


static func panel_style() -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = color("panel")
	box.border_color = color("panelBorder")
	box.set_border_width_all(2)
	box.set_corner_radius_all(4)
	box.content_margin_left = PAD
	box.content_margin_right = PAD
	box.content_margin_top = PAD
	box.content_margin_bottom = PAD
	return box


static func style_panel(control: Control) -> void:
	control.add_theme_stylebox_override("panel", panel_style())


static func label(text: String, size: int = BODY_SIZE, key: String = "text") -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color(key))
	return l


static func button(text: String, handler: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(96, 32)
	b.add_theme_font_size_override("font_size", BODY_SIZE)
	b.pressed.connect(handler)
	return b


static func section(title: String) -> Label:
	var l := label(title, TITLE_SIZE, "gold")
	l.custom_minimum_size = Vector2(0, 28)
	return l
