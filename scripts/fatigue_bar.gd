class_name FatigueBar
extends Control
## Небольшая шкала усталости бойца.

var value: float = 0.0


func _init(v: float = 0.0, w: int = 58, h: int = 8) -> void:
	value = v
	custom_minimum_size = Vector2(w, h)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func set_value(v: float) -> void:
	value = v
	queue_redraw()


func _draw() -> void:
	var full := Rect2(Vector2.ZERO, size)
	draw_rect(full, Color(0.22, 0.19, 0.12, 0.22), true)
	var frac: float = clampf(value / 100.0, 0.0, 1.0)
	var col := Color(0.33, 0.50, 0.28, 1.0)
	if value >= 70.0:
		col = Color(0.72, 0.28, 0.18, 1.0)
	elif value >= 40.0:
		col = Color(0.80, 0.62, 0.22, 1.0)
	if frac > 0.0:
		draw_rect(Rect2(0.0, 0.0, size.x * frac, size.y), col, true)
	draw_rect(full, Color(0.35, 0.30, 0.20, 0.65), false, 1.0)
