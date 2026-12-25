class_name MapView
extends Control
## Отрисовка штабной карты участка и обработка кликов.
## Карта рисуется процедурно (без внешних текстур) в стиле топографической карты 1980-х.

signal map_clicked(tile: Vector2)
signal map_right_clicked()
signal plan_clicked(plan_id: int)

const MAP_BASE := Color(0.847, 0.796, 0.639, 1.0)
const C_FOREST := Color(0.60, 0.665, 0.45, 1.0)
const C_FOREST_DARK := Color(0.33, 0.42, 0.25, 1.0)
const C_SWAMP := Color(0.69, 0.735, 0.63, 1.0)
const C_SWAMP_DARK := Color(0.36, 0.48, 0.48, 1.0)
const C_HILLS := Color(0.80, 0.725, 0.555, 1.0)
const C_HILL_LINE := Color(0.52, 0.42, 0.27, 0.62)
const C_VILLAGE := Color(0.855, 0.80, 0.645, 1.0)
const C_ROAD_CASE := Color(0.50, 0.35, 0.20, 1.0)
const C_ROAD_IN := Color(0.80, 0.69, 0.48, 1.0)
const C_BORDER := Color(0.60, 0.21, 0.15, 1.0)
const C_KSP := Color(0.38, 0.28, 0.14, 1.0)
const C_COMMS := Vector2(18.2, 10.2)

var state: GameState
var map: MapData
var selected_plan_id: int = -1
var editor: Dictionary = {}
var hover_tile: Vector2 = Vector2(-1.0, -1.0)
var hover_plan_id: int = -1
var show_plan_routes: bool = true

var _tp: float = 30.0
var _origin: Vector2 = Vector2.ZERO
var _token_pos: Dictionary = {}
var _route_cache: Dictionary = {}
var _anim: float = 0.0
var _redraw_t: float = 0.0
var _compact: bool = false
var _tok_r: float = 11.0
var _snow: bool = false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_process(true)


func setup(game_state: GameState) -> void:
	state = game_state
	map = state.map
	_route_cache.clear()


func refresh() -> void:
	_route_cache.clear()
	queue_redraw()


func _process(delta: float) -> void:
	_anim += delta
	_redraw_t += delta
	# на телефоне и в паузе перерисовываем реже, чтобы экономить батарею
	var interval: float = 0.05
	if Ui.mobile and (state == null or state.speed == 0 or state.mode != "execution"):
		interval = 0.14
	if _redraw_t >= interval:
		_redraw_t = 0.0
		queue_redraw()


# ------------------------------------------------------------------ геометрия

func _layout() -> void:
	var ml: float = 14.0
	var mr: float = 14.0
	var mt: float = 12.0
	var mb: float = 12.0
	_tp = minf((size.x - ml - mr) / float(MapData.COLS), (size.y - mt - mb) / float(MapData.ROWS))
	_origin = Vector2((size.x - _tp * float(MapData.COLS)) * 0.5, (size.y - _tp * float(MapData.ROWS)) * 0.5)
	_compact = _tp < 23.0
	_tok_r = 9.0 if _compact else 11.0


func to_px(tile: Vector2) -> Vector2:
	return _origin + tile * _tp


func to_tile(px: Vector2) -> Vector2:
	return (px - _origin) / _tp


func _h(x: int, y: int, salt: int) -> float:
	return map._hash01(x, y, salt)


func _in_map(tile: Vector2) -> bool:
	return tile.x >= 0.0 and tile.y >= 0.0 and tile.x < float(MapData.COLS) and tile.y < float(MapData.ROWS)


# ------------------------------------------------------------------ ввод

func _gui_input(event: InputEvent) -> void:
	if state == null:
		return
	if event is InputEventMouseMotion:
		var tile: Vector2 = to_tile(event.position)
		if _in_map(tile):
			hover_tile = tile
			hover_plan_id = _plan_at_px(event.position)
		else:
			hover_tile = Vector2(-1.0, -1.0)
			hover_plan_id = -1
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if editor.is_empty():
				var pid: int = _plan_at_px(event.position)
				if pid >= 0:
					plan_clicked.emit(pid)
					accept_event()
					return
			var tile2: Vector2 = to_tile(event.position)
			if _in_map(tile2):
				map_clicked.emit(tile2)
			accept_event()
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			map_right_clicked.emit()
			accept_event()


func _plan_at_px(px: Vector2) -> int:
	var hit_r: float = maxf(16.0, _tok_r + 10.0)
	for id in _token_pos.keys():
		var tp: Vector2 = _token_pos[id]
		if tp.distance_to(px) <= hit_r:
			return int(id)
	return -1


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_EXIT:
		hover_tile = Vector2(-1.0, -1.0)
		hover_plan_id = -1


func _get_tooltip(at_position: Vector2) -> String:
	if state == null:
		return ""
	var pid: int = _plan_at_px(at_position)
	if pid >= 0:
		var p: Dictionary = state.plan_by_id(pid)
		if not p.is_empty():
			var lines: Array = [p.label, state.plan_brief(p)]
			if state.mode == "planning":
				lines.append(state.plan_time_text(p))
			else:
				lines.append(state.plan_status_text(p))
			lines.append("Нажмите, чтобы выбрать наряд.")
			return "\n".join(lines)
	var tile: Vector2 = to_tile(at_position)
	if _in_map(tile):
		var x: int = int(floor(tile.x))
		var y: int = int(floor(tile.y))
		var tx: int = int(floor(tile.x))
		var ty: int = int(floor(tile.y))
		var nm: String = MapData.TERRAIN_NAMES[map.terrain_at_tile(tx, ty)]
		var txt: String = "Квадрат %02d-%02d · %s" % [x + 1, y + 1, nm]
		if y < 2:
			txt += " (сопредельная сторона)"
		if x >= 24 and state.mode == "execution":
			pass
		if state.mode == "planning" and editor.is_empty():
			txt += "\nЛКМ — выбрать наряд, ПКМ — снять выделение."
		elif not editor.is_empty():
			if str(editor.get("type", "")) == "boat":
				txt += "\nЛКМ — указать точку на русле реки, ПКМ — отменить последнюю."
			else:
				txt += "\nЛКМ — выбрать клетку (точка встанет в её центр), ПКМ — отменить последнюю."
		elif state.mode == "execution":
			txt += "\nВыберите наряд и кликните по клетке, чтобы направить его туда."
		return txt
	return ""


# ------------------------------------------------------------------ отрисовка

func _draw() -> void:
	if state == null:
		return
	_layout()
	_snow = state.has_snow_cover()
	_token_pos.clear()
	# фон-подложка и рамка карты
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.86, 0.815, 0.69, 1.0), true)
	var full := Rect2(_origin, Vector2(MapData.COLS, MapData.ROWS) * _tp)
	draw_rect(Rect2(full.position - Vector2(5, 5), full.size + Vector2(10, 10)), Color(0.30, 0.25, 0.15, 1.0), true)
	draw_rect(full, MAP_BASE, true)
	_draw_terrain(full)
	_draw_river_and_roads()
	_draw_border_zone(full)
	_draw_grid(full)
	_draw_sector_bounds(full)
	_draw_sensors()
	_draw_decor(full)
	_draw_outpost_and_village(full)
	_draw_outpost_state()
	# маршруты и наряды
	if show_plan_routes:
		_draw_plan_routes()
	_draw_traces()
	_draw_alerts()
	_draw_tokens()
	_draw_violators()
	if not editor.is_empty():
		_draw_editor_preview()
	_draw_weather_fx(full)
	_draw_hover(full)
	# рамка поверх
	draw_rect(full, Color(0.20, 0.17, 0.10, 1.0), false, 2.0)


## Погодные эффекты на карте: дождь, снег, туман, гроза (ливень и молнии), метель.
func _draw_weather_fx(full: Rect2) -> void:
	if state == null or state.mode == "intro" or state.mode == "end":
		return
	var w: String = state.weather
	if w not in ["rain", "snow", "fog", "storm", "blizzard"]:
		return
	var r := full.grow(-1.0)
	if w in ["rain", "storm"]:
		var heavy: bool = w == "storm"
		if heavy:
			draw_rect(r, Color(0.14, 0.20, 0.29, 0.15), true)
		var drops: int = 120 if heavy else 64
		for i in range(drops):
			var bx: float = _h(i, 1, 900)
			var ph: float = _h(i, 2, 900)
			var sp: float = (1.0 + _h(i, 3, 900) * 0.8) * (1.4 if heavy else 1.0)
			var prog: float = fposmod(ph + _anim * sp, 1.0)
			var x: float = r.position.x + fposmod(bx * r.size.x + prog * _tp * 1.2, r.size.x)
			var y: float = r.position.y + prog * (r.size.y + 16.0) - 8.0
			var dcol: Color = Color(0.15, 0.26, 0.40, 0.52) if heavy else Color(0.20, 0.31, 0.44, 0.36)
			var dlen: float = _tp * (0.85 if heavy else 0.55)
			draw_line(Vector2(x, y), Vector2(x - _tp * 0.24, y + dlen), dcol, maxf(1.0, _tp * 0.045), true)
		if heavy:
			# вспышка молнии примерно раз в 6 секунд: засветка и ломаная линия
			var lt: float = fposmod(_anim, 6.3)
			if lt < 0.16:
				var fl: float = (0.16 - lt) / 0.16
				draw_rect(r, Color(1.0, 0.98, 0.86, 0.32 * fl), true)
				var bolt_i: int = int(_anim / 6.3)
				var lx: float = r.position.x + (0.12 + 0.76 * _h(bolt_i, 7, 905)) * r.size.x
				var pts := PackedVector2Array()
				var yy: float = r.position.y
				var k: int = 0
				while yy < r.position.y + r.size.y * 0.66 and k < 9:
					pts.append(Vector2(lx, yy))
					lx += (_h(k, bolt_i, 906) - 0.5) * _tp * 1.4
					yy += r.size.y * 0.075
					k += 1
				if pts.size() >= 2:
					draw_polyline(pts, Color(1.0, 0.97, 0.78, 0.9 * fl), maxf(2.0, _tp * 0.09), true)
					draw_polyline(pts, Color(0.75, 0.85, 1.0, 0.5 * fl), maxf(4.0, _tp * 0.2), true)
	elif w in ["snow", "blizzard"]:
		var heavy2: bool = w == "blizzard"
		if heavy2:
			draw_rect(r, Color(0.55, 0.63, 0.76, 0.14), true)
		var flakes: int = 120 if heavy2 else 60
		for i in range(flakes):
			var bx2: float = _h(i, 11, 901)
			var ph2: float = _h(i, 12, 901)
			var sp2: float = (0.10 + _h(i, 13, 901) * 0.10) * (1.6 if heavy2 else 1.0)
			var prog2: float = fposmod(ph2 + _anim * sp2, 1.0)
			var wind: float = (_anim * 1.25 if heavy2 else 0.0) + sin(_anim * 1.3 + ph2 * 20.0) * 0.3
			var x2: float = r.position.x + fposmod(bx2 * r.size.x + wind * _tp, r.size.x)
			var y2: float = r.position.y + prog2 * r.size.y
			var rad: float = (1.6 + _h(i, 14, 901) * 1.9) * (0.85 if heavy2 else 1.0)
			# тень-подложка, чтобы снежинки читались и на светлом снежном покрове
			draw_circle(Vector2(x2 + 0.9, y2 + 1.0), rad, Color(0.50, 0.61, 0.76, 0.30))
			draw_circle(Vector2(x2, y2), rad, Color(1.0, 1.0, 1.0, 0.95))
			if heavy2:
				# ветер: короткие снежные струи
				draw_line(Vector2(x2, y2), Vector2(x2 - _tp * 0.42, y2 - _tp * 0.12), Color(1.0, 1.0, 1.0, 0.45), maxf(1.0, rad * 0.55), true)
	else:
		# туман: медленно плывущие полупрозрачные полосы
		var span: float = r.size.x + 120.0
		for i in range(6):
			var cx0: float = _h(i, 21, 902) * span
			var cx: float = r.position.x + fposmod(cx0 + _anim * (3.0 + float(i) * 1.3), span) - 60.0
			var cy: float = r.position.y + (0.12 + 0.16 * float(i)) * r.size.y
			draw_circle(Vector2(cx, cy), r.size.x * 0.24, Color(0.94, 0.95, 0.96, 0.11))


func _draw_terrain(full: Rect2) -> void:
	for y in range(MapData.ROWS):
		for x in range(MapData.COLS):
			var t: int = map.terrain[y][x]
			var r := Rect2(_origin + Vector2(x, y) * _tp, Vector2(_tp + 0.6, _tp + 0.6))
			var j: float = (_h(x, y, 301) - 0.5) * 0.045
			var col: Color = MAP_BASE
			match t:
				MapData.Terrain.FOREST:
					col = C_FOREST
				MapData.Terrain.SWAMP:
					col = C_SWAMP
				MapData.Terrain.HILLS:
					col = C_HILLS
				MapData.Terrain.VILLAGE:
					col = C_VILLAGE
				_:
					col = MAP_BASE
			col = Color(col.r + j, col.g + j, col.b + j, 1.0)
			# зимой (снежный покров) палитра местности светлеет
			if _snow:
				col = col.lerp(Color(0.93, 0.945, 0.935, 1.0), 0.58)
			draw_rect(r, col, true)
			_draw_tile_glyphs(x, y, t)
	# лёгкое затемнение сопредельной стороны
	draw_rect(Rect2(_origin, Vector2(float(MapData.COLS) * _tp, MapData.BORDER_Y * _tp)), Color(0.45, 0.30, 0.16, 0.06), true)


func _draw_tile_glyphs(x: int, y: int, t: int) -> void:
	var c: Vector2 = _origin + Vector2(x + 0.5, y + 0.5) * _tp
	match t:
		MapData.Terrain.FOREST:
			if _h(x, y, 311) < 0.7:
				_tree(c + Vector2((_h(x, y, 312) - 0.5) * 0.55, (_h(x, y, 313) - 0.5) * 0.55) * _tp)
			if _h(x, y, 314) < 0.65 and not _compact:
				_tree(c + Vector2((_h(x, y, 315) - 0.5) * 0.7, (_h(x, y, 316) - 0.5) * 0.7) * _tp)
			if _h(x, y, 317) < 0.3 and not _compact:
				_tree(c + Vector2((_h(x, y, 318) - 0.5) * 0.75, (_h(x, y, 319) - 0.5) * 0.75) * _tp)
		MapData.Terrain.SWAMP:
			var sw_col: Color = C_SWAMP_DARK.lerp(Color(0.58, 0.68, 0.76, 1.0), 0.45 if _snow else 0.0)
			for k in range(3):
				var off: Vector2 = Vector2((_h(x, y, 320 + k) - 0.5) * 0.5, (float(k) - 1.0) * 0.24 + (_h(x, y, 330 + k) - 0.5) * 0.1) * _tp
				var ln: float = (0.16 + 0.12 * _h(x, y, 340 + k)) * _tp
				draw_line(c + off - Vector2(ln, 0), c + off + Vector2(ln, 0), sw_col, 1.6, true)
				draw_line(c + off + Vector2(-ln * 0.4, 0), c + off + Vector2(-ln * 0.55, -3.0), sw_col, 1.2, true)
		MapData.Terrain.HILLS:
			var base := c + Vector2(0.0, 0.12 * _tp)
			var hl: Color = C_HILL_LINE.lerp(Color(0.52, 0.58, 0.68, 0.7), 0.45 if _snow else 0.0)
			draw_arc(base, _tp * 0.36, PI * 1.08, PI * 1.92, 10, hl, 1.5, true)
			draw_arc(base + Vector2(0.04 * _tp, 0.05 * _tp), _tp * 0.22, PI * 1.08, PI * 1.92, 8, hl, 1.3, true)
			if _h(x, y, 351) < 0.35:
				draw_arc(base + Vector2(-0.18 * _tp, 0.16 * _tp), _tp * 0.2, PI * 1.05, PI * 1.9, 6, Color(hl.r, hl.g, hl.b, 0.4), 1.1, true)
		MapData.Terrain.FIELD:
			if _h(x, y, 361) > 0.72 and not _snow:
				var p: Vector2 = c + Vector2((_h(x, y, 362) - 0.5) * 0.5, (_h(x, y, 363) - 0.5) * 0.5) * _tp
				for k in range(3):
					draw_line(p + Vector2(float(k - 1) * 3.2, 0), p + Vector2(float(k - 1) * 3.2 - 1.5, -3.2), Color(0.42, 0.45, 0.27, 0.5), 1.0, true)


func _tree(p: Vector2) -> void:
	draw_line(p + Vector2(0, _tp * 0.04), p + Vector2(0, _tp * 0.16), Color(0.34, 0.27, 0.16, 0.8), 1.4, true)
	var crown: Color = C_FOREST_DARK
	var rim: Color = Color(0.25, 0.33, 0.19, 0.6)
	if _snow:
		crown = C_FOREST_DARK.lerp(Color(0.82, 0.88, 0.90, 1.0), 0.45)
		rim = Color(0.97, 0.98, 1.0, 0.75)
	draw_circle(p, _tp * 0.115, Color(crown.r, crown.g, crown.b, 0.85))
	draw_arc(p, _tp * 0.115, PI, TAU, 8, rim, 1.0, true)


func _clip_poly_px(poly: Array, rect: Rect2) -> PackedVector2Array:
	# обрезает полилинию по прямоугольнику карты, чтобы русло и тракт не вылезали за рамку
	var out := PackedVector2Array()
	for i in range(poly.size() - 1):
		var a: Vector2 = to_px(poly[i])
		var b: Vector2 = to_px(poly[i + 1])
		var seg: Array = _clip_line_rect(a, b, rect)
		if seg.size() != 2:
			continue
		if out.is_empty():
			out.append(seg[0])
		elif out[out.size() - 1].distance_to(seg[0]) > 0.9:
			out.append(seg[0])
		out.append(seg[1])
	return out


func _draw_river_and_roads() -> void:
	# река: несколько слоёв для мягких берегов; концы русла обрезаны ровно по рамке карты
	var map_rect := Rect2(_origin, Vector2(float(MapData.COLS), float(MapData.ROWS)) * _tp)
	var river_clip := map_rect.grow_individual(0.0, -_tp * 0.78, 0.0, -_tp * 0.78)
	var rp: PackedVector2Array = _clip_poly_px(map.river, river_clip)
	var bank: float = _tp * 1.62
	var water: float = _tp * 1.18
	var c_bank := Color(0.36, 0.50, 0.56, 1.0)
	var c_water := Color(0.50, 0.67, 0.74, 1.0)
	var c_hl := Color(0.74, 0.85, 0.88, 0.5)
	if _snow:
		# зимой река светлее, у берегов — ледяная кромка
		c_bank = Color(0.58, 0.69, 0.77, 1.0)
		c_water = Color(0.77, 0.87, 0.92, 1.0)
		c_hl = Color(0.97, 0.99, 1.0, 0.6)
	draw_polyline(rp, c_bank, bank, true)
	for p in rp:
		draw_circle(p, bank * 0.5, c_bank)
	draw_polyline(rp, c_water, water, true)
	for p in rp:
		draw_circle(p, water * 0.5, c_water)
	draw_polyline(rp, c_hl, _tp * 0.16, true)
	# тракт (тоже обрезан по рамке)
	var main_clip := map_rect.grow_individual(0.0, -_tp * 0.2, 0.0, -_tp * 0.2)
	var main: PackedVector2Array = _clip_poly_px(map.road_main, main_clip)
	var br: PackedVector2Array = _clip_poly_px(map.road_branch, map_rect)
	_draw_road_poly(main, _tp * 0.36, _tp * 0.18)
	_draw_road_poly(br, _tp * 0.24, 0.0)


func _draw_road_poly(pts: PackedVector2Array, w_case: float, w_in: float) -> void:
	var cc: Color = C_ROAD_CASE
	var ci: Color = C_ROAD_IN
	if _snow:
		cc = C_ROAD_CASE.lerp(Color(0.52, 0.54, 0.60, 1.0), 0.5)
		ci = C_ROAD_IN.lerp(Color(0.90, 0.91, 0.93, 1.0), 0.65)
	draw_polyline(pts, cc, w_case, true)
	for p in pts:
		draw_circle(p, w_case * 0.5, cc)
	if w_in > 0.0:
		draw_polyline(pts, ci, w_in, true)
		for p in pts:
			draw_circle(p, w_in * 0.5, ci)


func _draw_border_zone(full: Rect2) -> void:
	# штриховка сопредельной территории
	var zone := Rect2(full.position, Vector2(full.size.x, MapData.BORDER_Y * _tp))
	var sp: float = _tp * 0.55
	var n: int = int(ceil(zone.size.x / sp)) + int(ceil(zone.size.y / sp)) + 2
	var hatch_col := Color(0.45, 0.31, 0.17, 0.20)
	for i in range(n):
		var x_top: float = zone.position.x + float(i) * sp
		var a := Vector2(x_top, zone.position.y)
		var b := Vector2(x_top - zone.size.y, zone.position.y + zone.size.y)
		var seg: Array = _clip_line_rect(a, b, zone)
		if seg.size() == 2:
			draw_line(seg[0], seg[1], hatch_col, 1.0, true)
	# номера секторов
	for i in range(4):
		var c := to_px(Vector2(float(i) * 8.0 + 4.0, 0.62))
		if _compact:
			_text_center(c, str(i + 1), 15, Color(0.40, 0.23, 0.11, 0.88), Ui.font_mono)
		else:
			_text_center(c + Vector2(-14, 0), "СЕКТОР", 9, Color(0.36, 0.24, 0.11, 0.88), Ui.font_mono)
			_text_center(c + Vector2(22, 1), str(i + 1), 24, Color(0.40, 0.23, 0.11, 0.9), Ui.font_mono)
	# граница (штрих-пунктир)
	var y: float = MapData.BORDER_Y
	var x: float = 0.0
	while x < float(MapData.COLS):
		var x2: float = minf(x + 0.42, float(MapData.COLS))
		draw_line(to_px(Vector2(x, y)), to_px(Vector2(x2, y)), C_BORDER, maxf(2.2, _tp * 0.075), true)
		x += 0.42 + 0.10
		if x < float(MapData.COLS):
			var xd: float = minf(x + 0.07, float(MapData.COLS))
			draw_line(to_px(Vector2(x, y)), to_px(Vector2(xd, y)), C_BORDER, maxf(2.2, _tp * 0.075), true)
		x += 0.07 + 0.10
	# подпись границы
	if _compact:
		_text_bg(Vector2(full.position.x + 0.35 * _tp, to_px(Vector2(0, y)).y - 0.42 * _tp), "ГРАНИЦА СССР", 8, Color(0.52, 0.18, 0.13, 0.95), Color(0.86, 0.81, 0.67, 0.86), Ui.font_mono, 2.0, false)
	else:
		_text_bg(Vector2(full.position.x + 0.35 * _tp, to_px(Vector2(0, y)).y - 0.42 * _tp), "ГОСУДАРСТВЕННАЯ ГРАНИЦА СССР", maxi(9, int(_tp * 0.34)), Color(0.52, 0.18, 0.13, 0.95), Color(0.86, 0.81, 0.67, 0.86), Ui.font_mono, 3.0, false)
	# КСП
	var ky: float = MapData.KSP_Y
	draw_line(to_px(Vector2(0.25, ky)), to_px(Vector2(float(MapData.COLS) - 0.25, ky)), Color(C_KSP.r, C_KSP.g, C_KSP.b, 0.85), maxf(1.4, _tp * 0.05), true)
	var tx: float = 0.5
	while tx < float(MapData.COLS) - 0.4:
		draw_line(to_px(Vector2(tx, ky - 0.09)), to_px(Vector2(tx, ky + 0.09)), C_KSP, 1.6, true)
		tx += 0.22
	if _compact:
		_text_bg(Vector2(to_px(Vector2(0.35, ky)).x, to_px(Vector2(0, ky)).y - 0.44 * _tp), "КСП", 8, Color(0.33, 0.24, 0.12, 0.95), Color(0.86, 0.81, 0.67, 0.8), Ui.font_mono, 2.0, false)
	else:
		_text_bg(Vector2(to_px(Vector2(0.35, ky)).x, to_px(Vector2(0, ky)).y - 0.44 * _tp), "КСП · контрольно-следовая полоса", maxi(9, int(_tp * 0.32)), Color(0.33, 0.24, 0.12, 0.95), Color(0.86, 0.81, 0.67, 0.8), Ui.font_mono, 2.5, false)


func _clip_line_rect(a: Vector2, b: Vector2, r: Rect2) -> Array:
	var t0: float = 0.0
	var t1: float = 1.0
	var dx: float = b.x - a.x
	var dy: float = b.y - a.y
	var ps: Array = [-dx, dx, -dy, dy]
	var qs: Array = [a.x - r.position.x, r.end.x - a.x, a.y - r.position.y, r.end.y - a.y]
	for i in range(4):
		var p: float = ps[i]
		var q: float = qs[i]
		if absf(p) < 0.00001:
			if q < 0.0:
				return []
		else:
			var t: float = q / p
			if p < 0.0:
				if t > t1:
					return []
				if t > t0:
					t0 = t
			else:
				if t < t0:
					return []
				if t < t1:
					t1 = t
	return [a + Vector2(dx, dy) * t0, a + Vector2(dx, dy) * t1]


func _draw_grid(full: Rect2) -> void:
	for i in range(1, MapData.COLS):
		var c: Color = Color(0.25, 0.20, 0.12, 0.16 if i % 4 == 0 else 0.07)
		var x: float = _origin.x + float(i) * _tp
		draw_line(Vector2(x, full.position.y), Vector2(x, full.end.y), c, 1.0)
	for j in range(1, MapData.ROWS):
		var c2: Color = Color(0.25, 0.20, 0.12, 0.16 if j % 4 == 0 else 0.07)
		var y: float = _origin.y + float(j) * _tp
		draw_line(Vector2(full.position.x, y), Vector2(full.end.x, y), c2, 1.0)
	# засечки-координаты по краям (на маленькой карте не рисуем)
	if _compact:
		return
	for i in range(0, MapData.COLS, 4):
		_text_center(Vector2(_origin.x + (float(i) + 0.5) * _tp, full.end.y - 8.0), "%02d" % (i + 1), maxi(8, int(_tp * 0.28)), Color(0.2, 0.17, 0.1, 0.5), Ui.font_mono)
	for j in range(0, MapData.ROWS, 4):
		_text_center(Vector2(full.position.x + 10.0, _origin.y + (float(j) + 0.5) * _tp), "%02d" % (j + 1), maxi(8, int(_tp * 0.28)), Color(0.2, 0.17, 0.1, 0.5), Ui.font_mono)


## Границы секторов (каждые 8 клеток по фронту): вертикальные штриховые линии на всю карту.
func _draw_sector_bounds(full: Rect2) -> void:
	var col := Color(0.42, 0.28, 0.12, 0.58)
	if _snow:
		col = Color(0.30, 0.38, 0.52, 0.60)
	var w: float = maxf(1.6, _tp * 0.06)
	var dash: float = maxf(5.0, _tp * 0.36)
	var gap: float = maxf(3.5, _tp * 0.24)
	var border_y: float = to_px(Vector2(0.0, MapData.BORDER_Y)).y
	for i in range(1, 4):
		var x: float = _origin.x + float(i * 8) * _tp
		var y: float = full.position.y + 0.5
		while y < full.end.y - 0.5:
			var y2: float = minf(y + dash, full.end.y - 0.5)
			draw_line(Vector2(x, y), Vector2(x, y2), col, w, true)
			y += dash + gap
		# короткие засечки у верхнего края и на линии границы, чтобы граница читалась сразу
		draw_line(Vector2(x, full.position.y), Vector2(x, full.position.y + _tp * 0.16), col, w + 0.8, true)
		draw_line(Vector2(x, border_y - _tp * 0.11), Vector2(x, border_y + _tp * 0.11), col, w + 0.8, true)


## Подсветка клетки: квадрат по границам клетки с лёгкой заливкой.
func _draw_cell_box(tile: Vector2, col: Color, fill_alpha: float = 0.14, lw: float = 1.8) -> void:
	var tx: int = int(floor(tile.x))
	var ty: int = int(floor(tile.y))
	var r := Rect2(_origin + Vector2(tx, ty) * _tp, Vector2(_tp, _tp)).grow(-1.0)
	if fill_alpha > 0.0:
		draw_rect(r, Color(col.r, col.g, col.b, fill_alpha), true)
	draw_rect(r, Color(col.r, col.g, col.b, 0.9), false, lw)


func _draw_sensors() -> void:
	for i in range(MapData.SENSORS_X.size()):
		var p: Vector2 = to_px(Vector2(float(MapData.SENSORS_X[i]), MapData.KSP_Y + 0.26))
		var s: float = maxf(8.0, _tp * 0.55) if _compact else maxf(11.0, _tp * 0.38)
		var r := Rect2(p - Vector2(s, s) * 0.5, Vector2(s, s))
		var is_off: bool = int(state.disabled_sensor) == i
		draw_rect(r, Color(0.45, 0.45, 0.43, 1.0) if is_off else Ui.C_GREEN, true)
		draw_rect(r, Ui.C_CREAM, false, 1.4)
		if is_off:
			# неисправный датчик (событие дня): серый квадрат с красным крестом
			var kr: float = s * 0.42
			draw_line(p + Vector2(-kr, -kr), p + Vector2(kr, kr), Color(0.80, 0.22, 0.15, 0.95), 2.0, true)
			draw_line(p + Vector2(-kr, kr), p + Vector2(kr, -kr), Color(0.80, 0.22, 0.15, 0.95), 2.0, true)
		else:
			# антенна
			draw_line(p + Vector2(s * 0.15, -s * 0.5), p + Vector2(s * 0.15, -s * 0.95), Ui.C_CREAM, 1.4, true)
			draw_circle(p + Vector2(s * 0.15, -s * 0.98), 1.6, Ui.C_GOLD)
		var lcol: Color = Color(0.55, 0.16, 0.11, 0.95) if is_off else Color(0.16, 0.12, 0.06, 0.95)
		if _compact:
			_text_center(p + Vector2(0.0, s * 0.95 + 4.0), "С%d" % (i + 1), 8, lcol, Ui.font_mono)
		else:
			_text_center(p + Vector2(0.0, s * 0.95 + 5.0), "С-%d" % (i + 1), maxi(9, int(_tp * 0.3)), lcol, Ui.font_mono)


func _draw_decor(full: Rect2) -> void:
	# компас
	var c: Vector2 = _origin + Vector2(1.05, 18.65) * _tp
	var r: float = _tp * (0.68 if _compact else 0.55)
	draw_circle(c, r + 4.0, Color(0.90, 0.86, 0.75, 0.60))
	draw_arc(c, r, 0.0, TAU, 28, Color(0.25, 0.2, 0.12, 0.75), 1.5, true)
	var top: Vector2 = c + Vector2(0.0, -r * 0.82)
	draw_line(c + Vector2(0, r * 0.55), top, Color(0.55, 0.2, 0.14), 2.2, true)
	var left: Vector2 = top + Vector2(-r * 0.28, r * 0.5)
	var right: Vector2 = top + Vector2(r * 0.28, r * 0.5)
	draw_colored_polygon(PackedVector2Array([top, left, c]), Color(0.55, 0.2, 0.14))
	draw_colored_polygon(PackedVector2Array([top, right, c]), Color(0.72, 0.35, 0.25))
	draw_colored_polygon(PackedVector2Array([c + Vector2(0, r * 0.55), c + Vector2(-r * 0.2, r * 0.05), c + Vector2(r * 0.2, r * 0.05)]), Color(0.25, 0.2, 0.12, 0.75))
	_text_center(c + Vector2(0.0, -r - 8.0), "С", 9 if _compact else maxi(10, int(_tp * 0.36)), Color(0.25, 0.18, 0.1, 0.9), Ui.font_mono)
	# масштабная линейка
	var km: float = 2.0 if _compact else 3.0
	var segs: int = int(km)
	var w: float = km * _tp
	var sx: float = _origin.x + (9.2 if _compact else 19.6) * _tp
	var sy: float = _origin.y + 19.42 * _tp
	var lfs: int = 8 if _compact else maxi(9, int(_tp * 0.3))
	draw_rect(Rect2(sx - 20.0, sy - 11.0, w + 54.0, 22.0), Color(0.88, 0.84, 0.73, 0.74), true)
	draw_line(Vector2(sx, sy), Vector2(sx + w, sy), Color(0.2, 0.16, 0.1, 0.9), 2.0, true)
	for k in range(segs + 1):
		var xx: float = sx + w * float(k) / float(segs)
		draw_line(Vector2(xx, sy - 4.0), Vector2(xx, sy + 4.0), Color(0.2, 0.16, 0.1, 0.9), 1.8, true)
		if k % 2 == 0:
			draw_rect(Rect2(xx, sy - 3.0, w / float(segs), 3.0), Color(0.2, 0.16, 0.1, 0.9), true)
	_text_center(Vector2(sx - 12.0, sy), "0", lfs, Color(0.2, 0.16, 0.1, 0.9), Ui.font_mono)
	_text_center(Vector2(sx + w + 18.0, sy), "%d км" % int(km), lfs, Color(0.2, 0.16, 0.1, 0.9), Ui.font_mono)


func _draw_outpost_and_village(full: Rect2) -> void:
	# село
	var vc: Vector2 = to_px(MapData.VILLAGE)
	for i in range(4):
		var ang: float = float(i) * 1.6 + 0.4
		var off: Vector2 = Vector2(cos(ang), sin(ang) * 0.7) * _tp * 0.45
		var hs: float = _tp * 0.24
		var r := Rect2(vc + off - Vector2(hs, hs * 0.65), Vector2(hs * 2.0, hs * 1.3))
		draw_rect(r, Color(0.48, 0.32, 0.21, 0.95), true)
		draw_line(r.position + Vector2(0, hs * 0.65), r.position + Vector2(hs * 2.0, hs * 0.65), Color(0.36, 0.23, 0.14, 0.9), 1.0)
	_label_box(vc + Vector2(-_tp * (0.85 if _compact else 0.4), _tp * 0.68), "с. Верхнее", 9 if _compact else maxi(10, int(_tp * 0.36)), Color(0.24, 0.16, 0.09, 0.98), Color(0.90, 0.86, 0.75, 0.86), Ui.font_bold, 2.0 if _compact else 3.0)
	# застава
	var oc: Vector2 = to_px(MapData.OUTPOST)
	draw_circle(oc, _tp * 1.25, Color(0.95, 0.92, 0.82, 0.42))
	_draw_dashed_circle(oc, _tp * 1.25, Color(0.35, 0.28, 0.17, 0.55), 1.4)
	# домики
	var bs: float = _tp * 0.34
	draw_rect(Rect2(oc + Vector2(-bs * 1.5, -bs * 0.2), Vector2(bs * 1.3, bs)), Color(0.28, 0.33, 0.23, 0.95), true)
	draw_rect(Rect2(oc + Vector2(bs * 0.35, -bs * 0.9), Vector2(bs * 1.1, bs * 0.85)), Color(0.28, 0.33, 0.23, 0.95), true)
	# флаг
	var pole_b: Vector2 = oc + Vector2(-bs * 0.25, bs * 0.55)
	var pole_t: Vector2 = pole_b + Vector2(0.0, -_tp * 0.78)
	draw_line(pole_b, pole_t, Color(0.2, 0.16, 0.1, 1.0), 2.0, true)
	draw_colored_polygon(PackedVector2Array([pole_t, pole_t + Vector2(_tp * 0.42, _tp * 0.14), pole_t + Vector2(0.0, _tp * 0.28)]), Ui.C_RED)
	if _compact:
		_label_box(oc + Vector2(-_tp * 1.3, -_tp * 1.68), "ЗАСТАВА", 9, Color(0.16, 0.14, 0.08, 0.98), Color(0.92, 0.88, 0.77, 0.9), Ui.font_bold, 2.0)
	else:
		_label_box(oc + Vector2(-_tp * 1.05, -_tp * 1.72), "ЗАСТАВА «РАССВЕТ»", maxi(10, int(_tp * 0.36)), Color(0.16, 0.14, 0.08, 0.98), Color(0.92, 0.88, 0.77, 0.9), Ui.font_bold, 3.0)


## Хозяйство на карте: свежесть вспашки и профиль КСП, рубеж прикрытия у заставы и узла связи.
func _draw_outpost_state() -> void:
	if state == null or state.mode in ["intro", "end"]:
		return
	var ky: float = MapData.KSP_Y
	var fresh: float = state.ksp_fresh
	var prof: float = state.ksp_profile
	# полоса КСП: цвет и насыщенность зависят от свежести вспашки
	var band_col: Color
	if fresh >= 70.0:
		band_col = Color(0.36, 0.25, 0.12, 0.26)
	elif fresh >= 35.0:
		band_col = Color(0.45, 0.34, 0.18, 0.16)
	else:
		band_col = Color(0.60, 0.52, 0.34, 0.10)
	var p_tl: Vector2 = to_px(Vector2(0.25, ky - 0.30))
	var p_br: Vector2 = to_px(Vector2(float(MapData.COLS) - 0.25, ky + 0.30))
	draw_rect(Rect2(p_tl, p_br - p_tl), band_col, true)
	# борозда: свежая вспашка — сплошная, выветренная — прерывистая
	if fresh >= 35.0:
		draw_line(to_px(Vector2(0.25, ky)), to_px(Vector2(float(MapData.COLS) - 0.25, ky)), Color(0.26, 0.17, 0.08, 0.85), maxf(1.6, _tp * 0.055), true)
	else:
		_draw_dashed_line(to_px(Vector2(0.25, ky)), to_px(Vector2(float(MapData.COLS) - 0.25, ky)), Color(0.33, 0.24, 0.12, 0.72), maxf(1.4, _tp * 0.05), maxf(6.0, _tp * 0.42))
	# гребни профилировки: чёткие высокие — при хорошем профиле, смазанные короткие — при плохом
	var tx: float = 0.5
	var good_prof: bool = prof >= 45.0
	var prof_a: float = 0.32 + 0.58 * prof / 100.0
	var half_h: float = (0.17 if good_prof else 0.08) * (0.55 + 0.45 * prof / 100.0)
	while tx < float(MapData.COLS) - 0.4:
		draw_line(to_px(Vector2(tx, ky - half_h)), to_px(Vector2(tx, ky + half_h)), Color(0.30, 0.20, 0.09, prof_a), maxf(1.0, _tp * 0.035), true)
		if good_prof:
			# светлый блик на гребне
			draw_line(to_px(Vector2(tx + 0.035, ky - half_h)), to_px(Vector2(tx + 0.035, ky + half_h * 0.35)), Color(0.95, 0.86, 0.62, 0.42), maxf(1.0, _tp * 0.022), true)
		tx += 0.22
	# подпись состояния КСП
	var ktxt: String = ("КСП %d/%d" % [int(round(fresh)), int(round(prof))]) if _compact else ("КСП: вспашка %d%% · профиль %d%%" % [int(round(fresh)), int(round(prof))])
	var kc: Vector2 = to_px(Vector2(float(MapData.COLS) - (10.5 if _compact else 9.0), ky + 0.52))
	_text_bg(kc, ktxt, 8 if _compact else maxi(9, int(_tp * 0.30)), Color(0.25, 0.18, 0.09, 0.96), Color(0.92, 0.88, 0.77, 0.86), Ui.font_mono, 2.0 if _compact else 2.5)
	# узел связи на карте
	var cc: Vector2 = to_px(C_COMMS)
	var cs: float = maxf(8.0, _tp * 0.5) if _compact else maxf(11.0, _tp * 0.4)
	var cr := Rect2(cc - Vector2(cs, cs) * 0.5, Vector2(cs, cs))
	draw_rect(cr, Color(0.22, 0.34, 0.46, 1.0), true)
	draw_rect(cr, Ui.C_CREAM, false, 1.4)
	draw_line(cc + Vector2(0, -cs * 0.5), cc + Vector2(0, -cs * 1.25), Ui.C_CREAM, 1.6, true)
	draw_circle(cc + Vector2(0, -cs * 1.28), 1.9, Ui.C_GOLD)
	if _compact:
		_text_center(cc + Vector2(0.0, cs * 0.95 + 6.0), "СВЯЗЬ", 8, Color(0.14, 0.20, 0.28, 0.96), Ui.font_mono)
	else:
		_text_bg(cc + Vector2(0.0, cs * 0.95 + 10.0), "УЗЕЛ СВЯЗИ", maxi(9, int(_tp * 0.28)), Color(0.14, 0.20, 0.28, 0.96), Color(0.92, 0.88, 0.77, 0.82), Ui.font_mono, 2.0)
	# рубеж прикрытия: дуга вокруг заставы и узла связи, растёт с готовностью
	var line: float = clampf(state.line_ready, 0.0, 100.0)
	if line <= 0.0:
		return
	var lcol: Color = Color(0.45, 0.36, 0.20, 0.85).lerp(Color(0.12, 0.38, 0.16, 0.96), clampf(line / 80.0, 0.0, 1.0))
	var lw: float = maxf(2.0, _tp * 0.085)
	var sweep: float = TAU * clampf(line / 100.0, 0.10, 1.0)
	var centers: Array = [[to_px(MapData.OUTPOST), _tp * 3.0], [cc, _tp * 3.5]]
	for ce in centers:
		var cpos: Vector2 = ce[0]
		var rad: float = ce[1]
		var a0: float = -PI / 2.0
		if line >= 40.0:
			# сплошная дуга с засечками на концах
			draw_arc(cpos, rad, a0, a0 + sweep, 40, lcol, lw, true)
			for ea in [a0, a0 + sweep]:
				var dir: Vector2 = Vector2(cos(ea), sin(ea))
				draw_line(cpos + dir * (rad - lw * 2.2), cpos + dir * (rad + lw * 2.2), lcol, lw + 0.6, true)
		else:
			# прерывистая дуга, пока рубеж не оборудован
			var segs: int = 28
			var da: float = sweep / float(segs)
			for i in range(0, segs, 2):
				draw_arc(cpos, rad, a0 + da * float(i), a0 + da * float(i + 1), 6, Color(lcol.r, lcol.g, lcol.b, 0.75), lw, true)
	# подпись рубежа у заставы
	var oc: Vector2 = to_px(MapData.OUTPOST)
	_text_bg(oc + Vector2(_tp * 2.1, _tp * 1.75), ("РУБЕЖ %d%%" if _compact else "РУБЕЖ ПРИКРЫТИЯ %d%%") % int(round(line)), 8 if _compact else maxi(9, int(_tp * 0.30)), Color(0.14, 0.30, 0.14, 0.96) if line >= 40.0 else Color(0.36, 0.26, 0.12, 0.96), Color(0.92, 0.88, 0.77, 0.88), Ui.font_mono, 2.0 if _compact else 2.5)


func _draw_plan_routes() -> void:
	if state.mode == "planning":
		for p in state.plans:
			var sel: bool = int(p.id) == selected_plan_id
			if p.type == "reserve":
				# круг готовности у заставы
				var oc: Vector2 = to_px(MapData.OUTPOST)
				if sel:
					_draw_dashed_circle(oc, 1.35 * _tp, Ui.C_GOLD, 2.4)
				continue
			if p.type == "boat":
				var bpath: Array = _get_route_path(p)
				if bpath.size() >= 2:
					_draw_path_dashed(bpath, Color(0.15, 0.36, 0.58, 0.9 if sel else 0.45), 3.0 if sel else 2.0)
				_plan_markers(p, sel)
			elif p.type in ["foot", "mobile"]:
				var fpath: Array = _get_route_path(p)
				if fpath.size() >= 2:
					if p.type == "mobile":
						_draw_path_solid(fpath, Color(0.42, 0.33, 0.10, 0.88) if sel else Color(0.42, 0.33, 0.10, 0.42), 3.6 if sel else 2.3)
					else:
						_draw_path_solid(fpath, Color(0.15, 0.25, 0.16, 0.82) if sel else Color(0.15, 0.25, 0.16, 0.38), 3.4 if sel else 2.2)
				if sel:
					_draw_waypoints(p.points, Color(0.42, 0.33, 0.10, 0.95) if p.type == "mobile" else Color(0.15, 0.25, 0.16, 0.95))
				_plan_markers(p, sel)
			else:
				var pt: Vector2 = p.points[0] if p.points.size() > 0 else MapData.OUTPOST
				var tpath: Array = _get_route_path(p)
				if sel and tpath.size() >= 2:
					_draw_path_dashed(tpath, Color(0.15, 0.25, 0.16, 0.55), 2.0)
				var ring: float = _approx_ring(p)
				if sel:
					_draw_cell_box(pt, Color(0.12, 0.30, 0.32), 0.12, 1.6)
				_draw_fill_circle(to_px(pt), ring * _tp, Color(0.12, 0.3, 0.32, 0.13 if sel else 0.06))
				_draw_dashed_circle(to_px(pt), ring * _tp, Color(0.12, 0.3, 0.32, 0.8 if sel else 0.38), 2.0 if sel else 1.5)
				_plan_markers(p, sel)
	elif state.mode == "execution":
		for p in state.plans:
			if not p.active or p.finished:
				continue
			var sel2: bool = int(p.id) == selected_plan_id
			if not sel2:
				continue
			var ring2: float = _ring_radius_exec(p)
			_draw_fill_circle(to_px(p.pos), ring2 * _tp, Color(0.85, 0.70, 0.28, 0.11))
			_draw_dashed_circle(to_px(p.pos), ring2 * _tp, Color(0.55, 0.42, 0.12, 0.75), 2.0)
			if p.type in ["foot", "mobile"] and p.run_seq.size() >= 2:
				var seq: Array = p.run_seq.duplicate()
				seq.append(seq[0])
				var ppath: Array = _get_seq_path(p, seq)
				if ppath.size() >= 2:
					if p.type == "mobile":
						_draw_path_dashed(ppath, Color(0.42, 0.33, 0.10, 0.5), 2.2)
					else:
						_draw_path_dashed(ppath, Color(0.15, 0.22, 0.14, 0.38), 2.0)
			elif p.type == "boat" and p.points.size() >= 2:
				var bp: Array = _get_route_path(p)
				if bp.size() >= 2:
					_draw_path_dashed(bp, Color(0.15, 0.36, 0.58, 0.45), 2.0)


func _get_route_path(p: Dictionary) -> Array:
	var key: String = str(p.type) + "|" + str(p.points)
	if _route_cache.has(p.id) and _route_cache[p.id].key == key:
		return _route_cache[p.id].path
	var info: Dictionary = state.compute_route_info(p.type, p.points)
	_route_cache[p.id] = {"key": key, "path": info.path, "raid_time": info.raid_time}
	return info.path


func _get_seq_path(p: Dictionary, seq: Array) -> Array:
	var key: String = "seq|" + str(seq)
	if _route_cache.has(p.id) and _route_cache[p.id].key == key:
		return _route_cache[p.id].path
	var path: Array = []
	var prev: Vector2 = MapData.OUTPOST
	for pt in seq:
		var leg: Array = map.find_path(prev, pt, "foot")
		if leg.is_empty():
			leg = [prev, pt]
		if path.is_empty():
			path.append_array(leg)
		else:
			for i in range(1, leg.size()):
				path.append(leg[i])
		prev = pt
	_route_cache[p.id] = {"key": key, "path": path, "raid_time": 0.0}
	return path


func _approx_ring(p: Dictionary) -> float:
	var base: float = {"foot": 2.2, "secret": 3.0, "kpp": 1.95, "boat": 1.9, "reserve": 1.7, "mobile": 2.4}.get(p.type, 2.0)
	if p.type == "secret":
		base *= 1.15
	return base


func _ring_radius_exec(p: Dictionary) -> float:
	var base: float = {"foot": 2.2, "secret": 3.0, "kpp": 1.9, "boat": 1.9, "reserve": 1.8, "mobile": 2.5}.get(p.type, 2.0)
	if p.type == "reserve" and p.state == "reserve_idle":
		base = 1.5
	if p.type == "kpp" and p.state == "post":
		base = 2.0
	var r: float = base * float(state._TERRAIN_VIS[map.terrain_at(p.pos)])
	if state.is_night():
		r *= state.night_vis_factor()
	r *= float(state.weather_info().vis)
	r *= (0.72 + 0.07 * state._plan_avg_att(p))
	r *= (1.0 - 0.30 * state._plan_avg_fatigue(p) / 100.0)
	if p.type == "secret" and p.state == "post":
		r *= 1.15
	if p.dog:
		r += 0.55 * (0.8 if state.is_night() else 1.0)
	if p.type == "boat":
		r *= 1.15
	return maxf(r, 0.35)


func _plan_markers(p: Dictionary, sel: bool) -> void:
	# маркер места и подпись выбранного наряда (кликабелен)
	var at: Vector2 = MapData.OUTPOST
	match p.type:
		"reserve":
			at = MapData.OUTPOST + Vector2(-0.55, -0.1)
		"boat":
			if p.points.size() > 0:
				at = map.river_pos(map.river_project(p.points[0]))
		"secret", "kpp":
			if p.points.size() > 0:
				at = p.points[0]
		_:
			if p.points.size() > 0:
				at = p.points[0]
	if p.type in ["secret", "kpp"]:
		_draw_post_marker(p, at, sel)
		return
	var px: Vector2 = to_px(at)
	if sel:
		_draw_patrol_token(p, px, true, false)
	else:
		# в режиме планирования наряд показан полупрозрачным жетоном у первой точки
		_token_pos[int(p.id)] = px


func _draw_post_marker(p: Dictionary, at: Vector2, sel: bool) -> void:
	var px: Vector2 = to_px(at)
	_token_pos[int(p.id)] = px
	var col: Color = GameData.PATROL_TYPES[p.type].color
	var s: float = 17.0 if _compact else 20.0
	var r := Rect2(px - Vector2(s, s) * 0.5, Vector2(s, s))
	draw_rect(r, col, true)
	draw_rect(r, Ui.C_CREAM if not sel else Ui.C_GOLD, false, 2.4 if sel else 1.6)
	draw_string(Ui.font_mono, px + Vector2(-4.0, 4.2 if _compact else 4.6), GameData.PATROL_TYPES[p.type].letter, HORIZONTAL_ALIGNMENT_LEFT, -1, 11 if _compact else 13, Ui.C_CREAM)
	if sel:
		_draw_dashed_circle(px, s * 0.5 + 6.0, Ui.C_GOLD, 2.4)
		_label_box(px + Vector2(13.0, -22.0), "%s · %s" % [p.label, state.clock_str(float(p.start))], 10 if _compact else 11, Ui.C_INK, Color(0.94, 0.91, 0.83, 0.95), Ui.font_bold, 2.5)


func _draw_waypoints(points: Array, col: Color) -> void:
	var wr: float = 7.5 if _compact else 9.0
	for i in range(points.size()):
		# точка маршрута привязана к клетке — подсвечиваем её квадратом
		_draw_cell_box(points[i], col, 0.12, 1.6)
		var px: Vector2 = to_px(points[i])
		draw_circle(px, wr, col)
		draw_arc(px, wr, 0.0, TAU, 20, Ui.C_CREAM, 1.6, true)
		_text_center(px + Vector2(0, 0.5), str(i + 1), 10 if _compact else 11, Ui.C_CREAM, Ui.font_mono)


func _draw_symbol_colors() -> void:
	pass


func _draw_traces() -> void:
	if state.mode != "execution":
		return
	var life: float = float(state.weather_info().trace_life)
	for tr in state.traces:
		if not tr.discovered:
			continue
		var age: float = maxf(0.0, state.day_time - float(tr.t))
		var a: float = clampf(1.0 - age / maxf(life, 1.0) * 0.7, 0.3, 1.0)
		var px: Vector2 = to_px(tr.pos)
		if tr.kind == "ksp":
			# разрыв на КСП
			draw_line(px + Vector2(-7, -7), px + Vector2(7, 7), Color(0.72, 0.22, 0.15, a), 3.0, true)
			draw_line(px + Vector2(-7, 7), px + Vector2(7, -7), Color(0.72, 0.22, 0.15, a), 3.0, true)
		else:
			draw_circle(px, 7.0, Color(0.42, 0.28, 0.13, 0.9 * a))
			draw_arc(px, 7.0, 0.0, TAU, 16, Color(0.95, 0.9, 0.8, 0.8 * a), 1.4, true)
			# отпечатки
			draw_circle(px + Vector2(-2.4, -1.5), 1.7, Color(0.95, 0.9, 0.8, 0.85 * a))
			draw_circle(px + Vector2(2.2, 2.0), 1.7, Color(0.95, 0.9, 0.8, 0.85 * a))


func _draw_alerts() -> void:
	if state.mode != "execution":
		return
	for a in state.alerts:
		if a.handled:
			continue
		if a.kind == "visual":
			continue
		var px: Vector2 = to_px(a.pos)
		var pulse: float = 0.5 + 0.5 * sin(_anim * 6.0)
		var rad: float = (float(a.radius) * _tp) + 4.0 + pulse * 5.0
		var col: Color = Color(0.78, 0.24, 0.15, 1.0) if a.kind != "escape" else Color(0.45, 0.2, 0.14, 1.0)
		_draw_fill_circle(px, rad, Color(col.r, col.g, col.b, 0.10))
		_draw_dashed_circle(px, rad, Color(col.r, col.g, col.b, 0.9), 2.4)
		if a.kind == "sensor":
			var qr: float = 8.0 if _compact else 10.0
			draw_circle(px, qr, Color(0.93, 0.88, 0.77, 0.95))
			draw_arc(px, qr, 0.0, TAU, 20, col, 2.0, true)
			_text_center(px + Vector2(0, 0.5), "?", 12 if _compact else 15, col, Ui.font_mono)
		elif a.kind == "trace":
			var qr2: float = 7.0 if _compact else 8.0
			draw_circle(px, qr2, Color(0.93, 0.88, 0.77, 0.95))
			draw_arc(px, qr2, 0.0, TAU, 18, col, 2.0, true)
			_text_center(px + Vector2(0, 0.5), "!", 11 if _compact else 13, col, Ui.font_mono)


func _draw_tokens() -> void:
	if state.mode == "planning":
		for p in state.plans:
			if p.type in ["secret", "kpp"]:
				continue
			var at: Vector2 = MapData.OUTPOST
			if p.type == "reserve":
				at = MapData.OUTPOST + Vector2(-0.55, -0.1)
			elif p.type == "boat":
				if p.points.size() > 0:
					at = map.river_pos(map.river_project(p.points[0]))
				else:
					at = MapData.OUTPOST
			elif p.points.size() > 0:
				at = p.points[0]
			var px: Vector2 = to_px(at)
			var sel: bool = int(p.id) == selected_plan_id
			_draw_patrol_token(p, px, sel, true)
			if sel:
				var lbl: String = "%s · %s" % [p.label, state.plan_time_text(p)]
				if p.type == "reserve":
					lbl = p.label
				_label_box(px + Vector2(13.0, -22.0), lbl, 10 if _compact else 11, Ui.C_INK, Color(0.94, 0.91, 0.83, 0.95), Ui.font_bold, 2.5 if _compact else 3.0)
	elif state.mode == "execution":
		for p in state.plans:
			if not p.active or p.finished:
				continue
			var px2: Vector2 = to_px(p.pos)
			var sel2: bool = int(p.id) == selected_plan_id
			var hov: bool = int(p.id) == hover_plan_id
			# линия преследования
			if p.state == "pursuit" and int(p.target_vid) >= 0:
				var v: Dictionary = state.violator_by_id(int(p.target_vid))
				if not v.is_empty() and state._v_is_active(v):
					_draw_dashed_line(px2, to_px(v.pos), Color(0.70, 0.24, 0.16, 0.65), 2.0, 7.0)
			_draw_patrol_token(p, px2, sel2, false, hov)
			if sel2 or (hov and not _compact):
				var stt: String = state.plan_status_text(p)
				_label_box(px2 + Vector2(13.0, -24.0), "%s · %s" % [p.label, stt], 10 if _compact else 11, Ui.C_INK, Color(0.94, 0.91, 0.83, 0.95), Ui.font_bold, 2.5 if _compact else 3.0)
			if sel2:
				_draw_dashed_circle(px2, _tok_r + 5.0, Ui.C_GOLD, 2.2)


func _draw_patrol_token(p: Dictionary, px: Vector2, selected: bool, planning: bool, hovered: bool = false) -> void:
	var tid: Dictionary = GameData.PATROL_TYPES[p.type]
	var rad: float = _tok_r
	var col: Color = tid.color
	_token_pos[int(p.id)] = px
	if planning and not selected and p.type in ["foot", "boat"]:
		col = Color(col.r, col.g, col.b, 0.82)
	draw_circle(px, rad, col)
	draw_arc(px, rad, 0.0, TAU, 24, Ui.C_GOLD if selected else Ui.C_CREAM, 2.6 if selected else 1.8, true)
	_text_center(px + Vector2(0, 0.5), tid.letter, 11 if _compact else 13, Ui.C_CREAM, Ui.font_mono)
	# номер наряда
	if p.type != "reserve" and int(p.get("num", 0)) > 0:
		var np: Vector2 = px + Vector2(rad * 0.77, -rad * 0.77)
		draw_circle(np, 5.2 if _compact else 6.5, Ui.C_CREAM)
		_text_center(np + Vector2(0, 0.3), str(int(p.num)), 8 if _compact else 9, Ui.C_INK, Ui.font_mono)
	if planning and not selected:
		return
	if not planning and p.state == "post":
		draw_arc(px, rad + 4.0, 0.0, TAU, 20, Color(col.r, col.g, col.b, 0.6), 1.4, true)


func _draw_violators() -> void:
	if state.mode != "execution":
		return
	var unhandled_visual := {}
	for a in state.alerts:
		if a.kind == "visual" and not a.handled:
			unhandled_visual[int(a.violator_id)] = true
	for v in state.violators:
		if not v.spotted or not state._v_is_active(v):
			continue
		var px: Vector2 = to_px(v.pos)
		if unhandled_visual.has(int(v.id)):
			var pulse: float = 0.5 + 0.5 * sin(_anim * 7.0)
			var pr: float = (15.0 + pulse * 4.0) if _compact else (20.0 + pulse * 6.0)
			_draw_fill_circle(px, pr, Color(0.78, 0.22, 0.14, 0.14))
			_draw_dashed_circle(px, pr, Color(0.72, 0.20, 0.13, 0.9), 2.2)
		_draw_diamond(px, 8.0 if _compact else 10.0, Color(0.74, 0.20, 0.13, 1.0), Ui.C_CREAM)
		_text_center(px + Vector2(0, 0.5), "!", 11 if _compact else 14, Ui.C_CREAM, Ui.font_mono)
		var nm: String = v.short
		_label_box(px + Vector2(11.0 if _compact else 13.0, -20.0 if _compact else -22.0), nm, 9 if _compact else 10, Color(0.45, 0.12, 0.08, 1.0), Color(0.95, 0.90, 0.82, 0.92), Ui.font_bold, 2.0 if _compact else 2.5)


func _draw_editor_preview() -> void:
	var type: String = editor.get("type", "foot")
	var pts: Array = editor.get("points", [])
	var route: Array = editor.get("route_path", [])
	var valid: bool = editor.get("valid_points", true)
	# маршрут-превью
	if route.size() >= 2:
		var col := Color(0.78, 0.55, 0.12, 0.95) if valid else Color(0.70, 0.22, 0.15, 0.85)
		if type == "boat":
			_draw_path_dashed(route, col, 3.4)
		elif type in ["foot", "mobile"]:
			_draw_path_solid(route, col, 3.4)
		else:
			_draw_path_dashed(route, Color(0.2, 0.25, 0.18, 0.6), 2.0)
	if type in ["secret", "kpp"] and pts.size() == 1:
		var px: Vector2 = to_px(pts[0])
		_draw_cell_box(pts[0], Color(0.80, 0.58, 0.14), 0.16, 2.0)
		var rr: float = (3.0 if type == "secret" else 1.95) * _tp
		_draw_fill_circle(px, rr, Color(0.85, 0.65, 0.2, 0.12))
		_draw_dashed_circle(px, rr, Color(0.62, 0.45, 0.12, 0.85), 2.0)
	# точки (наземные — строго в центре клетки, квадрат клетки подсвечен)
	for i in range(pts.size()):
		var px2: Vector2 = to_px(pts[i])
		if type == "boat":
			px2 = to_px(map.river_pos(map.river_project(pts[i])))
		else:
			_draw_cell_box(pts[i], Color(0.82, 0.60, 0.15) if valid else Color(0.70, 0.22, 0.15), 0.16, 1.8)
		var col2: Color = Color(0.82, 0.58, 0.15, 1.0) if valid else Color(0.70, 0.22, 0.15, 1.0)
		var pr2: float = 9.0 if _compact else 11.0
		draw_circle(px2, pr2, col2)
		draw_arc(px2, pr2, 0.0, TAU, 24, Ui.C_INK, 1.8, true)
		_text_center(px2 + Vector2(0, 0.5), str(i + 1), 10 if _compact else 12, Ui.C_INK, Ui.font_mono)


func _draw_hover(full: Rect2) -> void:
	if not _in_map(hover_tile):
		return
	var tx: int = int(floor(hover_tile.x))
	var ty: int = int(floor(hover_tile.y))
	if not editor.is_empty():
		# в редакторе показываем, к какой клетке привяжется точка (центр клетки)
		var etype: String = str(editor.get("type", "foot"))
		if etype == "reserve":
			return
		if etype == "boat":
			# лодка идёт по руслу: показываем проекцию на реку
			var bp: Vector2 = map.river_pos(map.river_project(hover_tile))
			var bpx: Vector2 = to_px(bp)
			var br: float = 7.0 if _compact else 9.0
			draw_circle(bpx, br, Color(0.82, 0.58, 0.15, 0.28))
			draw_arc(bpx, br, 0.0, TAU, 20, Color(0.55, 0.38, 0.08, 0.95), 2.0, true)
			if not _compact:
				_label_box(Vector2(full.position.x + 8.0, full.end.y - 26.0), "Лодочный дозор · точка на русле реки", 10, Ui.C_CREAM, Color(0.12, 0.14, 0.1, 0.78), Ui.font_mono, 3.0)
			return
		# наземные наряды: подсветка клетки и прицел в её центре
		_draw_cell_box(Vector2(tx + 0.5, ty + 0.5), Color(0.55, 0.38, 0.08), 0.20 if _compact else 0.24, 2.0)
		var cc: Vector2 = to_px(Vector2(tx + 0.5, ty + 0.5))
		var cr: float = 5.0 if _compact else 6.5
		draw_arc(cc, cr, 0.0, TAU, 18, Color(0.52, 0.35, 0.07, 0.95), 2.0, true)
		draw_circle(cc, 2.0, Color(0.52, 0.35, 0.07, 0.95))
		if not _compact:
			var tname: String = MapData.TERRAIN_NAMES[map.terrain[ty][tx]]
			var txt2: String = "%02d-%02d · %s · точка в центре клетки" % [tx + 1, ty + 1, tname]
			_label_box(Vector2(full.position.x + 8.0, full.end.y - 26.0), txt2, 10, Ui.C_CREAM, Color(0.12, 0.14, 0.1, 0.78), Ui.font_mono, 3.0)
		return
	var r := Rect2(_origin + Vector2(tx, ty) * _tp, Vector2(_tp, _tp))
	draw_rect(r, Color(0.95, 0.80, 0.35, 0.42 if _compact else 0.55), false, 2.0)
	if _compact:
		return
	# подсказка координат в левом нижнем углу карты (в поле карты)
	var txt: String = "%02d-%02d · %s" % [tx + 1, ty + 1, MapData.TERRAIN_NAMES[map.terrain[ty][tx]]]
	_label_box(Vector2(full.position.x + 8.0, full.end.y - 26.0), txt, 10, Ui.C_CREAM, Color(0.12, 0.14, 0.1, 0.78), Ui.font_mono, 3.0)


# ------------------------------------------------------------------ примитивы

func _draw_path_solid(path: Array, col: Color, width: float) -> void:
	var arr := PackedVector2Array()
	for pt in path:
		arr.append(to_px(pt))
	if arr.size() >= 2:
		draw_polyline(arr, col, width, true)


func _draw_path_dashed(path: Array, col: Color, width: float) -> void:
	if path.size() < 2:
		return
	var pts: Array = []
	for pt in path:
		pts.append(to_px(pt))
	var dash: float = 8.0
	var gap: float = 5.0
	var carry: float = 0.0
	var drawing: bool = true
	for i in range(pts.size() - 1):
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[i + 1]
		var seg_len: float = a.distance_to(b)
		if seg_len < 0.01:
			continue
		var dir: Vector2 = (b - a) / seg_len
		var pos: float = 0.0
		while pos < seg_len:
			var lim: float = dash if drawing else gap
			var step: float = minf(lim - carry, seg_len - pos)
			if drawing and step > 0.0:
				draw_line(a + dir * pos, a + dir * (pos + step), col, width, true)
			pos += step
			carry += step
			if carry >= lim - 0.001:
				carry = 0.0
				drawing = not drawing


func _draw_dashed_line(a: Vector2, b: Vector2, col: Color, width: float = 2.0, dash: float = 7.0) -> void:
	if a.distance_to(b) < 1.0:
		return
	draw_dashed_line(a, b, col, width, dash)


func _draw_dashed_circle(c: Vector2, radius: float, col: Color, width: float = 2.0) -> void:
	var circ: float = TAU * radius
	var n: int = maxi(8, int(circ / 9.0))
	for i in range(n):
		if i % 2 == 0:
			var a0: float = TAU * float(i) / float(n)
			var a1: float = TAU * float(i + 1) / float(n)
			draw_arc(c, radius, a0, a1, 6, col, width, true)


func _draw_fill_circle(c: Vector2, radius: float, col: Color) -> void:
	draw_circle(c, radius, col)


func _draw_diamond(c: Vector2, r: float, fill: Color, border: Color) -> void:
	var pts := PackedVector2Array([c + Vector2(0, -r), c + Vector2(r, 0), c + Vector2(0, r), c + Vector2(-r, 0)])
	draw_colored_polygon(pts, fill)
	var loop := PackedVector2Array([c + Vector2(0, -r), c + Vector2(r, 0), c + Vector2(0, r), c + Vector2(-r, 0), c + Vector2(0, -r)])
	draw_polyline(loop, border, 1.8, true)


func _text_center(c: Vector2, text: String, fsize: int, col: Color, font: Font) -> void:
	var w: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x
	var asc: float = font.get_ascent(fsize)
	var desc: float = font.get_descent(fsize)
	draw_string(font, Vector2(c.x - w * 0.5, c.y + (asc - desc) * 0.5), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, col)


func _clamp_label_rect(r: Rect2) -> Rect2:
	var out := r
	if out.end.x > size.x - 2.0:
		out.position.x = maxf(2.0, size.x - 2.0 - out.size.x)
	if out.position.x < 2.0:
		out.position.x = 2.0
	if out.end.y > size.y - 2.0:
		out.position.y = maxf(2.0, size.y - 2.0 - out.size.y)
	if out.position.y < 2.0:
		out.position.y = 2.0
	return out


func _text_bg(c: Vector2, text: String, fsize: int, col: Color, bg: Color, font: Font, pad: float = 3.0, centered: bool = true) -> void:
	var ts: Vector2 = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize)
	var top_left: Vector2 = Vector2(c.x - ts.x * 0.5 - pad, c.y - ts.y * 0.5 - pad) if centered else Vector2(c.x, c.y)
	var r: Rect2 = _clamp_label_rect(Rect2(top_left, ts + Vector2(pad * 2.0, pad * 2.0)))
	draw_rect(r, bg, true)
	draw_string(font, Vector2(r.position.x + pad, r.position.y + pad + font.get_ascent(fsize)), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, col)


func _label_box(top_left: Vector2, text: String, fsize: int, col: Color, bg: Color, font: Font, pad: float = 3.0) -> Rect2:
	var ts: Vector2 = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize)
	var r: Rect2 = _clamp_label_rect(Rect2(top_left, ts + Vector2(pad * 2.0, pad * 2.0)))
	draw_rect(r, bg, true)
	draw_string(font, Vector2(r.position.x + pad, r.position.y + pad + font.get_ascent(fsize)), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, col)
	return r
