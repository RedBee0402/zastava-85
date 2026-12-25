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
	_check(st3.soldiers.size() == 21, "base roster has 21 soldiers")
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
	_check(st3.soldiers.size() == (22 if chosen == "second_dog" else 21), "second kinolog arrives only with 'second_dog' upgrade")
	st3.apply_upgrade("night_vision")
	st3.apply_upgrade("boat_motor")
	st3.apply_upgrade("better_food")
	st3.apply_upgrade("second_dog")
	st3.apply_upgrade("medical")
	_check(is_equal_approx(st3.night_vis_factor(), 0.80), "night vision upgrade raises night detection")
	_check(is_equal_approx(st3.boat_speed(), MapData.BOAT_SPEED * 1.2), "boat motor upgrade speeds up the boat")
	_check(st3.soldiers.size() == 22 and not st3.soldier(22).is_empty(), "second kinolog added to roster")
	st3.pending_reward = false
	st3._roll_reward()
	_check(not st3.pending_reward and st3.upgrades.size() == 5, "no reward offered when all 5 upgrades are owned")

	# ---------- 6. события суток, сезонная погода и выздоровление
	var kinds_seen := {}
	var weather_by_day := {}
	var recovered := false
	var disabled_respected := true
	var events_days := 0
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
	_check(sv2.day == 5 and sv2.weather == "snow" and sv2.upgrades.size() == 2 and sv2.soldiers.size() == 22, "snow day, upgrades and extra soldier survive save/load")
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

	for slot in ["slot2", "slot3"]:
		sv.delete_save(slot)
	print("SAVE CHECK: pass=%d fail=%d" % [_pass, _fail])
	quit()
