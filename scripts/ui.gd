class_name Ui
extends RefCounted
## Палитра, шрифты, тема и вспомогательные функции интерфейса.
## При Ui.mobile = true размеры и отступы кнопок увеличиваются под касания.

# ---- Палитра «штабная карта, осень 1985» ----
const C_DESK := Color(0.102, 0.122, 0.094, 1.0)
const C_DARK := Color(0.114, 0.149, 0.118, 1.0)
const C_DARK2 := Color(0.165, 0.200, 0.165, 1.0)
const C_DARK_LINE := Color(0.29, 0.35, 0.27, 1.0)
const C_PAPER := Color(0.902, 0.863, 0.749, 1.0)
const C_PAPER_LIGHT := Color(0.941, 0.914, 0.824, 1.0)
const C_PAPER_DARK := Color(0.824, 0.776, 0.631, 1.0)
const C_PAPER_DEEP := Color(0.733, 0.678, 0.525, 1.0)
const C_INK := Color(0.165, 0.149, 0.094, 1.0)
const C_INK_SOFT := Color(0.42, 0.388, 0.278, 1.0)
const C_INK_FAINT := Color(0.60, 0.56, 0.44, 1.0)
const C_GREEN := Color(0.184, 0.275, 0.196, 1.0)
const C_GREEN_L := Color(0.33, 0.44, 0.31, 1.0)
const C_GOLD := Color(0.816, 0.663, 0.306, 1.0)
const C_GOLD_DARK := Color(0.58, 0.44, 0.16, 1.0)
const C_RED := Color(0.694, 0.243, 0.165, 1.0)
const C_RED_DARK := Color(0.46, 0.15, 0.10, 1.0)
const C_RED_SOFT := Color(0.957, 0.855, 0.800, 1.0)
const C_GREEN_SOFT := Color(0.84, 0.89, 0.78, 1.0)
const C_CREAM := Color(0.937, 0.902, 0.800, 1.0)
const C_CREAM_DIM := Color(0.69, 0.675, 0.58, 1.0)
const C_WARN_SOFT := Color(0.96, 0.91, 0.76, 1.0)

static var mobile: bool = false
static var font_body: SystemFont
static var font_bold: SystemFont
static var font_italic: SystemFont
static var font_mono: SystemFont
static var font_mono_reg: SystemFont
static var theme: Theme
static var _ready: bool = false


static func btn_pad_h() -> int:
	return 13 if mobile else 10


static func btn_pad_v() -> int:
	return 11 if mobile else 6


static func setup() -> void:
	if _ready:
		return
	_ready = true
	font_body = SystemFont.new()
	font_body.font_names = PackedStringArray(["Georgia", "PT Serif", "Times New Roman", "Noto Serif", "DejaVu Serif", "serif"])
	font_body.font_weight = 400
	font_body.allow_system_fallback = true

	font_bold = SystemFont.new()
	font_bold.font_names = font_body.font_names
	font_bold.font_weight = 700
	font_bold.allow_system_fallback = true

	font_italic = SystemFont.new()
	font_italic.font_names = font_body.font_names
	font_italic.font_weight = 400
	font_italic.font_italic = true
	font_italic.allow_system_fallback = true

	font_mono = SystemFont.new()
	font_mono.font_names = PackedStringArray(["Courier New", "Consolas", "DejaVu Sans Mono", "Liberation Mono", "monospace"])
	font_mono.font_weight = 700
	font_mono.allow_system_fallback = true

	font_mono_reg = SystemFont.new()
	font_mono_reg.font_names = font_mono.font_names
	font_mono_reg.font_weight = 400
	font_mono_reg.allow_system_fallback = true

	var ph: int = btn_pad_h()
	var pv: int = btn_pad_v()
	var bfs: int = 15 if mobile else 14

	theme = Theme.new()
	theme.default_font = font_body
	theme.default_font_size = 16 if mobile else 15
	# Button
	theme.set_stylebox("normal", "Button", sb(C_PAPER_DARK, C_INK_SOFT, 1, 0, ph, pv))
	theme.set_stylebox("hover", "Button", sb(C_PAPER_LIGHT, C_INK, 1, 0, ph, pv))
	theme.set_stylebox("pressed", "Button", sb(C_GOLD, C_INK, 1, 0, ph, pv))
	theme.set_stylebox("disabled", "Button", sb(Color(0.78, 0.75, 0.66, 1), C_INK_FAINT, 1, 0, ph, pv))
	theme.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	theme.set_color("font_color", "Button", C_INK)
	theme.set_color("font_hover_color", "Button", C_INK)
	theme.set_color("font_pressed_color", "Button", C_INK)
	theme.set_color("font_hover_pressed_color", "Button", C_INK)
	theme.set_color("font_disabled_color", "Button", C_INK_FAINT)
	theme.set_font("font", "Button", font_bold)
	theme.set_font_size("font_size", "Button", bfs)
	# Label
	theme.set_color("font_color", "Label", C_INK)
	theme.set_font("font", "Label", font_body)
	theme.set_font_size("font_size", "Label", 16 if mobile else 15)
	# PanelContainer
	theme.set_stylebox("panel", "PanelContainer", sb(C_PAPER, C_INK_SOFT, 1, 0, 10, 10))
	# OptionButton
	theme.set_stylebox("normal", "OptionButton", sb(C_PAPER_LIGHT, C_INK_SOFT, 1, 0, ph, pv))
	theme.set_stylebox("hover", "OptionButton", sb(Color(1, 0.98, 0.9, 1), C_INK, 1, 0, ph, pv))
	theme.set_stylebox("pressed", "OptionButton", sb(C_PAPER_DARK, C_INK, 1, 0, ph, pv))
	theme.set_stylebox("focus", "OptionButton", StyleBoxEmpty.new())
	theme.set_stylebox("disabled", "OptionButton", sb(Color(0.78, 0.75, 0.66, 1), C_INK_FAINT, 1, 0, ph, pv))
	theme.set_color("font_color", "OptionButton", C_INK)
	theme.set_color("font_hover_color", "OptionButton", C_INK)
	theme.set_color("font_pressed_color", "OptionButton", C_INK)
	theme.set_color("font_disabled_color", "OptionButton", C_INK_FAINT)
	theme.set_font("font", "OptionButton", font_bold)
	theme.set_font_size("font_size", "OptionButton", bfs)
	# PopupMenu
	theme.set_stylebox("panel", "PopupMenu", sb(C_PAPER_LIGHT, C_INK_SOFT, 1, 0, 4, 4))
	theme.set_stylebox("hover", "PopupMenu", sb(C_GREEN, C_GREEN, 0, 0, 4, 4))
	theme.set_color("font_color", "PopupMenu", C_INK)
	theme.set_color("font_hover_color", "PopupMenu", C_CREAM)
	theme.set_font("font", "PopupMenu", font_body)
	theme.set_font_size("font_size", "PopupMenu", 16 if mobile else 14)
	theme.set_constant("v_separation", "PopupMenu", 16 if mobile else 6)
	# Tooltip
	theme.set_stylebox("panel", "TooltipPanel", sb(C_DARK, C_GOLD_DARK, 1, 0, 8, 6))
	theme.set_color("font_color", "TooltipLabel", C_CREAM)
	theme.set_font("font", "TooltipLabel", font_body)
	theme.set_font_size("font_size", "TooltipLabel", 13)
	# ScrollContainer
	theme.set_stylebox("panel", "ScrollContainer", StyleBoxEmpty.new())
	# RichTextLabel
	theme.set_color("default_color", "RichTextLabel", C_INK)
	theme.set_font("normal_font", "RichTextLabel", font_body)
	theme.set_font_size("normal_font_size", "RichTextLabel", 14)


static func sb(bg: Color, border: Color, bw: int = 1, radius: int = 0, pad_h: int = 0, pad_v: int = 0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(bw)
	s.set_corner_radius_all(radius)
	s.content_margin_left = pad_h
	s.content_margin_right = pad_h
	s.content_margin_top = pad_v
	s.content_margin_bottom = pad_v
	s.anti_aliasing = false
	return s


static func _kind_colors(kind: String) -> Dictionary:
	match kind:
		"primary":
			return {"bg": Color(0.184, 0.290, 0.204, 1), "border": Color(0.09, 0.14, 0.10, 1), "text": C_CREAM, "hover_bg": Color(0.245, 0.365, 0.255, 1), "hover_border": C_GOLD, "press_bg": C_GOLD, "press_text": C_INK}
		"gold":
			return {"bg": C_GOLD, "border": C_INK, "text": C_INK, "hover_bg": Color(0.90, 0.75, 0.40, 1), "hover_border": C_INK, "press_bg": C_PAPER_DARK, "press_text": C_INK}
		"danger":
			return {"bg": C_RED, "border": C_RED_DARK, "text": C_CREAM, "hover_bg": Color(0.80, 0.32, 0.22, 1), "hover_border": C_INK, "press_bg": C_RED_DARK, "press_text": C_CREAM}
		"ghost":
			return {"bg": Color(0, 0, 0, 0), "border": C_INK_SOFT, "text": C_INK, "hover_bg": C_PAPER_LIGHT, "hover_border": C_INK, "press_bg": C_PAPER_DARK, "press_text": C_INK}
		"dark":
			return {"bg": C_DARK2, "border": C_DARK_LINE, "text": C_CREAM, "hover_bg": Color(0.23, 0.28, 0.22, 1), "hover_border": C_GOLD, "press_bg": C_GOLD, "press_text": C_INK}
		"dark_on":
			return {"bg": C_GOLD, "border": C_GOLD, "text": C_INK, "hover_bg": Color(0.90, 0.75, 0.40, 1), "hover_border": C_CREAM, "press_bg": C_PAPER_DARK, "press_text": C_INK}
		"soft":
			return {"bg": C_PAPER_LIGHT, "border": C_INK_SOFT, "text": C_INK, "hover_bg": Color(1, 0.98, 0.9, 1), "hover_border": C_INK, "press_bg": C_PAPER_DARK, "press_text": C_INK}
		"green_soft":
			return {"bg": C_GREEN_SOFT, "border": C_GREEN_L, "text": C_INK, "hover_bg": Color(0.9, 0.94, 0.85, 1), "hover_border": C_GREEN, "press_bg": C_GOLD, "press_text": C_INK}
		_:
			return {"bg": C_PAPER_DARK, "border": C_INK_SOFT, "text": C_INK, "hover_bg": C_PAPER_LIGHT, "hover_border": C_INK, "press_bg": C_GOLD, "press_text": C_INK}


static func style_button(b: Button, kind: String) -> void:
	var k: Dictionary = _kind_colors(kind)
	var ph: int = btn_pad_h()
	var pv: int = btn_pad_v()
	b.add_theme_stylebox_override("normal", sb(k.bg, k.border, 1, 0, ph, pv))
	b.add_theme_stylebox_override("hover", sb(k.hover_bg, k.hover_border, 1, 0, ph, pv))
	b.add_theme_stylebox_override("pressed", sb(k.press_bg, k.press_bg, 1, 0, ph, pv + 1))
	b.add_theme_stylebox_override("disabled", sb(Color(0.74, 0.71, 0.62, 0.75), Color(0.55, 0.52, 0.44, 0.8), 1, 0, ph, pv))
	b.add_theme_color_override("font_color", k.text)
	b.add_theme_color_override("font_hover_color", k.text if kind != "dark" else C_CREAM)
	b.add_theme_color_override("font_pressed_color", k.press_text)
	b.add_theme_color_override("font_hover_pressed_color", k.press_text)
	b.add_theme_color_override("font_focus_color", k.text)
	b.add_theme_color_override("font_disabled_color", Color(0.42, 0.40, 0.33, 1) if kind in ["normal", "ghost", "soft", "gold"] else Color(0.58, 0.56, 0.48, 1))


static func button(text: String, kind: String = "normal", font_size: int = 14, min_h: int = 34) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	if mobile:
		min_h = maxi(min_h, 44)
		font_size += 1
	b.custom_minimum_size = Vector2(0, min_h)
	b.add_theme_font_size_override("font_size", font_size)
	b.add_theme_font_override("font", font_bold)
	if kind != "normal":
		style_button(b, kind)
	return b


static func label(text: String, size: int = 15, color: Color = C_INK, font: String = "body", wrap: bool = false) -> Label:
	var l := Label.new()
	l.text = text
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_font_override("font", _font(font))
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.add_theme_constant_override("line_spacing", 2)
	return l


static func _font(kind: String) -> Font:
	match kind:
		"bold":
			return font_bold
		"mono":
			return font_mono
		"mono_reg":
			return font_mono_reg
		"italic":
			return font_italic
		_:
			return font_body


static func panel(bg: Color = C_PAPER, border: Color = C_INK_SOFT, bw: int = 1, pad: int = 10) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", sb(bg, border, bw, 0, pad, pad))
	return p


static func spacer(expand_h: bool = true, expand_v: bool = false, min_w: int = 0, min_h: int = 0) -> Control:
	var c := Control.new()
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if expand_h:
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if expand_v:
		c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	c.custom_minimum_size = Vector2(min_w, min_h)
	return c


static func gap(h: int) -> Control:
	var c := Control.new()
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.custom_minimum_size = Vector2(0, h)
	return c


static func hline(color: Color = C_INK_SOFT) -> ColorRect:
	var r := ColorRect.new()
	r.color = color
	r.custom_minimum_size = Vector2(0, 1)
	r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


static func clear(node: Node) -> void:
	for c in node.get_children():
		node.remove_child(c)
		c.queue_free()


static func token_style(p: PanelContainer, bg: Color, size: int = 28) -> void:
	p.custom_minimum_size = Vector2(size, size)
	p.add_theme_stylebox_override("panel", sb(bg, C_CREAM, 2, int(size * 0.5), 0, 0))


static func rating_word(score: float) -> String:
	if score >= 80.0:
		return "ОТЛИЧНО"
	if score >= 62.0:
		return "ХОРОШО"
	if score >= 42.0:
		return "УДОВЛЕТВОРИТЕЛЬНО"
	return "НЕУДОВЛЕТВОРИТЕЛЬНО"


static func rating_color(score: float) -> Color:
	if score >= 62.0:
		return Color(0.52, 0.72, 0.42, 1.0)
	if score >= 42.0:
		return C_GOLD
	return Color(0.90, 0.45, 0.34, 1.0)


## Заменяет «мышиные» формулировки на «сенсорные» для мобильной версии.
static func touch_text(s: String) -> String:
	if not mobile:
		return s
	return s.replace("Кликайте", "Касайтесь").replace("кликайте", "касайтесь").replace("Кликните", "Коснитесь").replace("кликните", "коснитесь").replace("кликами", "касаниями").replace("Клик по карте", "Касание карты").replace("клик по карте", "касание карты").replace("ЛКМ", "касание").replace("ПКМ", "кнопка отмены")
