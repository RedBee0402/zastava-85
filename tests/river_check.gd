extends SceneTree
## Регрессионный тест правой части карты (река, правый берег):
## недоступные точки, маршруты без пересечения воды, спавн нарушителей, тревоги у реки.

var _pass: int = 0
var _fail: int = 0


func _check(cond: bool, name: String) -> void:
	if cond:
		_pass += 1
		print("PASS  ", name)
	else:
		_fail += 1
		print("FAIL  ", name)


func _initialize() -> void:
	var m := MapData.new(1985)
	# 1. достижимость берегов
	_check(m.find_path(MapData.OUTPOST, Vector2(26.5, 6.0), "foot").size() > 0, "west bank near river reachable")
	_check(m.find_path(MapData.OUTPOST, Vector2(27.4, 8.0), "foot").size() > 0, "west bank point x=27.4 reachable")
	for pt in [Vector2(29.8, 8.0), Vector2(30.6, 7.0), Vector2(31.2, 18.0), Vector2(30.2, 3.0)]:
		_check(m.is_land(pt) and m.find_path(MapData.OUTPOST, pt, "foot").is_empty(), "east bank point %s unreachable on foot" % str(pt))

	# 2. редактор/планирование: черновики
	var st := GameState.new(m)
	st.start_campaign(777)
	_check(not st.is_reachable_point(Vector2(30.6, 7.0)) and st.is_reachable_point(Vector2(26.5, 6.0)), "is_reachable_point separates banks")

	var pts_bad: Array = [Vector2(26.5, 5.5), Vector2(30.5, 7.5)]
	var d_bad: Dictionary = st.compute_plan_draft("foot", pts_bad, 120.0, 840.0, -1)
	_check(not d_bad.errors.is_empty() and str(d_bad.errors[0]).contains("за рекой"), "foot route with east-bank point rejected (errors=%s)" % str(d_bad.errors))
	_check(bool(d_bad.route.get("unreachable", false)) and _path_ok(m, d_bad.route.path), "bad foot route preview has no line across the river")

	var d_bad2: Dictionary = st.compute_plan_draft("foot", pts_bad, 120.0, 480.0, -1)
	_check(not d_bad2.errors.is_empty(), "east-bank foot route is rejected regardless of duration")
	_check(st.save_plan(-1, "foot", pts_bad, 120.0, 840.0, -1).errors.size() > 0 and st.plans.is_empty(), "save_plan refuses east-bank route")

	var s_bad: Dictionary = st.compute_plan_draft("secret", [Vector2(30.5, 6.5)], 600.0, 240.0, -1)
	_check(not s_bad.errors.is_empty(), "secret on east bank rejected (errors=%s)" % str(s_bad.errors))
	var s_ok: Dictionary = st.compute_plan_draft("secret", [Vector2(26.5, 6.5)], 600.0, 240.0, -1)
	_check(s_ok.errors.is_empty() and float(s_ok.timing.travel_out) > 20.0, "secret on west bank near river valid, travel=%s min" % str(snapped(float(s_ok.timing.travel_out), 1)))
	var k_bad: Dictionary = st.compute_plan_draft("kpp", [Vector2(30.5, 6.5)], 600.0, 240.0, -1)
	_check(not k_bad.errors.is_empty(), "KPP on east bank rejected")

	# 3. корректный пеший маршрут в правой части (наш берег вдоль реки); точки — центры клеток
	var pts_good: Array = [Vector2(25.5, 5.5), Vector2(26.5, 5.5), Vector2(26.5, 8.5), Vector2(25.5, 8.5)]
	var d_good: Dictionary = st.compute_plan_draft("foot", pts_good, 60.0, 780.0, -1)
	_check(d_good.errors.is_empty() and not bool(d_good.route.unreachable), "foot route along west bank near river valid (errors=%s)" % str(d_good.errors))
	_check(_path_ok(m, d_good.route.path) and d_good.route.path.size() >= 5, "valid route path stays on land (points=%d)" % d_good.route.path.size())

	# 4. лодочный дозор по реке
	var bpts: Array = [m.river_pos(6.0), m.river_pos(10.0), m.river_pos(14.5)]
	var bd: Dictionary = st.compute_plan_draft("boat", bpts, 900.0, 420.0, -1)
	var b_on_river := true
	for p in bd.route.path:
		if m.dist_to_river(p) > 0.25:
			b_on_river = false
	_check(bd.errors.is_empty() and b_on_river and bd.route.path.size() > 10, "boat route follows the river (errors=%s)" % str(bd.errors))

	# 5. боевой прогон: дозор в правой части реально доходит до всех точек, секрет выходит заранее
	st.save_plan(-1, "foot", pts_good, 60.0, 780.0, -1)
	_check(st.plans.size() == 1, "good foot patrol saved")
	var sec_ok: bool = st.save_plan(-1, "secret", [Vector2(26.5, 6.5)], 420.0, 240.0, -1).errors.is_empty()
	_check(sec_ok, "secret near river saved")
	st.start_day()
	var mind: Array = [INF, INF, INF, INF]
	var reached_t: Array = [-1.0, -1.0, -1.0, -1.0]
	var sec_arrived_t := -1.0
	var guard := 0
	while st.mode == "execution" and guard < 4000:
		guard += 1
		st.advance(0.5)
		if st.pause_pending:
			st.pause_pending = false
			for a in st.unhandled_alerts():
				a.handled = true
		var fp: Dictionary = {}
		var sp2: Dictionary = {}
		for p in st.plans:
			if p.type == "foot":
				fp = p
			elif p.type == "secret":
				sp2 = p
		if not fp.is_empty() and fp.active and not fp.finished:
			for i in range(4):
				var dd: float = (fp.pos as Vector2).distance_to(pts_good[i])
				if dd < mind[i]:
					mind[i] = dd
				if dd < 0.25 and reached_t[i] < 0.0:
					reached_t[i] = st.day_time
		if not sp2.is_empty() and sp2.state == "post" and sec_arrived_t < 0.0:
			sec_arrived_t = st.day_time
	_check(reached_t[0] > 0.0 and reached_t[1] > 0.0 and reached_t[2] > 0.0 and reached_t[3] > 0.0, "foot patrol visits all waypoints near river (t=%s)" % str(reached_t))
	_check(float(mind[0]) < 0.25 and float(mind[1]) < 0.25 and float(mind[2]) < 0.25 and float(mind[3]) < 0.25, "foot patrol passes within 250 m of each waypoint")
	_check(reached_t[0] > 0.0 and reached_t[1] > reached_t[0] and reached_t[2] > reached_t[1], "waypoints visited in order without jumps/bounces")
	_check(sec_arrived_t > 0.0 and sec_arrived_t >= 420.0 - 5.0 and sec_arrived_t <= 430.0, "secret occupies west-bank post on schedule (t=%s)" % str(sec_arrived_t))
	var bad_logs := 0
	for msg in st.messages:
		if str(msg.text).contains("не может"):
			bad_logs += 1
	_check(bad_logs == 0, "no 'cannot proceed' emergency logs during the day")
	_check(_path_ok(m, st.plans[0].path), "patrol runtime path never crosses water")

	# 6. нарушители: ни одного спавна в воде/на правом берегу и ни одного маршрута через воду
	var total := 0
	var bad_spawn := 0
	var bad_path := 0
	var bad_cross := 0
	for seed_val in range(1, 121):
		var m2 := MapData.new(1985)
		var st2 := GameState.new(m2)
		st2.start_campaign(seed_val * 13)
		for v in st2.violators:
			if v.type == "poachers":
				continue
			total += 1
			var sp: Vector2 = v.spawn_pos
			if m2.terrain_at(sp) == MapData.Terrain.WATER or m2.find_path(MapData.OUTPOST, sp, "foot").is_empty():
				bad_spawn += 1
			if not _path_ok(m2, v.plan_path) or v.plan_path.size() < 2:
				bad_path += 1
			if m2.find_path(sp, v.goal_pos, "foot").is_empty():
				bad_cross += 1
	_check(bad_spawn == 0, "violators never spawn in water/east bank (%d checked, bad=%d)" % [total, bad_spawn])
	_check(bad_path == 0, "violator paths never cross water (bad=%d)" % bad_path)
	_check(bad_cross == 0, "every violator spawn is connected to its goal by land (bad=%d)" % bad_cross)

	# 7. тревоги у реки: точка тревоги всегда на достижимом берегу, наряд выдвигается
	var st3 := GameState.new(MapData.new(1985))
	st3.start_campaign(55)
	st3.save_plan(-1, "reserve", [], 0.0, 0.0, -1)
	st3.start_day()
	st3.advance(2.0)
	var alerts_ok := true
	var dispatch_ok := true
	for x_cross in [24.4, 26.5, 27.6, 27.95]:
		var before: int = st3.alerts.size()
		st3._raise_sensor_alert(3, false, x_cross)
		if st3.alerts.size() <= before:
			alerts_ok = false
			continue
		var a: Dictionary = st3.alerts[st3.alerts.size() - 1]
		if not st3.is_reachable_point(a.pos):
			alerts_ok = false
			print("  unreachable alert pos for cross_x=", x_cross, " -> ", a.pos)
			a.handled = true
			continue
		var resp: Array = st3.find_responders(a)
		if resp.is_empty() or not st3.dispatch_plan(int(resp[0].id), a):
			dispatch_ok = false
		a.handled = true
		for p in st3.plans:
			if p.type == "reserve":
				p.state = "reserve_idle"
				p.finished = false
				p.active = true
				p.pos = MapData.OUTPOST
				p.path = []
				p.path_i = 0
	_check(alerts_ok, "sensor alerts near river always point to reachable west-bank position")
	_check(dispatch_ok, "reserve can be dispatched to every river-side alert")
	for v in st3.violators:
		v.handled = true

	print("RIVER CHECK: pass=%d fail=%d" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


func _path_ok(m: MapData, path: Array) -> bool:
	for i in range(path.size() - 1):
		var a: Vector2 = path[i]
		var b: Vector2 = path[i + 1]
		var steps: int = maxi(1, int(ceil(a.distance_to(b) / 0.1)))
		for k in range(steps + 1):
			var p: Vector2 = a.lerp(b, float(k) / float(steps))
			if m.terrain_at(p) == MapData.Terrain.WATER:
				return false
	return true
