extends SceneTree
## Дымовой тест логики: карта, планирование, сутки, полный прогон кампании.


func _initialize() -> void:
	var m := MapData.new(1985)
	print("map terrain rows=", m.terrain.size(), " river_len=", snapped(m.river_len, 0.1))
	var st := GameState.new(m)
	st.start_campaign(424242)
	print("day=", st.day, " mode=", st.mode, " weather=", st.weather, " violators=", st.violators.size())
	for v in st.violators:
		print("  violation: ", v.type, " sector=", v.sector, " time=", st.clock_str(v.spawn_time), " goal=", v.goal_pos)
	print("order: ", st.order_text)
	print("hint: ", st.hint_text, " reliable=", st.hint_reliable)

	# попытка создать пеший дозор
	var pts: Array = [Vector2(12.0, 6.0), Vector2(18.0, 6.0), Vector2(18.0, 10.0)]
	var draft: Dictionary = st.compute_plan_draft("foot", pts, 60.0, 360.0, -1)
	print("draft foot errors=", draft.errors, " warnings=", draft.warnings, " raid=", snapped(draft.cycle_time, 0.1), " team=", draft.team)
	var d2: Dictionary = st.save_plan(-1, "foot", pts, 60.0, 360.0, -1)
	print("save errors=", d2.errors, " plans=", st.plans.size())
	if st.plans.size() > 0:
		var p = st.plans[0]
		print("  plan ", p.label, " ", p.work_start, "-", p.service_end, " people=", st.plan_people(p), " dog=", p.dog)
	# резерв
	var dr: Dictionary = st.compute_plan_draft("reserve", [], 0.0, 0.0, -1)
	print("draft reserve errors=", dr.errors, " warnings=", dr.warnings, " team=", dr.team)
	var d3: Dictionary = st.save_plan(-1, "reserve", [], 0.0, 0.0, -1)
	print("save reserve errors=", d3.errors, " plans=", st.plans.size())
	# секрет
	var ds: Dictionary = st.compute_plan_draft("secret", [Vector2(15.0, 5.6)], 900.0, 240.0, -1)
	print("draft secret errors=", ds.errors, " warnings=", ds.warnings, " team=", ds.team)
	# лодка
	var bs: Array = [m.river_pos(4.0), m.river_pos(14.0)]
	var db: Dictionary = st.compute_plan_draft("boat", bs, 900.0, 420.0, -1)
	print("draft boat errors=", db.errors, " warnings=", db.warnings, " team=", db.team, " raid=", snapped(db.cycle_time, 0.1))

	st.start_day()
	print("started day: mode=", st.mode)
	var guard := 0
	while st.mode == "execution" and guard < 5000:
		guard += 1
		st.advance(0.5)
		if st.pause_pending:
			st.pause_pending = false
			var ua: Array = st.unhandled_alerts()
			if not ua.is_empty():
				var a: Dictionary = ua[ua.size() - 1]
				print("  ALERT ", a.clock, " ", a.kind, ": ", a.title, " | ", a.text)
				var resp: Array = st.find_responders(a)
				if not resp.is_empty() and a.kind != "escape":
					var chosen: Dictionary = {}
					for r in resp:
						if r.type != "reserve" and r.state != "pursuit":
							chosen = r
							break
					if chosen.is_empty() and a.kind == "visual":
						chosen = resp[0]
					if not chosen.is_empty():
						var ok: bool = st.dispatch_plan(int(chosen.id), a)
						print("    -> dispatch ", chosen.label, " ok=", ok)
				for u in st.unhandled_alerts():
					u.handled = true
	print("after day: mode=", st.mode, " day_time=", st.day_time, " rating=", st.rating)
	print("summary: ", st.day_summary.get("day"), " start=", st.day_summary.get("start_rating"), " end=", st.day_summary.get("end_rating"), " order_done=", st.day_summary.get("order_done"))
	for e in st.day_summary.get("events", []):
		print("  event ", e.points, ": ", e.text)
	for r in st.day_summary.get("results", []):
		print("  result ", r.name, " s", r.sector, " ", r.outcome, " ", r.points, " | ", r.text)
	print("messages: ", st.messages.size())
	for i in range(mini(12, st.messages.size())):
		var mm: Dictionary = st.messages[i]
		print("  [", mm.clock, "] ", mm.text)
	print("fatigue: ", snapped(st.soldiers[0].fatigue, 0.1), " status ", st.soldiers[0].status)
	quit()
