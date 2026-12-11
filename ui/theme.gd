class_name UITheme
extends RefCounted
## 统一主题：颜色 / 字号 / 间距 / 面板样式（UI_STANDARDS 第 2 节）。
##
## 所有面板必须从这里取样式，禁止散写颜色和字号。
## 世界色值真源为 assets/style.json；UI 语义色在本文件集中定义，同值处与世界层保持一致。

const TITLE_SIZE := 20
const BODY_SIZE := 15
const NOTE_SIZE := 12
const PAD := 8
const GAP := 4
const SLOT_SIZE := 48
const COUNTDOWN_SIZE := 26
const PC_HIT := 32
const TABULAR_NUMBERS := true
## FB-ENG / FEEDBACK-VISUAL-SPEC G-4：反馈层语义 token，禁止散写硬编码字号/alpha。
const DMG_SIZE := 18
const DMG_CRIT_SIZE := 22
const VIGNETTE_ALPHA_MIN := 0.18
const VIGNETTE_ALPHA_MAX := 0.45
const HURT_FLASH_ALPHA := 0.22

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
		"panelBorderGold": return Color.html("8a6a3a")
		"fuelWood": return Color.html("c8793c")
		"minimapFog": return Color.html("0d0f14")
		"potionGlass": return Color.html("8a2a22")
		"friendly": return color("blue")
		"enemy": return color("danger")
		"safe": return color("gold")
		"countdownUrgent": return color("danger")
		"fuelCrystal": return color("gold")
		_: return Color.html("e8e2d4")


## 品级 -> 颜色键。loot 七级：white/green/blue/yellow/purple/red/rainbow。
## 品质红 red #d9534f 与危险红 danger #c0392b 语义不同，禁止合并。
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
