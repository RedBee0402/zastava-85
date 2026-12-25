class_name MapData
extends RefCounted
## Карта участка 32x20 км (1 клетка = 1 км): рельеф, река, дороги, КСП, датчики, поиск пути.

const COLS := 32
const ROWS := 20
const BORDER_Y := 2.0
const KSP_Y := 4.0
const OUTPOST := Vector2(7.5, 12.5)
const VILLAGE := Vector2(22.8, 16.3)
const SENSORS_X := [4.0, 12.0, 20.0, 28.0]
const SENSOR_RADIUS := 4.0
const FOOT_BASE_SPEED := 0.078   # клеток (км) в игровую минуту
const UAZ_ROAD_SPEED := 0.58
const BOAT_SPEED := 0.26

enum Terrain { FIELD, FOREST, SWAMP, HILLS, VILLAGE, WATER }

const TERRAIN_NAMES := ["Поле", "Лес", "Болото", "Высоты", "Село", "Вода"]
const TERRAIN_FOOT := [1.0, 0.80, 0.58, 0.85, 1.0, 0.4]
const TERRAIN_UAZ := [0.38, 0.17, 0.09, 0.25, 0.33, 0.0]
const TERRAIN_FOOT_COST := [1.0, 1.45, 1.95, 1.25, 1.0, 999.0]
const TERRAIN_UAZ_COST := [2.2, 5.6, 9.5, 3.3, 1.8, 999.0]

var _seed: int = 1985
var terrain: Array = []          # [y][x] -> Terrain
var river: Array = []            # сглаженная полилиния русла (Vector2)
var river_cum: Array = []        # накопленная длина
var river_len: float = 0.0
var road_main: Array = []
var road_branch: Array = []


func _init(seed_val: int = 1985) -> void:
	_seed = seed_val
	_build_lines()
	_build_terrain()


# ---------------------------------------------------------------- построение

func _build_lines() -> void:
	var river_ctrl := [
		Vector2(29.3, -1.0), Vector2(28.6, 1.0), Vector2(28.1, 3.2), Vector2(28.4, 5.4),
		Vector2(28.9, 7.5), Vector2(27.9, 9.6), Vector2(28.0, 11.8), Vector2(28.8, 14.0),
		Vector2(28.6, 16.2), Vector2(27.9, 18.2), Vector2(28.4, 21.0),
	]
	river = _smooth(river_ctrl, 10)
	river_cum = [0.0]
	for i in range(1, river.size()):
		river_cum.append(river_cum[i - 1] + river[i].distance_to(river[i - 1]))
	river_len = river_cum[river_cum.size() - 1]

	var road_ctrl := [
		Vector2(15.2, -0.8), Vector2(15.2, 2.0), Vector2(15.4, 4.0), Vector2(15.7, 6.0),
		Vector2(16.5, 8.1), Vector2(18.2, 10.2), Vector2(20.1, 12.4), Vector2(22.1, 14.2),
		Vector2(23.4, 15.5),
	]
	road_main = _smooth(road_ctrl, 8)
	var branch_ctrl := [
		Vector2(7.5, 12.5), Vector2(9.4, 12.4), Vector2(11.4, 11.9), Vector2(13.5, 11.0),
		Vector2(15.9, 10.2), Vector2(18.2, 10.2),
	]
	road_branch = _smooth(branch_ctrl, 8)


func _smooth(pts: Array, seg: int) -> Array:
	var out: Array = []
	var n: int = pts.size()
	for i in range(n - 1):
		var p0: Vector2 = pts[max(i - 1, 0)]
		var p1: Vector2 = pts[i]
		var p2: Vector2 = pts[i + 1]
		var p3: Vector2 = pts[min(i + 2, n - 1)]
		for k in range(seg):
			var t: float = float(k) / float(seg)
			var t2: float = t * t
			var t3: float = t2 * t
			out.append(0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3))
	out.append(pts[n - 1])
	return out


func _hash01(x: int, y: int, salt: int) -> float:
	var n: int = (x * 73856093) ^ (y * 19349663) ^ (_seed * 83492791) ^ (salt * 40503)
	n = (n ^ (n >> 13)) & 0xFFFFFF
	n = (n * 1274126177) & 0x7FFFFFFF
	n = n ^ (n >> 16)
	return float(n & 0xFFFF) / 65535.0


func _build_terrain() -> void:
	terrain = []
	for y in range(ROWS):
		var row: Array = []
		for x in range(COLS):
			row.append(Terrain.FIELD)
		terrain.append(row)
	# возвышенности
	_apply_blob(Vector2(25.6, 5.2), 2.7, 2.7, Terrain.HILLS, 0.35, 11)
	_apply_blob(Vector2(4.0, 3.2), 1.6, 1.2, Terrain.HILLS, 0.30, 12)
	# лесные массивы
	var forests := [
		[Vector2(3.8, 9.0), 3.2], [Vector2(11.2, 15.6), 3.5], [Vector2(13.6, 6.6), 2.5],
		[Vector2(20.4, 5.8), 2.8], [Vector2(24.2, 12.2), 2.6], [Vector2(2.0, 15.6), 2.4],
		[Vector2(9.8, 3.0), 1.7], [Vector2(27.0, 18.2), 1.5], [Vector2(18.0, 17.0), 1.8],
	]
	for i in range(forests.size()):
		var f = forests[i]
		_apply_blob(f[0], f[1], f[1], Terrain.FOREST, 0.38, 20 + i)
	# болота
	_apply_blob(Vector2(2.6, 5.8), 2.6, 1.5, Terrain.SWAMP, 0.30, 31)
	_apply_blob(Vector2(24.6, 10.0), 1.5, 0.9, Terrain.SWAMP, 0.25, 32)
	# расчистка вокруг заставы и села
	_clear_disc(OUTPOST, 1.8)
	_clear_disc(VILLAGE, 2.1)
	# село
	for y in range(ROWS):
		for x in range(COLS):
			if Vector2(x + 0.5, y + 0.5).distance_to(VILLAGE) < 1.55:
				terrain[y][x] = Terrain.VILLAGE
	# вода (клетки под руслом)
	for y in range(ROWS):
		for x in range(COLS):
			if terrain[y][x] == Terrain.VILLAGE:
				continue
			if dist_to_river(Vector2(x + 0.5, y + 0.5)) < 0.88:
				terrain[y][x] = Terrain.WATER


func _apply_blob(center: Vector2, rx: float, ry: float, t: int, jitter: float, salt: int) -> void:
	for y in range(ROWS):
		for x in range(COLS):
			var p := Vector2(x + 0.5, y + 0.5)
			var dx: float = (p.x - center.x) / rx
			var dy: float = (p.y - center.y) / ry
			var d: float = dx * dx + dy * dy
			var j: float = (_hash01(x, y, salt) - 0.5) * jitter
			if d < 1.0 + j:
				terrain[y][x] = t


func _clear_disc(center: Vector2, radius: float) -> void:
	for y in range(ROWS):
		for x in range(COLS):
			if Vector2(x + 0.5, y + 0.5).distance_to(center) < radius and terrain[y][x] != Terrain.WATER:
				terrain[y][x] = Terrain.FIELD


# ---------------------------------------------------------------- запросы к карте

func in_bounds(pos: Vector2) -> bool:
	return pos.x >= 0.0 and pos.y >= 0.0 and pos.x < float(COLS) and pos.y < float(ROWS)


func _tile_of(pos: Vector2) -> Vector2i:
	return Vector2i(clampi(int(floor(pos.x)), 0, COLS - 1), clampi(int(floor(pos.y)), 0, ROWS - 1))


## Центр клетки с координатами (cx, cy) — в этих точках привязаны маршруты нарядов.
static func cell_center(cx: int, cy: int) -> Vector2:
	return Vector2(float(cx) + 0.5, float(cy) + 0.5)


## Привязка точки к клетке: возвращает центр клетки, в которой находится точка.
static func snap_cell(pos: Vector2) -> Vector2:
	return Vector2(clampf(floor(pos.x), 0.0, float(COLS - 1)) + 0.5, clampf(floor(pos.y), 0.0, float(ROWS - 1)) + 0.5)


func terrain_at(pos: Vector2) -> int:
	var t: Vector2i = _tile_of(pos)
	return terrain[t.y][t.x]


func terrain_at_tile(tx: int, ty: int) -> int:
	if tx < 0 or ty < 0 or tx >= COLS or ty >= ROWS:
		return Terrain.WATER
	return terrain[ty][tx]


func terrain_name_at(pos: Vector2) -> String:
	return TERRAIN_NAMES[terrain_at(pos)]


func is_land(pos: Vector2) -> bool:
	return in_bounds(pos) and terrain_at(pos) != Terrain.WATER


func dist_to_segment(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab: Vector2 = b - a
	var l2: float = ab.length_squared()
	if l2 < 0.000001:
		return p.distance_to(a)
	var t: float = clampf((p - a).dot(ab) / l2, 0.0, 1.0)
	return p.distance_to(a + ab * t)


func dist_to_polyline(p: Vector2, poly: Array) -> float:
	var best: float = INF
	for i in range(poly.size() - 1):
		var d: float = dist_to_segment(p, poly[i], poly[i + 1])
		if d < best:
			best = d
	return best


func dist_to_road(p: Vector2) -> float:
	return minf(dist_to_polyline(p, road_main), dist_to_polyline(p, road_branch))


func dist_to_river(p: Vector2) -> float:
	return dist_to_polyline(p, river)


# ---------------------------------------------------------------- река (параметризация)

func river_project(pos: Vector2) -> float:
	var best_d: float = INF
	var best_s: float = 0.0
	for i in range(river.size() - 1):
		var a: Vector2 = river[i]
		var b: Vector2 = river[i + 1]
		var ab: Vector2 = b - a
		var l2: float = ab.length_squared()
		if l2 < 0.000001:
			continue
		var t: float = clampf((pos - a).dot(ab) / l2, 0.0, 1.0)
		var q: Vector2 = a + ab * t
		var d: float = pos.distance_squared_to(q)
		if d < best_d:
			best_d = d
			best_s = river_cum[i] + sqrt(l2) * t
	return best_s


func river_pos(s: float) -> Vector2:
	s = clampf(s, 0.0, river_len)
	var lo: int = 0
	var hi: int = river.size() - 1
	while hi - lo > 1:
		var mid: int = (lo + hi) / 2
		if river_cum[mid] <= s:
			lo = mid
		else:
			hi = mid
	var seg_len: float = river_cum[hi] - river_cum[lo]
	if seg_len <= 0.0001:
		return river[lo]
	var t: float = (s - river_cum[lo]) / seg_len
	return (river[lo] as Vector2).lerp(river[hi], t)


func river_path_points(s_from: float, s_to: float, step: float = 0.45) -> Array:
	var out: Array = []
	var dist: float = absf(s_to - s_from)
	var n: int = maxi(1, int(ceil(dist / step)))
	for i in range(n + 1):
		out.append(river_pos(lerpf(s_from, s_to, float(i) / float(n))))
	return out


# ---------------------------------------------------------------- скорости и стоимость

func foot_factor(pos: Vector2) -> float:
	var t: int = terrain_at(pos)
	var f: float = TERRAIN_FOOT[t]
	if t != Terrain.WATER and dist_to_road(pos) < 0.75:
		f *= 1.15
	return f


func foot_speed_at(pos: Vector2) -> float:
	return FOOT_BASE_SPEED * foot_factor(pos)


func uaz_speed_at(pos: Vector2) -> float:
	if dist_to_road(pos) < 0.8:
		return UAZ_ROAD_SPEED
	return TERRAIN_UAZ[terrain_at(pos)]


func foot_step_cost(tx: int, ty: int) -> float:
	var t: int = terrain[ty][tx]
	if t == Terrain.WATER:
		return 999.0
	var c: float = TERRAIN_FOOT_COST[t]
	if dist_to_road(Vector2(tx + 0.5, ty + 0.5)) < 0.8:
		c *= 0.85
	return c


func uaz_step_cost(tx: int, ty: int) -> float:
	var t: int = terrain[ty][tx]
	if t == Terrain.WATER:
		return 999.0
	if dist_to_road(Vector2(tx + 0.5, ty + 0.5)) < 0.8:
		return 1.0
	return TERRAIN_UAZ_COST[t]


# ---------------------------------------------------------------- поиск пути (A*)

func _nearest_passable(tile: Vector2i, use_uaz: bool) -> Vector2i:
	if tile.x >= 0 and tile.y >= 0 and tile.x < COLS and tile.y < ROWS and terrain[tile.y][tile.x] != Terrain.WATER:
		return tile
	var best := Vector2i(-1, -1)
	var best_d: float = INF
	for r in range(1, 5):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var nx: int = tile.x + dx
				var ny: int = tile.y + dy
				if nx < 0 or ny < 0 or nx >= COLS or ny >= ROWS:
					continue
				if terrain[ny][nx] == Terrain.WATER:
					continue
				var d: float = float(dx * dx + dy * dy)
				if d < best_d:
					best_d = d
					best = Vector2i(nx, ny)
		if best.x >= 0:
			break
	return best


func find_path(from: Vector2, to: Vector2, mode: String = "foot") -> Array:
	var use_uaz: bool = mode == "uaz"
	# и старт, и цель приводятся к проходимой клетке: из воды путь не начинается
	var st: Vector2i = _nearest_passable(_tile_of(from), use_uaz)
	var gl: Vector2i = _nearest_passable(_tile_of(to), use_uaz)
	if st.x < 0 or gl.x < 0:
		return []
	var n: int = COLS * ROWS
	var g: PackedFloat32Array = PackedFloat32Array()
	g.resize(n)
	g.fill(1e9)
	var came: PackedInt32Array = PackedInt32Array()
	came.resize(n)
	came.fill(-1)
	var closed: PackedByteArray = PackedByteArray()
	closed.resize(n)
	closed.fill(0)
	var in_open: PackedByteArray = PackedByteArray()
	in_open.resize(n)
	in_open.fill(0)
	var start_i: int = st.y * COLS + st.x
	var goal_i: int = gl.y * COLS + gl.x
	var min_cost: float = 1.0 if use_uaz else 0.78
	var open: Array = [start_i]
	g[start_i] = 0.0
	in_open[start_i] = 1
	var found: bool = false
	while not open.is_empty():
		# извлечение узла с минимальной оценкой
		var best_k: int = 0
		var best_f: float = INF
		for k in range(open.size()):
			var idx: int = open[k]
			var ix: int = idx % COLS
			var iy: int = idx / COLS
			var h: float = Vector2(ix - gl.x, iy - gl.y).length() * min_cost
			var f: float = g[idx] + h
			if f < best_f:
				best_f = f
				best_k = k
		var cur: int = open[best_k]
		open.remove_at(best_k)
		in_open[cur] = 0
		if cur == goal_i:
			found = true
			break
		closed[cur] = 1
		var cx: int = cur % COLS
		var cy: int = cur / COLS
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				if dx == 0 and dy == 0:
					continue
				var nx: int = cx + dx
				var ny: int = cy + dy
				if nx < 0 or ny < 0 or nx >= COLS or ny >= ROWS:
					continue
				var ni: int = ny * COLS + nx
				if closed[ni] == 1:
					continue
				if terrain[ny][nx] == Terrain.WATER:
					continue
				if dx != 0 and dy != 0:
					if terrain[cy][nx] == Terrain.WATER or terrain[ny][cx] == Terrain.WATER:
						continue
				var step_c: float = (uaz_step_cost(nx, ny) if use_uaz else foot_step_cost(nx, ny)) * (1.41421356 if (dx != 0 and dy != 0) else 1.0)
				var tent: float = g[cur] + step_c
				if tent < g[ni] - 0.00001:
					g[ni] = tent
					came[ni] = cur
					if in_open[ni] == 0:
						open.append(ni)
						in_open[ni] = 1
	if not found:
		return []
	var tiles: Array = []
	var c: int = goal_i
	var guard: int = 0
	while c != -1 and guard < n + 5:
		tiles.append(c)
		if c == start_i:
			break
		c = came[c]
		guard += 1
	tiles.reverse()
	var pts: Array = [from]
	for idx in tiles:
		pts.append(Vector2(idx % COLS + 0.5, idx / COLS + 0.5))
	pts.append(to)
	# убираем близкие дубли
	var clean: Array = [pts[0]]
	for i in range(1, pts.size()):
		if (pts[i] as Vector2).distance_to(clean[clean.size() - 1]) > 0.04:
			clean.append(pts[i])
	if clean.size() == 1:
		clean.append(to)
	if use_uaz:
		return _drop_collinear(clean)
	return _simplify_foot(clean)


func _segment_clear(a: Vector2, b: Vector2) -> bool:
	var d: float = a.distance_to(b)
	if d < 0.001:
		return true
	var steps: int = int(ceil(d / 0.2))
	for i in range(steps + 1):
		var p: Vector2 = a.lerp(b, float(i) / float(steps))
		if not in_bounds(p) or terrain_at(p) == Terrain.WATER:
			return false
	return true


func _simplify_foot(pts: Array) -> Array:
	var out: Array = []
	var n: int = pts.size()
	var anchor: int = 0
	out.append(pts[0])
	while anchor < n - 1:
		var j: int = n - 1
		while j > anchor + 1 and not _segment_clear(pts[anchor], pts[j]):
			j -= 1
		out.append(pts[j])
		anchor = j
	return out


func _drop_collinear(pts: Array) -> Array:
	if pts.size() <= 2:
		return pts
	var out: Array = [pts[0]]
	for i in range(1, pts.size() - 1):
		var a: Vector2 = out[out.size() - 1]
		var b: Vector2 = pts[i]
		var c: Vector2 = pts[i + 1]
		var ab: Vector2 = (b - a)
		var bc: Vector2 = (c - b)
		if ab.length() > 0.001 and bc.length() > 0.001:
			var cross: float = absf(ab.normalized().cross(bc.normalized()))
			if cross < 0.03 and ab.dot(bc) > 0.0:
				continue
		out.append(b)
	out.append(pts[pts.size() - 1])
	return out


# ---------------------------------------------------------------- оценка времени

## Оценка времени пешего перехода: интегрируем скорость по всей длине пути (как при реальном движении),
## а не только по середине отрезка — иначе на длинных отрезках через лес/поле оценка заметно врёт.
func foot_est_time(path: Array) -> float:
	var total: float = 0.0
	for i in range(path.size() - 1):
		var a: Vector2 = path[i]
		var b: Vector2 = path[i + 1]
		var d: float = a.distance_to(b)
		if d < 0.0001:
			continue
		var steps: int = maxi(1, int(ceil(d / 0.2)))
		var sd: float = d / float(steps)
		for k in range(steps):
			var p: Vector2 = a.lerp(b, (float(k) + 0.5) / float(steps))
			total += sd / foot_speed_at(p)
	return total


func uaz_est_time(path: Array) -> float:
	var total: float = 0.0
	for i in range(path.size() - 1):
		var a: Vector2 = path[i]
		var b: Vector2 = path[i + 1]
		var d: float = a.distance_to(b)
		if d < 0.0001:
			continue
		var steps: int = maxi(1, int(ceil(d / 0.25)))
		var sd: float = d / float(steps)
		for k in range(steps):
			var p: Vector2 = a.lerp(b, (float(k) + 0.5) / float(steps))
			total += sd / maxf(uaz_speed_at(p), 0.05)
	return total


func path_length(path: Array) -> float:
	var total: float = 0.0
	for i in range(path.size() - 1):
		total += (path[i] as Vector2).distance_to(path[i + 1])
	return total
