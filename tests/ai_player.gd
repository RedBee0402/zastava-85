extends RefCounted
## Тестовый «разумный игрок» для автопрогона кампании (не входит в игру).

var verbose := false


func _try(st: GameState, type: String, pts: Array, start: float, dur: float, cmd: int) -> bool:
	var draft: Dictionary = st.compute_plan_draft(type, pts, start, dur, cmd)
	if draft.errors.size() > 0:
		if verbose:
			print("   ! cannot plan ", type, ": ", draft.errors)
		return false
	var res: Dictionary = st.save_plan(-1, type, pts, start, dur, cmd)
	return res.errors.is_empty()


func _clamp_pts(m: MapData, pts: Array) -> Array:
	var out: Array = []
	for p in pts:
		var q: Vector2 = p
		var tries := 0
		while not m.is_land(q) and tries < 20:
			q.x -= 0.4
			tries += 1
		out.append(q)
	return out


func _sector_route(m: MapData, sec: int) -> Array:
	var cx: float = clampf(float(sec - 1) * 8.0 + 4.0, 3.0, 25.0)
	if sec == 4:
		cx = 24.8
	return _clamp_pts(m, [Vector2(cx - 1.7, 5.2), Vector2(cx + 1.7, 5.2), Vector2(cx + 1.7, 6.7), Vector2(cx - 1.7, 6.9)])


func _try_secret(st: GameState, pt: Vector2, want_start: float, want_dur: float) -> bool:
	var m: MapData = st.map
	var travel: float = m.foot_est_time(m.find_path(MapData.OUTPOST, pt, "foot"))
	var start: float = maxf(want_start, travel + 10.0)
	var dur: float = minf(want_dur, 1432.0 - travel - start)
	if dur < 120.0:
		return false
	return _try(st, "secret", [pt], start, dur, -1)


func _tired_count(st: GameState) -> int:
	var n := 0
	for s in st.soldiers:
		if s.status == "ok" and s.fatigue > 55.0:
			n += 1
	return n


## Ответы на утренние донесения с выбором (волна 5).
func answer_events(st: GameState) -> void:
	var guard := 0
	while not st.pending_event.is_empty() and guard < 5:
		guard += 1
		var ev: Dictionary = st.pending_event
		var opts: Array = ev.get("options", [])
		if opts.is_empty():
			st.pending_event = {}
			break
		var pick: int = 0
		match str(ev.get("id", "")):
			"sergeant_leave":
				pick = 0 if st.outpost_morale() > 66.0 else 1
			"spare_parts_offer":
				pick = 0 if st.parts >= 2 else 1
			"detained_talks":
				pick = 0 if st.day <= 9 else 1
			_:
				pick = 0
		st.resolve_event_choice(ev, opts[clampi(pick, 0, opts.size() - 1)])


## Хозяйственные работы: чинить технику, поддерживать КСП, рубеж и настроение (волна 4).
func assign_works_ai(st: GameState) -> void:
	if st.uaz_cond < 55.0:
		st.assign_work("repair_uaz")
	if st.boat_cond < 55.0:
		st.assign_work("repair_boat")
	if st.outpost_morale() < 62.0:
		st.assign_work("political")
	if st.ksp_fresh < 55.0:
		st.assign_work("plow_ksp")
	elif st.ksp_profile < 55.0:
		st.assign_work("profile_ksp")
	if st.line_ready < 70.0:
		st.assign_work("upgrade_line")


func plan_ai(st: GameState) -> void:
	answer_events(st)
	assign_works_ai(st)
	var m: MapData = st.map
	_try(st, "reserve", [], 0.0, 0.0, -1)
	# лодочный дозор на реке каждую ночь
	_try(st, "boat", m.river_path_points(6.0, 14.5, 1.5), 900.0, 480.0, -1)
	var hsec: int = st.hint_sector
	var hper: String = st.hint_period
	var htype: String = st.hint_type
	if htype == "car":
		# автомобиль-нарушитель прорывается по тракту через сектор 2:
		# перекрываем тракт КПП и мобильным дозором, прикрываем сектор пешим дозором
		_try(st, "kpp", [Vector2(16.4, 6.4)], 200.0, 700.0, -1)
		_try(st, "mobile", [Vector2(15.4, 2.9), Vector2(16.4, 6.4), Vector2(17.4, 8.9), Vector2(18.4, 10.4)], 90.0, 520.0, -1)
		_try(st, "foot", _sector_route(m, 2), 60.0, 840.0, -1)
		return
	if htype == "poachers":
		_try_secret(st, Vector2(26.2, 9.2), 960.0, 240.0)
		_try(st, "foot", _clamp_pts(m, [Vector2(24.6, 9.5), Vector2(24.6, 12.5), Vector2(23.5, 14.0)]), 840.0, 500.0, -1)
		return
	var cx: float = clampf(float(hsec - 1) * 8.0 + 4.0, 3.0, 25.0)
	if hsec == 4:
		cx = 24.8
	if hper == "night":
		_try_secret(st, Vector2(cx, 5.7), 930.0, 360.0)
		_try(st, "foot", _sector_route(m, hsec), 840.0, 600.0, -1)
	else:
		_try(st, "foot", _sector_route(m, hsec), 60.0, 840.0, -1)
		_try_secret(st, Vector2(cx, 5.9), 420.0, 420.0)
	# второй наряд в другой период и другом секторе
	var other_per: String = "day" if hper == "night" else "night"
	var osec: int = st.priority_sector
	if osec == hsec or osec == 4:
		osec = 2
		for cand in [2, 3, 1]:
			if cand != hsec:
				osec = cand
				break
	var ox: float = clampf(float(osec - 1) * 8.0 + 4.0, 3.0, 25.0)
	if other_per == "day":
		_try(st, "foot", _sector_route(m, osec), 240.0, 600.0, -1)
	else:
		_try_secret(st, Vector2(ox, 5.9), 930.0, 300.0)
	if htype == "armed":
		_try_secret(st, Vector2(12.8, 10.5), 1020.0, 240.0)


func handle_alerts(st: GameState) -> void:
	var progress := true
	var guard := 0
	while progress and guard < 12:
		guard += 1
		progress = false
		for a in st.unhandled_alerts():
			if a.kind == "escape":
				a.handled = true
				progress = true
				continue
			var resp: Array = st.find_responders(a)
			var chosen: Dictionary = {}
			if a.kind == "visual":
				var vv: Dictionary = st.violator_by_id(int(a.violator_id))
				if not vv.is_empty() and vv.type == "armed":
					# против вооружённой группы — сначала резерв
					for r in resp:
						if r.type == "reserve":
							chosen = r
							break
					if chosen.is_empty():
						for r in resp:
							if r.type != "reserve":
								chosen = r
								break
				else:
					for r in resp:
						if r.type != "reserve" and r.state != "pursuit":
							chosen = r
							break
					if chosen.is_empty():
						# если нарушителя уже кто-то преследует, резерв не гоняем
						var already := false
						for pp in st.plans:
							if pp.active and not pp.finished and int(pp.target_vid) == int(a.violator_id):
								already = true
								break
						if not already:
							for r in resp:
								if r.type == "reserve":
									chosen = r
									break
						if chosen.is_empty() and not already and not resp.is_empty():
							chosen = resp[0]
			elif a.kind == "trace":
				if a.get("track_ok", false):
					for r in resp:
						if r.type != "reserve":
							chosen = r
							break
				if chosen.is_empty():
					for r in resp:
						if r.type != "reserve" and r.pos.distance_to(a.pos) < 4.0:
							chosen = r
							break
			else:
				for r in resp:
					if r.type != "reserve" and r.pos.distance_to(a.pos) < 5.0:
						chosen = r
						break
			if not chosen.is_empty():
				st.dispatch_plan(chosen.id, a)
			else:
				a.handled = true
			progress = true
