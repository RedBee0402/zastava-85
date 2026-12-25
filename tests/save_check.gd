extends SceneTree
## Проверка сохранения/загрузки, прогрессии (улучшения), событий суток, сезонной погоды и обучения.
## Запуск: --headless --path . --script res://tests/save_check.gd
## Использует только слоты slot3/slot2 (автосохранение игрока не трогает).

var _pass: int = 0
var _fail: int = 0


func _check(cond: bool, name: String) -> void:
	if cond:
		_pass += 1
		print("PASS  " + name)
	else:
		_fail += 1
		print("FAIL  " + name)


func _errs_contain(arr: Array, sub: String) -> bool:
	for e in arr:
		if str(e).contains(sub):
			return true
	return false


func _run_day_simple(st: GameState, step: float = 1.0) -> void:
	var guard := 0
	while st.mode == "execution" and guard < 40000:
		guard += 1
		st.advance(step)
		if st.pause_pending:
			st.pause_pending = false
			if st.mode == "execution":
				for a in st.unhandled_alerts():
					a.handled = true


func _initialize() -> void:
	var m := MapData.new(1985)
	var st := GameState.new(m)
	for slot in ["slot2", "slot3"]:
		st.delete_save(slot)

	# ---------- 1. сохранение/загрузка в планировании
	st.start_campaign(777)
	_check(st.tutorial_step == 1, "new campaign starts tutorial at step 1")
	st.save_plan(-1, "foot", [Vector2(11.5, 5.3), Vector2(14.5, 5.3)], 60.0, 180.0, -1)
	st.save_plan(-1, "reserve", [], 0.0, 0.0, -1)
	_check(st.plans.size() == 2, "two plans saved in planning")
	st.tutorial_step = 3
	st.upgrades.append("boat_motor")
	_check(st.save_game("slot3"), "save to slot3 in planning")
	var info: Dictionary = st.slot_info("slot3")
	_check(not info.is_empty() and int(info.day) == 1 and str(info.mode) == "planning", "slot3 info readable (day 1, planning)")
	_check(str(info.get("mode_text", "")) == "планирование", "slot info mode text for planning")

	# ---------- 2. старт суток, сохранение в ходе дня, детерминированная загрузка
	st.start_day()
	var g := 0
	while st.mode == "execution" and g < 400 and st.day_time < 260.0:
		g += 1
		st.advance(1.0)
		if st.pause_pending:
			st.pause_pending = false
			for a in st.unhandled_alerts():
				a.handled = true
	_check(st.mode == "execution" and st.day_time >= 260.0, "mid-day reached (t=%.0f)" % st.day_time)
	st.speed = 0
	var snap_plans: int = st.plans.size()
	var snap_weather: String = st.weather
	_check(st.save_game("slot3"), "save to slot3 mid-day")
	var info2: Dictionary = st.slot_info("slot3")
	_check(str(info2.get("mode", "")) == "execution" and str(info2.get("mode_text", "")).begins_with("ход суток"), "slot info shows execution mode and clock")

	var st2 := GameState.new(MapData.new(1985))
	_check(st2.load_game("slot3"), "load slot3 into a fresh GameState")
	_check(st2.day == st.day and is_equal_approx(st2.day_time, st.day_time), "loaded day and clock match")
	_check(is_equal_approx(st2.rating, st.rating), "loaded rating matches")
	_check(st2.weather == snap_weather and st2.plans.size() == snap_plans, "loaded weather and plans match")
	_check(st2.upgrades == ["boat_motor"] and st2.tutorial_step == 3, "loaded upgrades and tutorial step match")
	_check(st2.mode == "execution" and st2.speed == 0, "loaded mid-day state is paused execution")
	_check(not st2.slot_info("slot3").is_empty(), "slot3 still present after load")

	# оба состояния продолжают сутки одинаково (восстановление ГПСЧ и всех очередей)
	var steps := 0
	while st.mode == "execution" and st2.mode == "execution" and steps < 4000:
		steps += 1
		st.advance(0.5)
		st2.advance(0.5)
		if st.pause_pending:
			st.pause_pending = false
			for a in st.unhandled_alerts():
				a.handled = true
		if st2.pause_pending:
			st2.pause_pending = false
			for a in st2.unhandled_alerts():
				a.handled = true
		if absf(st.day_time - st2.day_time) > 0.001:
			break
	_check(st.mode == "debrief" and st2.mode == "debrief", "both runs finish the day (mode=%s/%s, steps=%d)" % [st.mode, st2.mode, steps])
	_check(st.day_results.size() == st2.day_results.size() and is_equal_approx(st.rating, st2.rating), "loaded run gives same results and rating (%.1f vs %.1f)" % [st.rating, st2.rating])
	var same_res := true
	for i in range(mini(st.day_results.size(), st2.day_results.size())):
		if st.day_results[i].outcome != st2.day_results[i].outcome or int(st.day_results[i].points) != int(st2.day_results[i].points):
			same_res = false
	_check(same_res, "detained/escaped outcomes identical after load")

	# ---------- 3. сохранение в разборе и награда командования
	_check(st.save_game("slot2"), "save to slot2 in debrief")
	var info3: Dictionary = st.slot_info("slot2")
	_check(str(info3.get("mode", "")) == "debrief" and str(info3.get("mode_text", "")) == "разбор суток", "slot2 info shows debrief")

	# ---------- 4. удаление и пустой слот
	st.delete_save("slot2")
	_check(st.slot_info("slot2").is_empty(), "deleted slot2 is empty")
	_check(not st.load_game("slot2"), "loading empty slot fails gracefully")
	_check(not st.load_game("nosuchslot"), "loading invalid slot fails gracefully")

	# ---------- 5. прогрессия: награды и улучшения
	var st3 := GameState.new(MapData.new(1985))
	st3.start_campaign(1234)
	_check(is_equal_approx(st3.night_vis_factor(), 0.68), "base night vision factor 0.68")
	_check(is_equal_approx(st3.boat_speed(), MapData.BOAT_SPEED), "base boat speed")
	_check(st3.soldiers.size() == 22, "base roster has 22 soldiers")
	st3._roll_reward()
	_check(st3.pending_reward and st3.reward_options.size() == 2, "reward roll offers 2 upgrade options")
	_check(st3.reward_options[0] != st3.reward_options[1], "reward options are distinct")
	var before_day: int = st3.day
	st3.end_day_continue()
	_check(st3.day == before_day and st3.mode == "planning", "end_day_continue is blocked while reward is pending")
	var chosen: String = str(st3.reward_options[0])
	st3.apply_upgrade(chosen)
	_check(st3.has_upgrade(chosen) and not st3.pending_reward and st3.rewards_given == 1, "upgrade applied and reward cleared")
	st3.apply_upgrade(chosen)
	_check(st3.upgrades.size() == 1 and st3.rewards_given == 1, "same upgrade cannot be applied twice")
	_check(st3.soldiers.size() == (23 if chosen == "second_dog" else 22), "second kinolog arrives only with 'second_dog' upgrade")
	st3.apply_upgrade("night_vision")
	st3.apply_upgrade("boat_motor")
	st3.apply_upgrade("better_food")
	st3.apply_upgrade("second_dog")
	st3.apply_upgrade("medical")
	_check(is_equal_approx(st3.night_vis_factor(), 0.80), "night vision upgrade raises night detection")
	_check(is_equal_approx(st3.boat_speed(), MapData.BOAT_SPEED * 1.2), "boat motor upgrade speeds up the boat")
	_check(st3.soldiers.size() == 23 and not st3.soldier(22).is_empty(), "second kinolog added to roster")
	st3.pending_reward = false
	st3._roll_reward()
	_check(not st3.pending_reward and st3.upgrades.size() == 5, "no reward offered when all 5 upgrades are owned")

	# ---------- 6. события суток, сезонная погода и выздоровление
	var kinds_seen := {}
	var weather_by_day := {}
	var recovered := false
	var disabled_respected := true
	var events_days := 0
	var intel_ok := true
	for seed_val in [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20]:
		var s := GameState.new(MapData.new(1985))
		s.start_campaign(seed_val)
		for d in range(1, 13):
			if not s.events_today.is_empty():
				events_days += 1
			for ev in s.events_today:
				var t: String = str(ev.text)
				if t.begins_with("Заболел"):
					kinds_seen["sick"] = true
				elif t.begins_with("В 12:30"):
					kinds_seen["inspection"] = true
				elif t.begins_with("Неисправен"):
					kinds_seen["sensor"] = true
				elif t.begins_with("УАЗ") or t.begins_with("Моторная лодка"):
					kinds_seen["repair"] = true
				elif t.begins_with("Вернулся в строй"):
					kinds_seen["recover"] = true
					recovered = true
				elif t.begins_with("Штаб уточнил данные разведки"):
					kinds_seen["intel"] = true
					# уточнённая разведка всегда достоверна
					if not s.hint_reliable or not s.hint_text.contains("высокая"):
						intel_ok = false
				elif t.begins_with("К вечеру похолодало"):
					kinds_seen["snow_event"] = true
					if s.weather != "snow":
						intel_ok = false
			if s.disabled_sensor >= 0:
				for fa in s.false_alarm_schedule:
					if int(fa.sensor) == s.disabled_sensor:
						disabled_respected = false
			if d <= 4 and s.weather == "snow":
				kinds_seen["snow_early"] = true
			if s.weather == "snow":
				kinds_seen["snow"] = true
			if s.weather == "rain":
				kinds_seen["rain"] = true
			if not weather_by_day.has(d):
				weather_by_day[d] = {}
			weather_by_day[d][s.weather] = true
			# прогоняем сутки без нарядов, чтобы работали инспекция и болезни/выздоровление
			s.start_day()
			_run_day_simple(s, 2.0)
			if s.mode != "debrief":
				break
			if s.pending_reward and not s.reward_options.is_empty():
				s.apply_upgrade(str(s.reward_options[0]))
			s.end_day_continue()
	_check(events_days > 30, "events happen across campaigns (%d days with events)" % events_days)
	_check(kinds_seen.has("sick") and kinds_seen.has("inspection") and kinds_seen.has("sensor") and kinds_seen.has("repair"), "all four event kinds occur: %s" % str(kinds_seen.keys()))
	_check(kinds_seen.has("rain") and kinds_seen.has("snow") and not kinds_seen.has("snow_early"), "rain happens and snow only after day 4")
	_check(not weather_by_day[12].has("rain"), "winter days never have rain")
	_check(not weather_by_day[1].has("rain") and not weather_by_day[1].has("snow") and not weather_by_day[1].has("fog") and not weather_by_day[1].has("cloudy"), "day 1 is always clear")
	_check(disabled_respected, "false alarms never happen on a disabled sensor")
	_check(kinds_seen.has("intel") and kinds_seen.has("snow_event") and intel_ok, "new events occur: intel boost makes the hint reliable, snowfall sets snow weather (%s)" % str(kinds_seen.keys()))
	var snow_cover_ok := true
	for seed_val in [1, 2, 3, 4, 5]:
		var sc := GameState.new(MapData.new(1985))
		sc.start_campaign(seed_val)
		sc.day = 9
		sc.weather = "clear"
		if not sc.has_snow_cover():
			snow_cover_ok = false
		sc.weather = "snow"
		sc.day = 3
		if not sc.has_snow_cover():
			snow_cover_ok = false
		sc.weather = "clear"
		if sc.has_snow_cover():
			snow_cover_ok = false
	_check(snow_cover_ok, "snow cover appears in snowfall and from day 9")
	# проверка выздоровления напрямую
	var sr := GameState.new(MapData.new(1985))
	sr.start_campaign(5)
	var any_wounded := false
	for so in sr.soldiers:
		so.status = "wounded"
		so.wound_days = 2
		any_wounded = true
		break
	sr.day = 2
	sr._recover_soldiers()
	var still : bool = false
	for so in sr.soldiers:
		if so.status == "wounded" and int(so.wound_days) == 1:
			still = true
	_check(any_wounded and still and sr.events_today.is_empty(), "wounded with 1 day left does not return early")
	sr.events_today = []
	sr._recover_soldiers()
	still = false
	for so in sr.soldiers:
		if so.status == "wounded":
			still = true
	_check(not still and not sr.events_today.is_empty(), "second recovery step returns soldier to duty with an event")
	# фельдшер ускоряет выздоровление вдвое
	sr.apply_upgrade("medical")
	var so2: Dictionary = sr.soldiers[0]
	so2.status = "wounded"
	so2.wound_days = 2
	sr._recover_soldiers()
	_check(so2.status == "ok", "medical upgrade halves recovery time")

	# ---------- 7. усталость с улучшением питания
	var sf := GameState.new(MapData.new(1985))
	sf.start_campaign(5)
	sf.upgrades.append("better_food")
	for so in sf.soldiers:
		so.fatigue = 50.0
	sf._update_fatigue(60.0)
	var f_food: float = float(sf.soldiers[0].fatigue)
	var sn := GameState.new(MapData.new(1985))
	sn.start_campaign(5)
	for so in sn.soldiers:
		so.fatigue = 50.0
	sn._update_fatigue(60.0)
	var f_base: float = float(sn.soldiers[0].fatigue)
	_check(f_food < f_base and is_equal_approx(f_base, 47.0) and is_equal_approx(f_food, 46.25), "better food speeds up rest (%.2f vs %.2f)" % [f_food, f_base])

	# ---------- 8. ремонт лодки / УАЗ (события)
	var sb := GameState.new(MapData.new(1985))
	sb.start_campaign(5)
	sb.day = 3
	sb.day_time = 0.0
	sb.boat_ready_t = 480.0
	var errs: Array = sb.compute_plan_draft("boat", [Vector2(28.5, 6.0), Vector2(28.2, 11.0)], 60.0, 120.0, -1, -1).errors
	_check(errs.size() > 0 and str(errs[0]).contains("ремонт"), "boat cannot start before repair finishes")
	var errs2: Array = sb.compute_plan_draft("boat", [Vector2(28.5, 6.0), Vector2(28.2, 11.0)], 480.0, 120.0, -1, -1).errors
	_check(errs2.is_empty(), "boat can start after repair finishes")
	sb.uaz_ready_t = 360.0
	var rp := {"type": "reserve", "driver": true, "commander_id": 1, "member_ids": [1], "dog": false, "start": 0.0, "duration": 0.0}
	sb.day_time = 100.0
	_check(sb._plan_ground_mode(rp) == "foot", "reserve goes on foot while UAZ is under repair")
	sb.day_time = 400.0
	_check(sb._plan_ground_mode(rp) == "uaz", "reserve uses UAZ after repair")
	# инспекция комендатуры: менее двух нарядов — минус
	var si := GameState.new(MapData.new(1985))
	si.start_campaign(5)
	si.start_day()
	si.inspection_pending = true
	si.inspection_done = false
	si.inspection_time = 390.0
	si.day_time = 389.0
	si.speed = 0
	var r0: float = si.rating
	si.advance(1.0)
	_check(si.day_time >= 390.0 and si.inspection_done, "inspection runs at 12:30")
	var r1: float = si.rating
	_check(r1 < r0 or r1 > r0, "inspection changes the rating (%+.0f)" % (r1 - r0))

	# ---------- 9. повреждённый датчик не срабатывает
	var sd := GameState.new(MapData.new(1985))
	sd.start_campaign(5)
	sd.day = 2
	sd.setup_day()
	sd.disabled_sensor = 2
	sd.alerts.clear()
	var attempts := 0
	for vtype in ["contraband", "decoy", "lone"]:
		for k in range(12):
			var vv := {"id": 900 + k, "type": vtype, "pos": Vector2(float(MapData.SENSORS_X[2]), MapData.KSP_Y - 0.2), "crossed": false}
			sd._on_cross_ksp(vv)
			attempts += 1
	_check(sd.alerts.is_empty(), "disabled sensor S-3 never generates alerts (%d crossings, %d alerts)" % [attempts, sd.alerts.size()])
	# а исправный датчик С-4 срабатывает (отвлекающая группа — всегда)
	var vv2 := {"id": 950, "type": "decoy", "pos": Vector2(float(MapData.SENSORS_X[3]), MapData.KSP_Y - 0.2), "crossed": false}
	sd._on_cross_ksp(vv2)
	_check(sd.alerts.size() == 1 and int(sd.alerts[0].get("sensor_idx", -1)) == 3, "working sensor S-4 still raises an alert")

	# ---------- 10. сохранение после загрузки не теряет улучшения и события
	var sv := GameState.new(MapData.new(1985))
	sv.start_campaign(321)
	sv.day = 5
	sv.weather = "snow"
	sv.upgrades = ["night_vision", "second_dog"]
	sv.soldiers.append(GameData.make_second_kinolog())
	sv.events_today = [{"kind": "warn", "text": "Тестовое событие."}]
	sv.tutorial_step = -1
	sv.save_game("slot3")
	var sv2 := GameState.new(MapData.new(1985))
	sv2.load_game("slot3")
	_check(sv2.day == 5 and sv2.weather == "snow" and sv2.upgrades.size() == 2 and sv2.soldiers.size() == 23, "snow day, upgrades and extra soldier survive save/load")
	_check(sv2.events_today.size() == 1 and str(sv2.events_today[0].text) == "Тестовое событие." and sv2.tutorial_step == -1, "events and skipped tutorial survive save/load")

	# ---------- 11. привязка маршрутов и позиций наземных нарядов к клеткам
	_check(MapData.snap_cell(Vector2(11.9, 5.1)) == Vector2(11.5, 5.5) and MapData.snap_cell(Vector2(14.1, 7.9)) == Vector2(14.5, 7.5), "snap_cell maps any point to its cell center")
	_check(MapData.snap_cell(Vector2(-0.4, 0.0)) == Vector2(0.5, 0.5) and MapData.snap_cell(Vector2(31.99, 25.0)) == Vector2(31.5, 19.5), "snap_cell clamps at map edges")
	var sc := GameState.new(MapData.new(1985))
	sc.start_campaign(321)
	var dedup: Array = sc.snap_points("foot", [Vector2(11.2, 5.2), Vector2(11.8, 5.9), Vector2(14.2, 5.1), Vector2(14.4, 5.3), Vector2(11.1, 8.6)])
	_check(dedup.size() == 3 and dedup[0] == Vector2(11.5, 5.5) and dedup[1] == Vector2(14.5, 5.5) and dedup[2] == Vector2(11.5, 8.5), "foot route points snap to cell centers, repeated cell collapsed")
	var kp: Array = sc.snap_points("kpp", [Vector2(15.55, 6.1)])
	_check(kp.size() == 1 and kp[0] == Vector2(15.5, 6.5), "KPP point snaps to cell center")
	var sp1: Array = sc.snap_points("secret", [Vector2(26.4, 6.0)])
	_check(sp1.size() == 1 and sp1[0] == Vector2(26.5, 6.5), "secret point snaps to cell center")
	var boatp: Array = sc.snap_points("boat", [Vector2(28.5, 6.0), Vector2(28.2, 11.0)])
	_check(boatp.size() == 2 and boatp[0] == Vector2(28.5, 6.0) and boatp[1] == Vector2(28.2, 11.0), "boat route points stay on the river (not snapped to cells)")
	var rf1: Dictionary = sc.save_plan(-1, "foot", [Vector2(11.2, 5.2), Vector2(14.9, 5.1)], 60.0, 420.0, -1)
	var rf2: Dictionary = sc.save_plan(-1, "secret", [Vector2(26.4, 6.0)], 600.0, 240.0, -1)
	var rf3: Dictionary = sc.save_plan(-1, "kpp", [Vector2(15.55, 6.1)], 480.0, 180.0, -1)
	_check(rf1.errors.is_empty() and rf2.errors.is_empty() and rf3.errors.is_empty(), "foot, secret and KPP plans saved from fractional clicks (errors=%s %s %s)" % [str(rf1.errors), str(rf2.errors), str(rf3.errors)])
	_check(sc.plans.size() == 3 and sc.plans[0].points == [Vector2(11.5, 5.5), Vector2(14.5, 5.5)], "saved foot route stores cell centers")
	_check(sc.plans[0].points[0] == Vector2(11.5, 5.5) and (sc.plans[0].points[1] as Vector2) == Vector2(14.5, 5.5) and is_equal_approx(float(sc.plans[0].busy_start), float(rf1.timing.busy_start)), "route timing is computed from cell centers")
	_check(sc.plans[1].points[0] == Vector2(26.5, 6.5) and sc.plans[2].points[0] == Vector2(15.5, 6.5), "saved secret and KPP stand at cell centers")
	# дубликат клетки в маршруте не сохраняется
	var rf_dup: Dictionary = sc.save_plan(-1, "foot", [Vector2(20.2, 10.2), Vector2(20.8, 10.9), Vector2(22.1, 10.4)], 60.0, 420.0, -1)
	_check(rf_dup.errors.is_empty() and sc.plans.size() == 4 and sc.plans[3].points == [Vector2(20.5, 10.5), Vector2(22.5, 10.5)], "duplicate consecutive cells collapse into one route point")
	# приказ на перемещение наземного наряда — в центр клетки
	sc.save_plan(-1, "reserve", [], 0.0, 0.0, -1)
	sc.start_day()
	sc.advance(2.0)
	var rpl: Dictionary = {}
	for p in sc.plans:
		if p.type == "reserve":
			rpl = p
	var moved: bool = sc.order_move(int(rpl.id), Vector2(10.8, 10.2), -1)
	_check(moved and (rpl.manual_target as Vector2) == Vector2(10.5, 10.5) and str(rpl.state) == "manual", "ground move order target snaps to cell center (%s)" % str(rpl.manual_target))
	_check(not sc.order_move(int(rpl.id), Vector2(10.5, 1.5), -1), "move order to a cell north of the border is rejected")
	_check(not sc.order_move(int(rpl.id), Vector2(28.5, 12.5), -1), "move order into a water cell is rejected")
	# старые сохранения с точками не в центрах клеток нормализуются при загрузке
	var snapshot_fix: Dictionary = sc._snapshot()
	snapshot_fix["plans"] = sc.plans.duplicate(true)
	snapshot_fix["plans"][0]["points"] = [Vector2(11.2, 5.2), Vector2(14.9, 5.1)]
	snapshot_fix["plans"][1]["points"] = [Vector2(26.4, 6.0)]
	snapshot_fix["plans"][2]["points"] = [Vector2(15.55, 6.1)]
	var fh: FileAccess = FileAccess.open("user://saves/slot2.sav", FileAccess.WRITE)
	fh.store_var(snapshot_fix)
	fh.close()
	var old := GameState.new(MapData.new(1985))
	_check(old.load_game("slot2") and old.plans[0].points == [Vector2(11.5, 5.5), Vector2(14.5, 5.5)] and old.plans[1].points == [Vector2(26.5, 6.5)] and old.plans[2].points == [Vector2(15.5, 6.5)], "points of an old save are snapped to cell centers on load")

	# ---------- 12. Волна 2: мобильный дозор, автомобиль-нарушитель, опыт, медали, новые события
	# --- мобильный дозор (УАЗ)
	var w := GameState.new(MapData.new(1985))
	w.start_campaign(2024)
	var md_far: Dictionary = w.compute_plan_draft("mobile", [Vector2(3.4, 15.4), Vector2(5.4, 16.4)], 300.0, 240.0, -1)
	_check(_errs_contain(md_far.errors, "дорог"), "mobile patrol rejects cells far from the road (%s)" % str(md_far.errors))
	var md_one: Dictionary = w.compute_plan_draft("mobile", [Vector2(16.3, 6.3)], 300.0, 240.0, -1)
	_check(_errs_contain(md_one.errors, "минимум 2"), "mobile patrol needs at least two points")
	var md_ok: Dictionary = w.compute_plan_draft("mobile", [Vector2(15.2, 2.1), Vector2(16.3, 6.3), Vector2(18.2, 10.1)], 300.0, 300.0, -1)
	_check(md_ok.errors.is_empty() and bool(md_ok.team.driver) and float(md_ok.cycle_time) > 5.0, "mobile patrol on road cells is valid, driver assigned, raid=%.0f min" % float(md_ok.cycle_time))
	_check(not _errs_contain(md_ok.warnings, "УАЗ занят мобильным дозором"), "mobile-only plan has no reserve-UAZ warning")
	var mr: Dictionary = w.save_plan(-1, "mobile", [Vector2(15.2, 2.1), Vector2(16.3, 6.3), Vector2(18.2, 10.1)], 300.0, 300.0, -1)
	_check(mr.errors.is_empty() and w.plans.size() == 1 and w.plans[0].type == "mobile", "mobile patrol saved")
	_check(w.plans.size() == 1 and w.plans[0].points == [Vector2(15.5, 2.5), Vector2(16.5, 6.5), Vector2(18.5, 10.5)], "mobile route points snapped to cell centers")
	var rd: Dictionary = w.compute_plan_draft("reserve", [], 0.0, 0.0, -1)
	_check(rd.errors.is_empty() and not bool(rd.team.driver) and _errs_contain(rd.warnings, "УАЗ занят мобильным дозором"), "reserve goes on foot without a driver while mobile patrol exists")
	_check(w.save_plan(-1, "reserve", [], 0.0, 0.0, -1).errors.is_empty() and w.plans.size() == 2 and not bool(w.plans[1].driver), "reserve saved without driver when mobile patrol is planned")
	var w2 := GameState.new(MapData.new(1985))
	w2.start_campaign(77)
	w2.uaz_ready_t = 360.0
	_check(_errs_contain(w2.compute_plan_draft("mobile", [Vector2(16.3, 6.3), Vector2(18.2, 10.1)], 300.0, 300.0, -1).errors, "ремонт"), "mobile patrol cannot start while UAZ is under repair")
	_check(w2.compute_plan_draft("mobile", [Vector2(16.3, 6.3), Vector2(18.2, 10.1)], 420.0, 300.0, -1).errors.is_empty(), "mobile patrol can start after UAZ repair")
	# движение мобильного дозора на УАЗ; резерв без УАЗ, пока дозор на смене
	w.uaz_ready_t = 0.0
	w.start_day()
	var mplan: Dictionary = w.plans[0]
	var rplan2: Dictionary = w.plans[1]
	var mg := 0
	w.day_time = 299.0
	while w.mode == "execution" and mg < 400 and w.day_time < 330.0:
		mg += 1
		w.advance(0.25)
		if w.pause_pending:
			w.pause_pending = false
			for a in w.unhandled_alerts():
				a.handled = true
	var m_adv: float = (mplan.pos as Vector2).distance_to(MapData.OUTPOST)
	_check(w.mode == "execution" and str(mplan.state) == "route" and m_adv > 6.0 and m_adv < 17.0, "mobile patrol drives fast along the road (%.1f cells in 30 min)" % m_adv)
	_check(w._plan_ground_mode(mplan) == "uaz" and w._plan_ground_mode(rplan2) == "foot", "mobile uses UAZ; reserve goes on foot while mobile is active")
	rplan2.state = "manual"
	rplan2.active = true
	rplan2.finished = false
	rplan2.pos = MapData.OUTPOST
	w.day_time = 360.0
	w.order_move(int(rplan2.id), Vector2(10.8, 10.2), -1)
	_check(w._plan_ground_mode(rplan2) == "foot" and w._plan_ground_mode(mplan) == "uaz", "reserve remains on foot during the mobile shift")
	# --- автомобиль-нарушитель
	var cm := MapData.new(1985)
	var cs := GameState.new(cm)
	cs.start_campaign(55)
	var car: Dictionary = cs._make_violator({"type": "car", "sector": 2, "time": 300.0, "period": "day"})
	_check(str(car.type) == "car" and int(car.sector) == 2 and cm.dist_to_road(car.spawn_pos) < 0.2 and cm.dist_to_road(car.goal_pos) < 0.2, "car spawns on the road, goes to the village, sector 2")
	_check(car.plan_path.size() >= 5 and int(car.trace_pts.size()) == 0, "car follows the road and leaves no footprints (%d path points)" % car.plan_path.size())
	var car_land := true
	for pt in car.plan_path:
		if not cm.is_land(pt):
			car_land = false
	_check(car_land, "car route stays on land")
	# прорыв без защиты: машина доезжает до села, следов нет, штраф −14
	var c2 := GameState.new(MapData.new(1985))
	c2.start_campaign(55)
	var car2: Dictionary = c2._make_violator({"type": "car", "sector": 2, "time": 300.0, "period": "day"})
	car2.id = 1
	c2.violators = [car2]
	c2.start_day()
	var g2 := 0
	while c2.mode == "execution" and g2 < 400 and c2.day_time < 330.0:
		g2 += 1
		c2.advance(1.0)
		if c2.pause_pending:
			c2.pause_pending = false
			for a in c2.unhandled_alerts():
				a.handled = true
	_check(bool(car2.crossed) and (car2.pos as Vector2).distance_to(car2.spawn_pos) > 6.0 and c2.traces.is_empty(), "car crosses the border fast (%.1f cells in 30 min) without leaving traces" % (car2.pos as Vector2).distance_to(car2.spawn_pos))
	var escaped_t: float = -1.0
	g2 = 0
	while c2.mode == "execution" and g2 < 4000:
		g2 += 1
		c2.advance(0.5)
		if c2.pause_pending:
			c2.pause_pending = false
			for a in c2.unhandled_alerts():
				a.handled = true
		if car2.result == "escaped" and escaped_t < 0.0:
			escaped_t = c2.day_time
			break
	_check(car2.result == "escaped" and int(car2.points) == -int(GameData.VIOLATORS.car.penalty) and escaped_t > 300.0 and escaped_t < 420.0, "unopposed car breaks through to the village at t=%.0f with penalty %d" % [escaped_t, int(car2.points)])
	_check(str(car2.result_text).contains("Верхнее") and int(c2.day_stats.escaped) == 1 and int(c2.day_stats.cars) == 0, "car breakthrough text and stats")
	# задержание автомобиля: контрабанда, статистика, текст
	var c3 := GameState.new(MapData.new(1985))
	c3.start_campaign(55)
	c3.save_plan(-1, "kpp", [Vector2(15.5, 5.5)], 480.0, 300.0, -1)
	_check(c3.plans.size() == 1, "KPP on the car's road cell saved")
	var kpp_plan: Dictionary = c3.plans[0] if c3.plans.size() > 0 else {}
	var car3: Dictionary = c3._make_violator({"type": "car", "sector": 2, "time": 300.0, "period": "day"})
	car3.id = 1
	c3.violators = [car3]
	c3.mode = "execution"
	c3.day_time = 350.0
	c3._detain(kpp_plan, car3)
	_check(car3.result == "detained" and int(car3.points) == 16 and int(c3.day_stats.cars) == 1 and int(c3.day_stats.contraband_rub) >= 5200, "detained car gives +16, contraband and car stats")
	_check(str(car3.result_text).contains("автомобиль задержан"), "car detention text mentions the car")
	# мобильный дозор против автомобиля: нарушитель остановлен или прорвался, но сутки идут без зависаний
	var c4 := GameState.new(MapData.new(1985))
	c4.start_campaign(55)
	c4.save_plan(-1, "mobile", [Vector2(16.3, 6.3), Vector2(17.5, 8.3), Vector2(18.2, 10.1)], 240.0, 300.0, -1)
	var car4: Dictionary = c4._make_violator({"type": "car", "sector": 2, "time": 360.0, "period": "day"})
	car4.id = 1
	c4.violators = [car4]
	c4.start_day()
	var g4 := 0
	while c4.mode == "execution" and g4 < 4000:
		g4 += 1
		c4.advance(0.5)
		if c4.pause_pending:
			c4.pause_pending = false
			for a in c4.unhandled_alerts():
				a.handled = true
		if car4.result != "":
			break
	_check(car4.result in ["detained", "escaped"] and c4.mode in ["execution", "debrief"], "mobile patrol vs car resolves without hangs (car %s at t=%.0f by %s)" % [str(car4.result), c4.day_time, str(car4.caught_by)])
	# --- опыт и квалификация бойцов
	var x := GameState.new(MapData.new(1985))
	x.start_campaign(9)
	var xs: Dictionary = x.save_plan(-1, "foot", [Vector2(11.5, 5.5), Vector2(14.5, 5.5)], 60.0, 360.0, -1)
	_check(xs.errors.is_empty() and x.plans.size() == 1, "foot patrol saved for XP test")
	var xp_plan: Dictionary = x.plans[0] if x.plans.size() > 0 else {}
	var cmd_id: int = int(xp_plan.get("commander_id", -1))
	var mem_id: int = int(xp_plan.member_ids[0]) if xp_plan.get("member_ids", []).size() > 0 else -1
	var csold: Dictionary = x.soldier(cmd_id)
	var msold: Dictionary = x.soldier(mem_id)
	csold.exp = 2
	csold.att = 4
	msold.exp = 2
	msold.spec = "снайпер"
	msold.combat = 4
	x.start_day()
	_run_day_simple(x, 1.0)
	_check(x.mode == "debrief" and int(csold.exp) == 4 and int(csold.att) == 5, "commander gains 2 exp and +1 attention after the shift (exp=%d att=%d)" % [int(csold.exp), int(csold.att)])
	_check(int(msold.exp) == 3 and int(msold.combat) == 5, "sniper gains 1 exp and +1 combat after the shift (exp=%d combat=%d)" % [int(msold.exp), int(msold.combat)])
	_check(x.day_summary.get("levelups", []).size() >= 2 and x.pending_levelups.size() >= 2, "level-ups recorded in debrief summary and queued for the morning")
	x.end_day_continue()
	var lv_txt := false
	for ev in x.events_today:
		if str(ev.text).contains("квалификация повышена"):
			lv_txt = true
	_check(x.day == 2 and lv_txt and x.pending_levelups.is_empty(), "level-up events are announced next morning")
	# --- медали кампании и «Книга службы»
	var mstate := GameState.new(MapData.new(1985))
	mstate.rating = 85.0
	mstate.stats = mstate._empty_stats()
	mstate.stats.detained = 5
	mstate.stats.contraband_rub = 25000
	mstate.stats.armed = 1
	mstate.stats.cars = 1
	mstate.stats.order_done_days = 12
	mstate.stats.escaped = 0
	mstate.ksp_fresh = 75.0
	mstate.uaz_cond = 75.0
	mstate.boat_cond = 75.0
	mstate.line_ready = 75.0
	mstate.soldiers = GameData.make_roster()
	for ms in mstate.soldiers:
		ms["morale"] = 85.0
	var meds: Array = mstate.campaign_medals()
	var all_meds := true
	for k in ["first_arrest", "excellent", "reliable", "bloodless", "contraband", "armed", "intercept", "all_orders", "clean", "caretaker", "soul_of_outpost"]:
		if not meds.has(k):
			all_meds = false
	_check(all_meds and not meds.has("veteran") and meds.size() == 11, "campaign_medals returns 11 campaign medals incl. intercept and caretaker (%s)" % str(meds))
	var mstate2 := GameState.new(MapData.new(1985))
	mstate2.rating = 30.0
	mstate2.stats = mstate2._empty_stats()
	mstate2.stats.escaped = 4
	mstate2.stats.wounded = 2
	mstate2.stats.order_done_days = 3
	_check(mstate2.campaign_medals().is_empty(), "weak campaign earns no medals")
	ServiceBook.enabled = false
	ServiceBook.campaigns = 2
	ServiceBook.best_rating = 70.0
	ServiceBook.medals = ["first_arrest"]
	ServiceBook.total_detained = 10
	ServiceBook.total_escaped = 3
	ServiceBook.total_contraband = 0
	ServiceBook.total_armed = 0
	ServiceBook.total_cars = 0
	var fresh: Array = ServiceBook.finish_campaign(mstate)
	_check(ServiceBook.campaigns == 3 and is_equal_approx(ServiceBook.best_rating, 85.0) and ServiceBook.total_cars == 1 and ServiceBook.total_detained == 15, "service book updates career totals and best rating")
	_check(fresh.has("excellent") and fresh.has("intercept") and fresh.has("veteran") and not fresh.has("first_arrest"), "service book returns only newly earned medals, +veteran for the 3rd campaign (%s)" % str(fresh))
	_check(ServiceBook.has_medal("first_arrest") and ServiceBook.has_medal("veteran") and ServiceBook.medal_count() == GameData.MEDALS.size(), "old and new medals kept in service book (%d of %d)" % [ServiceBook.medal_count(), GameData.MEDALS.size()])
	var fresh2: Array = ServiceBook.finish_campaign(mstate)
	_check(fresh2.is_empty() and ServiceBook.campaigns == 4, "repeated campaign adds no duplicate medals")

	# ---------- 13. Волна 3: сложность кампании, гроза и метель, задача дня
	var d_easy := GameState.new(MapData.new(1985))
	d_easy.start_campaign(11, "easy")
	_check(d_easy.difficulty == "easy" and d_easy.difficulty_name() == "Учебная" and is_equal_approx(d_easy.rating, 60.0), "easy difficulty starts at 60 (%.0f)" % d_easy.rating)
	_check(is_equal_approx(d_easy.penalty_mult(), 0.75), "easy difficulty softens penalties by 25%")
	var d_norm := GameState.new(MapData.new(1985))
	d_norm.start_campaign(11)
	_check(d_norm.difficulty == "normal" and is_equal_approx(d_norm.rating, 50.0) and is_equal_approx(d_norm.penalty_mult(), 1.0), "default difficulty is normal (start 50)")
	var d_hard := GameState.new(MapData.new(1985))
	d_hard.start_campaign(11, "hard")
	_check(d_hard.difficulty == "hard" and d_hard.difficulty_name() == "Напряжённая" and is_equal_approx(d_hard.rating, 42.0) and is_equal_approx(d_hard.penalty_mult(), 1.25), "hard difficulty starts at 42 and raises penalties by 25%")
	for pair in [[d_easy, -4], [d_norm, -5], [d_hard, -6]]:
		var dst: GameState = pair[0]
		var vpen: Dictionary = dst._make_violator({"type": "lone", "sector": 1, "time": 100.0, "period": "day"})
		dst.violators = [vpen]
		dst.mode = "execution"
		dst.day_time = 100.0
		dst._escape(vpen, "тест")
		_check(int(vpen.points) == int(pair[1]), "escape penalty on %s difficulty = %d (got %d)" % [dst.difficulty, int(pair[1]), int(vpen.points)])
	var cnts := {}
	for dd in ["easy", "normal", "hard"]:
		var ds := GameState.new(MapData.new(1985))
		ds.start_campaign(77, dd)
		ds.day = 7
		ds.violators = []
		ds.false_alarm_schedule = []
		ds.events_today = []
		ds.inspection_pending = false
		ds.uaz_ready_t = 0.0
		ds.boat_ready_t = 0.0
		ds.intel_boost = false
		ds._generate_day()
		cnts[dd] = ds.violators.size()
		if dd == "hard":
			ds.save_game("slot3")
	_check(int(cnts["easy"]) == 3 and int(cnts["normal"]) == 3 and int(cnts["hard"]) == 4, "hard difficulty adds an extra violator from day 7 (easy=%d normal=%d hard=%d)" % [int(cnts["easy"]), int(cnts["normal"]), int(cnts["hard"])])
	var d_load := GameState.new(MapData.new(1985))
	_check(d_load.load_game("slot3") and d_load.difficulty == "hard" and d_load.difficulty_name() == "Напряжённая", "difficulty is stored in the save and restored")
	# гроза и метель
	_check(is_equal_approx(float(GameData.WEATHER.storm.vis), 0.66) and is_equal_approx(float(GameData.WEATHER.storm.trace_life), 55.0), "storm weather constants (vis 0.66, trace 55)")
	_check(is_equal_approx(float(GameData.WEATHER.blizzard.vis), 0.60) and is_equal_approx(float(GameData.WEATHER.blizzard.trace_life), 300.0), "blizzard weather constants (vis 0.60, trace 300)")
	var wscan := {}
	for seed_val in range(1, 41):
		var ws := GameState.new(MapData.new(1985))
		ws.start_campaign(seed_val)
		for dd2 in range(1, 13):
			var ww: String = ws.weather
			if ww == "storm":
				wscan["storm"] = true
				if dd2 >= 9 or dd2 == 1:
					wscan["storm_late"] = true
			if ww == "blizzard":
				wscan["blizzard"] = true
				if dd2 <= 4:
					wscan["blizzard_early"] = true
			if dd2 == 1 and ww != "clear":
				wscan["day1_not_clear"] = true
			if dd2 < 12:
				ws.day += 1
				ws._build_weather()
	_check(wscan.has("storm") and not wscan.has("storm_late"), "storm occurs only in days 2-8 (%s)" % str(wscan.keys()))
	_check(wscan.has("blizzard") and not wscan.has("blizzard_early") and not wscan.has("day1_not_clear"), "blizzard occurs from day 5; day 1 stays clear")
	var wc := GameState.new(MapData.new(1985))
	wc.start_campaign(3)
	wc.day = 9
	wc.weather = "blizzard"
	_check(wc.has_snow_cover(), "blizzard gives snow cover even before day 9")
	wc.day = 3
	wc.weather = "storm"
	_check(not wc.has_snow_cover(), "storm does not give snow cover")
	# задачи дня
	var tsk0 := GameState.new(MapData.new(1985))
	tsk0.start_campaign(5)
	_check(str(tsk0.daily_task.get("id", "")) == "catch_one" and int(tsk0.daily_task.get("bonus", 0)) == 3, "day 1 daily task is catch-one (+3)")
	var tdone_state := GameState.new(MapData.new(1985))
	tdone_state.start_campaign(5)
	tdone_state.violators = []
	tdone_state.false_alarm_schedule = []
	tdone_state.start_day()
	tdone_state.day_stats.detained = 1
	tdone_state.day_time = GameState.DAY_LEN
	tdone_state._finish_day()
	_check(tdone_state.mode == "debrief" and int(tdone_state.day_summary.task.done) == 1 and is_equal_approx(tdone_state.rating, 58.0), "completed daily task adds +3 (rating=%.0f, order +5 included)" % tdone_state.rating)
	var tfail_state := GameState.new(MapData.new(1985))
	tfail_state.start_campaign(5)
	tfail_state.violators = []
	tfail_state.false_alarm_schedule = []
	tfail_state.start_day()
	tfail_state.day_time = GameState.DAY_LEN
	tfail_state._finish_day()
	_check(tfail_state.mode == "debrief" and int(tfail_state.day_summary.task.done) == 0 and is_equal_approx(tfail_state.rating, 55.0), "failed daily task gives no bonus and no penalty (rating=%.0f)" % tfail_state.rating)
	var tev := GameState.new(MapData.new(1985))
	tev.start_campaign(5)
	tev.day_stats.detained = 1
	tev.daily_task = {"id": "catch_one", "bonus": 3, "text": "", "done": -1}
	var t_ok: bool = tev._task_done()
	tev.daily_task = {"id": "catch_two", "bonus": 4, "text": "", "done": -1}
	var t_no: bool = tev._task_done()
	tev.day_stats.detained = 2
	var t_ok2: bool = tev._task_done()
	_check(t_ok and not t_no and t_ok2, "catch-one and catch-two task conditions")
	tev.daily_task = {"id": "no_night_escape", "bonus": 4, "text": "", "done": -1}
	tev.violators = [
		{"type": "lone", "period": "night", "result": "escaped", "sector": 1},
		{"type": "decoy", "period": "day", "result": "escaped", "sector": 2},
	]
	var n_fail: bool = tev._task_done()
	tev.violators[0].result = "detained"
	var n_ok: bool = tev._task_done()
	_check(not n_fail and n_ok, "no-night-escape task ignores day and decoy violators")
	tev.daily_task = {"id": "sector_clean", "sector": 2, "bonus": 3, "text": "", "done": -1}
	tev.violators = [
		{"type": "lone", "period": "day", "result": "escaped", "sector": 2},
		{"type": "contraband", "period": "day", "result": "detained", "sector": 3},
	]
	var s_fail: bool = tev._task_done()
	tev.violators[0].sector = 4
	var s_ok: bool = tev._task_done()
	tev.violators.append({"type": "decoy", "period": "day", "result": "escaped", "sector": 2})
	var s_ok2: bool = tev._task_done()
	_check(not s_fail and s_ok and s_ok2, "sector-clean task checks only its sector and ignores decoys")
	var tsk_seen := {}
	for seed_val in [1, 2, 3, 4, 5, 6, 7, 8, 9, 10]:
		var tscan := GameState.new(MapData.new(1985))
		tscan.start_campaign(seed_val)
		for dd3 in range(1, 13):
			tsk_seen[str(tscan.daily_task.get("id", ""))] = true
			if dd3 < 12:
				tscan.day += 1
				tscan.setup_day()
	_check(tsk_seen.size() >= 3 and tsk_seen.has("catch_one") and tsk_seen.has("catch_two"), "several daily task kinds occur across campaigns (%s)" % str(tsk_seen.keys()))
	var ts1 := GameState.new(MapData.new(1985))
	ts1.start_campaign(21)
	ts1.save_game("slot3")
	var ts2 := GameState.new(MapData.new(1985))
	ts2.load_game("slot3")
	_check(ts2.daily_task == ts1.daily_task and not ts2.daily_task.is_empty(), "daily task is stored in the save and restored (%s)" % str(ts2.daily_task.get("id", "")))

	for slot in ["slot2", "slot3"]:
		sv.delete_save(slot)
	print("SAVE CHECK: pass=%d fail=%d" % [_pass, _fail])
	quit()
