class_name LegendBar
extends Control
## Условные обозначения под картой (на тёмном фоне).
## compact = true — укороченный вариант для узкого экрана телефона.

var compact: bool = false


func _init() -> void:
	custom_minimum_size = Vector2(0, 26)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	var y: float = size.y * 0.5
	var x: float = 8.0
	var fl: int = 11 if compact else 13
	var tr: float = 8.0 if compact else 9.0
	var gap: float = 8.0 if compact else 16.0
	var items: Array = []
	var short_names := {"boat": "Лодка", "mobile": "Моб.", "reserve": "Резерв"}
	for key in ["foot", "secret", "kpp", "boat", "mobile", "reserve"]:
		var t: Dictionary = GameData.PATROL_TYPES[key]
		var nm: String = str(short_names.get(key, t.short)) if compact else str(t.short)
		items.append({"kind": "token", "color": t.color, "letter": t.letter, "text": nm})
	for it in items:
		x = _token_item(x, y, it.color, it.letter, it.text, fl, tr, gap)
	x = _ring_item(x, y, "?", "Тревога" if not compact else "", fl, tr, gap)
	x = _diamond_item(x, y, "!", "Нарушитель" if not compact else "", fl, tr, gap)
	if not compact:
		x = _trace_item(x, y, "Следы", fl)
		x = _sensor_item(x, y, "Датчик", fl)
	# подсказка справа (только на широком экране)
	if not compact:
		var hint: String = "ЛКМ — выбрать / указать · ПКМ — отмена"
		var hw: float = Ui.font_mono.get_string_size(hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
		if x + hw + 16.0 < size.x:
			draw_string(Ui.font_mono, Vector2(size.x - hw - 8.0, y + 4.0), hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Ui.C_CREAM_DIM)


func _label(x: float, y: float, text: String, fs: int, gap: float) -> float:
	if text == "":
		return x + gap
	draw_string(Ui.font_body, Vector2(x, y + 4.5), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Ui.C_CREAM)
	return x + Ui.font_body.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + gap


func _token_item(x: float, y: float, bg: Color, letter: String, text: String, fs: int, tr: float, gap: float) -> float:
	var c := Vector2(x + tr, y)
	draw_circle(c, tr, bg)
	draw_arc(c, tr, 0.0, TAU, 20, Ui.C_CREAM, 1.5, true)
	var lf: int = 11 if compact else 12
	var sz: float = Ui.font_mono.get_string_size(letter, HORIZONTAL_ALIGNMENT_LEFT, -1, lf).x
	draw_string(Ui.font_mono, Vector2(c.x - sz * 0.5, c.y + (3.8 if compact else 4.2)), letter, HORIZONTAL_ALIGNMENT_LEFT, -1, lf, Ui.C_CREAM)
	x += tr * 2.0 + 2.0
	return _label(x, y, text, fs, gap)


func _ring_item(x: float, y: float, letter: String, text: String, fs: int, tr: float, gap: float) -> float:
	var c := Vector2(x + tr, y)
	draw_arc(c, tr - 0.5, 0.0, TAU, 20, Color(0.86, 0.46, 0.36, 1.0), 2.0, true)
	var sz: float = Ui.font_mono.get_string_size(letter, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
	draw_string(Ui.font_mono, Vector2(c.x - sz * 0.5, c.y + 4.2), letter, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.86, 0.46, 0.36, 1.0))
	x += tr * 2.0 + 2.0
	return _label(x, y, text, fs, gap)


func _diamond_item(x: float, y: float, letter: String, text: String, fs: int, tr: float, gap: float) -> float:
	var c := Vector2(x + tr, y)
	var r: float = tr - 1.0
	var pts := PackedVector2Array([c + Vector2(0, -r), c + Vector2(r, 0), c + Vector2(0, r), c + Vector2(-r, 0)])
	draw_colored_polygon(pts, Color(0.74, 0.20, 0.13, 1.0))
	draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[3], pts[0]]), Ui.C_CREAM, 1.5, true)
	var lf: int = 11 if compact else 12
	var sz: float = Ui.font_mono.get_string_size(letter, HORIZONTAL_ALIGNMENT_LEFT, -1, lf).x
	draw_string(Ui.font_mono, Vector2(c.x - sz * 0.5, c.y + (3.8 if compact else 4.2)), letter, HORIZONTAL_ALIGNMENT_LEFT, -1, lf, Ui.C_CREAM)
	x += tr * 2.0 + 2.0
	return _label(x, y, text, fs, gap)


func _trace_item(x: float, y: float, text: String, fs: int) -> float:
	var c := Vector2(x + 9.0, y)
	draw_circle(c, 6.0, Color(0.62, 0.45, 0.24, 1.0))
	draw_arc(c, 6.0, 0.0, TAU, 16, Color(0.96, 0.92, 0.82, 0.9), 1.3, true)
	draw_circle(c + Vector2(-2.0, -1.2), 1.4, Color(0.96, 0.92, 0.82, 0.9))
	draw_circle(c + Vector2(1.8, 1.6), 1.4, Color(0.96, 0.92, 0.82, 0.9))
	x += 22.0
	return _label(x, y, text, fs, 16.0)


func _sensor_item(x: float, y: float, text: String, fs: int) -> float:
	var c := Vector2(x + 9.0, y)
	draw_rect(Rect2(c - Vector2(5.5, 5.5), Vector2(11, 11)), Ui.C_GREEN, true)
	draw_rect(Rect2(c - Vector2(5.5, 5.5), Vector2(11, 11)), Ui.C_CREAM, false, 1.4)
	draw_line(c + Vector2(1.5, -5.5), c + Vector2(1.5, -10.5), Ui.C_CREAM, 1.3, true)
	x += 22.0
	return _label(x, y, text, fs, 16.0)
