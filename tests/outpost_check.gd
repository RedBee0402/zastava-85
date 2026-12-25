extends SceneTree
## Проверка волн 4–5: хозяйство заставы (КСП, техника, запчасти, рубеж, мораль, черты, работы)
## и события с выбором (утренние, дневные, цепочки, реакции мира).
## Запуск: --headless --path . --script res://tests/outpost_check.gd
## Использует только слот slot3 (автосохранение игрока не трогает).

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


func _fresh(seed_val: int = 909, diff: String = "normal") -> GameState:
	var st := GameState.new(MapData.new(1985))
	st.start_campaign(seed_val, diff)
	st.tutorial_step = -1
	return st


func _set_all_morale(st: GameState, v: float) -> void:
	for s in st.soldiers:
		s["morale"] = v


func _quiet_day(st: GameState) -> void:
	## Сброс дневных показателей для изолированной проверки _outpost_after_day.
	st.day_stats = st._empty_stats()
	st.order_failed = true
	st.daily_task = {}
	st.uaz_used_today = false
	st.boat_used_today = false
	st.plans = []
	for s in st.soldiers:
		if s.status == "ok":
			s.fatigue = 10.0


func _win_rate(st: GameState, line: float, trials: int) -> float:
	st.line_ready = line
	var wins: int = 0
	for i in range(trials):
		for s in st.soldiers:
			s.status = "ok"
			s.fatigue = 10.0
			s["morale"] = 60.0
			s["trait"] = ""
		st.day_stats = st._empty_stats()
		st.alerts = []
		st.messages = []
		st.day_events = []
		st.day_time = 400.0
		var v: Dictionary = st._make_violator({"type": "armed", "sector": 2, "time": 0.0, "period": "night"})
		v.id = 1
		v.state = "moving"
		v.pos = Vector2(8.5, 12.5)
		v.spotted = true
		st.violators = [v]
		var p: Dictionary = {"id": 1, "label": "Тест", "type": "secret", "state": "post", "pos": Vector2(8.5, 12.5),
			"commander_id": 4, "member_ids": [13, 14], "active": false, "finished": false, "dog": false,
			"target_vid": -1, "points": [], "manual_alert": -1, "search_until": -1.0, "stun_until": 0.0}
		st._resolve_encounter(p, v)
		if str(v.result) == "detained":
			wins += 1
	return float(wins) / float(trials)


func _initialize() -> void:
	var m := MapData.new(1985)
	var cleaner := GameState.new(m)
	cleaner.delete_save("slot3")

	# ================= 1. стартовое состояние хозяйства и состава
	var st := _fresh(909)
	_check(is_equal_approx(st.ksp_fresh, 80.0) and is_equal_approx(st.ksp_profile, 65.0) and is_equal_approx(st.uaz_cond, 80.0) and is_equal_approx(st.boat_cond, 85.0) and is_equal_approx(st.line_ready, 20.0) and st.parts == 2,
		"старт: КСП 80/65, УАЗ 80, лодка 85, рубеж 20, 2 запчасти")
	_check(st.soldiers.size() == 22 and not st.soldier(23).is_empty() and str(st.soldier(23).spec) == "сапёр" and str(st.soldier(23).surname) == "Кузнецов",
		"в составе 22 бойца, сапёр Кузнецов (id 23)")
	var traits_ok := true
	var traits_n: int = 0
	for s in st.soldiers:
		var tk: String = str(s.get("trait", ""))
		if tk != "":
			traits_n += 1
			if not GameData.TRAITS.has(tk):
				traits_ok = false
		if not s.has("morale"):
			traits_ok = false
	_check(traits_ok and traits_n >= 10, "у бойцов есть черты характера из таблицы и мораль (%d с чертами)" % traits_n)
	_check(absf(st.outpost_morale() - 60.0) < 4.0 and st.outpost_morale() >= 55.0 and st.outpost_morale() <= 65.0,
		"средняя мораль на старте около 60%% (%.1f)" % st.outpost_morale())
	var easy_st := _fresh(909, "easy")
	var hard_st := _fresh(909, "hard")
	_check(easy_st.parts == 3 and hard_st.parts == 1, "запчасти по сложности: учебная 3, обычная 2, напряжённая 1")
	_check(easy_st.outpost_morale() > hard_st.outpost_morale() + 5.0, "на учебной мораль выше, на напряжённой ниже")

	# ================= 2. износ КСП
	st = _fresh(910)
	st.ksp_fresh = 80.0
	st.ksp_profile = 65.0
	st.weather = "clear"
	st._outpost_decay_day()
	_check(absf(st.ksp_fresh - 71.0) < 0.01 and absf(st.ksp_profile - 62.0) < 0.01, "ясно: вспашка −9, профиль −3 за сутки")
	st.ksp_fresh = 80.0
	st.ksp_profile = 65.0
	st.weather = "rain"
	st._outpost_decay_day()
	_check(absf(st.ksp_fresh - 63.0) < 0.01 and absf(st.ksp_profile - 59.0) < 0.01, "дождь: вспашка −17, профиль −6")
	st.ksp_fresh = 80.0
	st.ksp_profile = 65.0
	st.weather = "storm"
	st._outpost_decay_day()
	_check(absf(st.ksp_fresh - 63.0) < 0.01 and absf(st.ksp_profile - 59.0) < 0.01, "гроза: вспашка −17, профиль −6")
	st.ksp_fresh = 80.0
	st.ksp_profile = 65.0
	st.weather = "snow"
	st._outpost_decay_day()
	_check(absf(st.ksp_fresh - 64.0) < 0.01 and absf(st.ksp_profile - 62.0) < 0.01, "снег: вспашка −16 (13 + 3 за снежный покров), профиль −3")
	hard_st.ksp_fresh = 80.0
	hard_st.ksp_profile = 65.0
	hard_st.weather = "clear"
	hard_st._outpost_decay_day()
	_check(absf(hard_st.ksp_fresh - 68.75) < 0.01 and absf(hard_st.ksp_profile - 61.25) < 0.01, "напряжённая: износ КСП ×1,25")
	easy_st.ksp_fresh = 80.0
	easy_st.ksp_profile = 65.0
	easy_st.weather = "clear"
	easy_st._outpost_decay_day()
	_check(absf(easy_st.ksp_fresh - 73.25) < 0.01 and absf(easy_st.ksp_profile - 62.75) < 0.01, "учебная: износ КСП ×0,75")

	# ================= 3. следы на КСП: свежесть и профиль
	st = _fresh(911)
	st.traces = []
	st.alerts = []
	st.ksp_fresh = 20.0
	st.ksp_profile = 50.0
	st._on_cross_ksp({"id": 1, "type": "lone", "pos": Vector2(11.2, MapData.KSP_Y)})
	_check(st.traces.is_empty(), "выветренная КСП (свежесть < 35) следов не сохраняет")
	st.ksp_fresh = 60.0
	st.ksp_profile = 50.0
	st._on_cross_ksp({"id": 1, "type": "lone", "pos": Vector2(11.2, MapData.KSP_Y)})
	_check(st.traces.size() == 1 and bool(st.traces[0].get("good_profile", false)) and str(st.traces[0].kind) == "ksp",
		"свежая КСП сохраняет след, профиль ≥ 45 — след чёткий")
	st.traces = []
	st.ksp_profile = 30.0
	st._on_cross_ksp({"id": 1, "type": "lone", "pos": Vector2(11.2, MapData.KSP_Y)})
	_check(st.traces.size() == 1 and not bool(st.traces[0].get("good_profile", true)), "при профиле < 45 след смазан")
	st.traces = []
	st.ksp_fresh = 60.0
	st._on_cross_ksp({"id": 1, "type": "car", "pos": Vector2(11.2, MapData.KSP_Y)})
	_check(st.traces.is_empty(), "автомобиль по-прежнему не оставляет следов на КСП")

	# ================= 4. донесение о следе: направление и дальность поиска
	st = _fresh(912)
	st.alerts = []
	st.weather = "clear"
	st.ksp_fresh = 80.0
	var vv: Dictionary = st._make_violator({"type": "lone", "sector": 2, "time": 0.0, "period": "day"})
	vv.id = 1
	vv.state = "moving"
	st.violators = [vv]
	var fp: Dictionary = {"id": 1, "label": "Пеший дозор №1", "type": "foot", "dog": false, "commander_id": 3, "member_ids": [10], "state": "route", "pos": Vector2(11.5, 5.5)}
	st._raise_trace_alert({"pos": Vector2(11.2, 4.0), "t": 0.0, "vid": 1, "kind": "ksp", "discovered": false, "good_profile": true}, fp, 85.0)
	var a1: Dictionary = st.alerts[st.alerts.size() - 1]
	_check(bool(a1.track_ok) and str(a1.text).contains("направление"), "чёткий след на КСП: направление ясно, поиск по следу дольше (85 мин ≤ 93,75)")
	st.alerts = []
	st._raise_trace_alert({"pos": Vector2(11.2, 4.0), "t": 0.0, "vid": 1, "kind": "ksp", "discovered": false, "good_profile": false}, fp, 85.0)
	var a2: Dictionary = st.alerts[st.alerts.size() - 1]
	_check(not bool(a2.track_ok) and str(a2.text).contains("смазан"), "смазанный след: направление неясно, поиск по следу короче (60 мин < 85)")
	a2.handled = true
	st._raise_trace_alert({"pos": Vector2(11.2, 4.0), "t": 0.0, "vid": 1, "kind": "ksp", "discovered": false, "good_profile": true}, fp, 80.0)
	_check(bool(st.alerts[st.alerts.size() - 1].track_ok), "по чёткому следу можно идти и спустя 80 минут")

	# ================= 5. техника: скорость, поломки, износ, ремонт
	st = _fresh(913)
	_check(is_equal_approx(st._tech_factor(45.0), 1.0) and is_equal_approx(st._tech_factor(39.0), 0.9) and is_equal_approx(st._tech_factor(19.0), 0.8),
		"скорость техники: < 40 — ×0,9, < 20 — ×0,8")
	st.boat_cond = 30.0
	_check(absf(st.boat_speed() - MapData.BOAT_SPEED * 0.9) < 0.001, "изношенная лодка идёт медленнее (×0,9)")
	st.boat_cond = 85.0
	st.uaz_cond = 5.0
	var md_bad: Dictionary = st.compute_plan_draft("mobile", [Vector2(15.2, 2.1), Vector2(16.3, 6.3), Vector2(18.2, 10.1)], 300.0, 300.0, -1)
	_check(_errs_contain(md_bad.errors, "неисправен"), "УАЗ с состоянием < 10 не выпускают: сначала ремонт")
	st.uaz_cond = 80.0
	var mr: Dictionary = st.save_plan(-1, "mobile", [Vector2(15.2, 2.1), Vector2(16.3, 6.3), Vector2(18.2, 10.1)], 300.0, 300.0, -1)
	_check(mr.errors.is_empty() and st.plans.size() == 1, "исправный УАЗ: мобильный дозор сформирован")
	var mp: Dictionary = st.plans[0]
	var posm: Vector2 = mp.points[0]
	st.uaz_cond = 80.0
	var sp_hi: float = st._plan_speed_at(mp, posm, "uaz")
	st.uaz_cond = 35.0
	var sp_mid: float = st._plan_speed_at(mp, posm, "uaz")
	st.uaz_cond = 15.0
	var sp_lo: float = st._plan_speed_at(mp, posm, "uaz")
	_check(absf(sp_mid / sp_hi - 0.9) < 0.01 and absf(sp_lo / sp_hi - 0.8) < 0.01, "скорость мобильного дозора падает с износом УАЗ (%.2f / %.2f)" % [sp_mid / sp_hi, sp_lo / sp_hi])

	# поломка УАЗ в начале смены
	var stm := _fresh(914)
	stm.save_plan(-1, "mobile", [Vector2(15.2, 2.1), Vector2(16.3, 6.3), Vector2(18.2, 10.1)], 300.0, 300.0, -1)
	var uaz_broke := false
	for i in range(80):
		var pm: Dictionary = stm.plans[0].duplicate(true)
		stm.uaz_cond = 12.0
		stm.uaz_used_today = false
		stm._begin_plan(pm)
		if bool(pm.get("no_uaz", false)):
			uaz_broke = true
			_check(stm.uaz_cond == 15.0 and stm._plan_ground_mode(pm) == "foot" and stm.uaz_used_today and pm.active and not pm.finished,
				"поломка УАЗ: состояние 15%%, дозор выходит пешком, день отмечен как использование техники")
			break
	_check(uaz_broke, "при износе УАЗ < 40 поломка в начале смены случается")

	# поломка лодки в начале смены
	var stb := _fresh(915)
	var br: Dictionary = stb.save_plan(-1, "boat", [Vector2(28.5, 6.0), Vector2(28.2, 11.0)], 900.0, 420.0, -1)
	_check(br.errors.is_empty(), "лодочный дозор сформирован для проверки поломки")
	var boat_broke := false
	for i in range(80):
		var pb: Dictionary = stb.plans[0].duplicate(true)
		stb.boat_cond = 12.0
		stb.boat_used_today = false
		stb.alerts = []
		stb.messages = []
		stb._begin_plan(pb)
		if bool(pb.finished):
			boat_broke = true
			_check(stb.boat_cond == 15.0 and not bool(pb.started) and stb.boat_used_today, "поломка лодки: состояние 15%%, дозор не выходит")
			break
	_check(boat_broke, "при износе лодки < 40 поломка в начале смены случается")

	# резерв выезжает на УАЗ только при состоянии >= 30
	st = _fresh(916)
	st.save_plan(-1, "reserve", [], 0.0, 0.0, -1)
	var rp: Dictionary = st.plans[0]
	st.uaz_cond = 35.0
	_check(st._plan_ground_mode(rp) == "uaz", "исправный УАЗ (≥ 30) — тревожная группа выезжает на машине")
	st.uaz_used_today = false
	st.uaz_cond = 25.0
	_check(st._plan_ground_mode(rp) == "foot", "изношенный УАЗ (< 30) — тревожная группа выходит пешком")

	# износ за сутки
	st = _fresh(917)
	_quiet_day(st)
	st.weather = "clear"
	st.uaz_cond = 80.0
	st.boat_cond = 85.0
	st.uaz_used_today = true
	_set_all_morale(st, 60.0)
	var wl: Array = st._outpost_after_day()
	_check(absf(st.uaz_cond - 76.0) < 0.01 and absf(st.boat_cond - 85.0) < 0.01 and wl.size() >= 1, "ясно: УАЗ изнашивается на 4%% за смену, лодка без выхода не изнашивается")
	_quiet_day(st)
	st.weather = "rain"
	st.boat_cond = 85.0
	st.boat_used_today = true
	_set_all_morale(st, 60.0)
	st._outpost_after_day()
	_check(absf(st.boat_cond - 78.0) < 0.01, "дождь: лодка изнашивается на 7% за смену (5 + 2)")
	_quiet_day(st)
	st.weather = "clear"
	st.uaz_cond = 80.0
	st.uaz_used_today = true
	_set_all_morale(st, 60.0)
	hard_st.uaz_cond = 80.0
	hard_st.boat_cond = 85.0
	_quiet_day(hard_st)
	hard_st.weather = "clear"
	hard_st.uaz_used_today = true
	_set_all_morale(hard_st, 60.0)
	hard_st._outpost_after_day()
	_check(absf(hard_st.uaz_cond - 75.0) < 0.01, "напряжённая: износ УАЗ ×1,25 (−5%%)")

	# ================= 6. мораль
	st = _fresh(918)
	_quiet_day(st)
	st.weather = "clear"
	st.order_failed = false
	st.daily_task = {"done": 0}
	st.day_stats.detained = 1
	_set_all_morale(st, 60.0)
	st._outpost_after_day()
	_check(absf(st.outpost_morale() - 65.0) < 0.01, "мораль: задержание +2 и выполненный приказ +3 (60 → 65)")
	_quiet_day(st)
	st.weather = "clear"
	st.day_stats.escaped = 1
	_set_all_morale(st, 60.0)
	st._outpost_after_day()
	_check(absf(st.outpost_morale() - 57.0) < 0.01, "мораль: прорыв −3 (60 → 57)")
	_quiet_day(st)
	st.weather = "clear"
	st.day_stats.wounded = 1
	st.day_stats.killed = 1
	_set_all_morale(st, 60.0)
	st._outpost_after_day()
	_check(absf(st.outpost_morale() - 48.0) < 0.01, "мораль: ранение −4 и гибель −8 (60 → 48)")
	_quiet_day(st)
	st.weather = "clear"
	for s in st.soldiers:
		s.fatigue = 70.0
	_set_all_morale(st, 60.0)
	st._outpost_after_day()
	_check(absf(st.outpost_morale() - 58.0) < 0.01, "мораль: тяжёлые сутки (средняя усталость > 65) −2")
	_quiet_day(st)
	st.weather = "rain"
	st.order_failed = true
	st.daily_task = {"done": 1}
	_set_all_morale(st, 60.0)
	st._outpost_after_day()
	_check(absf(st.outpost_morale() - 60.0) < 0.01, "мораль: задача дня +2 компенсирует непогоду −2")
	_quiet_day(st)
	st.weather = "clear"
	_set_all_morale(st, 60.0)
	st.plans = [{"id": 1, "started": true, "commander_id": 4, "member_ids": [12, 10]}]
	st._outpost_after_day()
	_check(absf(float(st.soldier(12).morale) - 60.0) < 0.01 and absf(float(st.soldier(4).morale) - 62.0) < 0.01 and absf(float(st.soldier(10).morale) - 62.0) < 0.01,
		"«душа компании» (id 12) поднимает мораль товарищам по наряду на +2, себе — нет")

	# ================= 7. черты характера и мораль в расчётах наряда
	st = _fresh(919)
	_set_all_morale(st, 60.0)
	st.modifiers = {}
	var base_mod: float = 0.92 + 0.16 * 0.6
	var p_sharp: Dictionary = {"id": 1, "commander_id": 2, "member_ids": [13], "dog": false, "type": "foot", "state": "route", "pos": Vector2(20.0, 10.0)}
	var p_grumb: Dictionary = {"id": 2, "commander_id": 4, "member_ids": [16], "dog": false, "type": "foot", "state": "route", "pos": Vector2(20.0, 10.0)}
	var p_brave: Dictionary = {"id": 3, "commander_id": 3, "member_ids": [13], "dog": false, "type": "foot", "state": "route", "pos": Vector2(20.0, 10.0)}
	var p_green: Dictionary = {"id": 4, "commander_id": 4, "member_ids": [10], "dog": false, "type": "foot", "state": "route", "pos": Vector2(20.0, 10.0)}
	_check(absf(st._plan_detect_mod(p_sharp) - base_mod * 1.06) < 0.001, "внимательный (id 2): обнаружение ×1,06")
	_check(absf(st._plan_detect_mod(p_grumb) - base_mod * 0.97) < 0.001, "брюзга (id 16): обнаружение ×0,97")
	_check(absf(st._plan_power_mod(p_brave) - base_mod * 1.10) < 0.001, "храбрый (id 3): боевая мощь ×1,10")
	_check(absf(st._plan_power_mod(p_green) - base_mod * 0.95) < 0.001, "зелёный (id 10): боевая мощь ×0,95")
	st.add_morale_soldier(16, -35.0)
	var base_low: float = 0.92 + 0.16 * st.outpost_morale() / 100.0
	_check(absf(st._plan_detect_mod(p_grumb) - base_low * 0.97 * 0.92) < 0.001 and absf(st._plan_power_mod(p_grumb) - base_low * 0.90) < 0.001,
		"уныние (мораль < 30): обнаружение ×0,92 и мощь ×0,90")
	st.add_morale_soldier(16, 35.0)
	st.modifiers = {"detect": 0.05, "power": -0.10}
	_check(absf(st._plan_detect_mod(p_sharp) - base_mod * 1.06 * 1.05) < 0.001 and absf(st._plan_power_mod(p_brave) - base_mod * 1.10 * 0.90) < 0.001,
		"модификаторы суток из событий применяются к обнаружению и мощи")
	st.modifiers = {}

	# собачник: +0.3 к радиусу поиска следов с собакой (при равной усталости)
	for fid in [4, 6, 10]:
		st.soldier(fid).fatigue = 10.0
	var p_dog: Dictionary = {"id": 5, "commander_id": 6, "member_ids": [10], "dog": true, "type": "foot", "state": "route", "pos": Vector2(20.0, 10.0)}
	var dog_r: float = st._trace_radius(p_dog)
	var p_dog2: Dictionary = {"id": 6, "commander_id": 4, "member_ids": [10], "dog": true, "type": "foot", "state": "route", "pos": Vector2(20.0, 10.0)}
	var dog_r2: float = st._trace_radius(p_dog2)
	var dog_ff: float = 1.0 - 0.25 * 10.0 / 100.0
	_check(absf((dog_r - dog_r2) - 0.3 * dog_ff) < 0.001, "собачник (id 6): радиус поиска следов с собакой +0,3 (%.3f против %.3f)" % [dog_r, dog_r2])

	# «зелёный» быстрее набирает опыт
	st = _fresh(920)
	st.plans = [{"id": 1, "started": true, "commander_id": 5, "member_ids": [10, 12]}]
	var e5: int = int(st.soldier(5).exp)
	var e10: int = int(st.soldier(10).exp)
	var e12: int = int(st.soldier(12).exp)
	st._award_experience()
	_check(int(st.soldier(5).exp) - e5 == 3 and int(st.soldier(10).exp) - e10 == 2 and int(st.soldier(12).exp) - e12 == 1,
		"опыт за смену: зелёный командир +3, зелёный боец +2, обычный боец +1")

	# ================= 8. работы на сутки
	st = _fresh(921)
	st.ksp_fresh = 40.0
	st.weather = "clear"
	var r1: Dictionary = st.assign_work("plow_ksp")
	_check(bool(r1.ok) and st.works_today.size() == 1, "работа «Вспахать КСП» назначена")
	var w1: Dictionary = st.works_today[0]
	_check(w1.worker_ids.size() == 3 and w1.worker_ids.has(23), "на КСП в первую очередь назначен сапёр (id 23), всего 3 человека")
	_check(st.is_soldier_busy(23, 100.0, 200.0) and str(st.soldier_busy_plan(23).label) == "Вспахать КСП" and str(st.soldier_busy_plan(23).type) == "work",
		"сапёр занят работой на КСП: is_soldier_busy и карточка занятости это видят")
	var busy_plan: Dictionary = st.save_plan(-1, "foot", [Vector2(11.5, 5.5), Vector2(14.5, 5.5)], 90.0, 120.0, 23)
	_check(_errs_contain(busy_plan.errors, "занят"), "нельзя поставить командира на наряд в часы его работы")
	var dup: Dictionary = st.can_assign_work("plow_ksp")
	_check(not bool(dup.ok) and str(dup.reason).contains("Уже"), "одну и ту же работу нельзя назначить дважды")
	var before_fat: float = float(st.soldier(23).fatigue)
	st.day_time = 200.0
	st._update_works()
	_check(bool(w1.started) and not bool(w1.done), "работа идёт в свои часы (06:30–10:30): в 09:20 ещё не завершена")
	st.day_time = 270.0
	st._update_works()
	_check(bool(w1.done) and absf(st.ksp_fresh - 79.2) < 0.02, "вспашка с сапёром даёт +39 к свежести КСП (40 → 79,2)")
	_check(absf(float(st.soldier(23).fatigue) - (before_fat + 4.0)) < 0.01, "участники работы получают +4 к усталости")
	_check(st.works_done_log.size() == 1 and str(st.works_done_log[0].text).contains("КСП вспахано"), "итог работы записан в разбор суток")

	st.works_today = []
	st.works_done_log = []
	st.day_time = 0.0
	st.ksp_profile = 20.0
	var r2: Dictionary = st.assign_work("profile_ksp")
	_check(bool(r2.ok) and st.works_today[0].worker_ids.size() == 2 and st.works_today[0].worker_ids.has(23), "на профилирование назначены 2 человека во главе с сапёром")
	st.day_time = 240.0
	st._update_works()
	_check(absf(st.ksp_profile - 62.0) < 0.02, "профилирование с сапёром: +42 (20 → 62)")

	# без сапёра и в дождь
	var sapper: Dictionary = st.soldier(23)
	st.soldiers.erase(sapper)
	st.works_today = []
	st.day_time = 0.0
	st.weather = "rain"
	st.ksp_fresh = 40.0
	var r3: Dictionary = st.assign_work("plow_ksp")
	_check(bool(r3.ok) and not (r3.workers as Array).has(23), "без сапёра бригада формируется из других бойцов")
	st.day_time = 300.0
	st._update_works()
	_check(absf(st.ksp_fresh - 54.0) < 0.02, "дождь без сапёра: вспашка даёт только +14 (40 → 54)")
	st.works_today = []
	st.weather = "storm"
	st.day_time = 0.0
	_check(not bool(st.can_assign_work("plow_ksp").ok) and not bool(st.can_assign_work("profile_ksp").ok), "в грозу и метель на КСП не работают")
	st.soldiers.append(sapper)
	st.weather = "clear"

	# рубеж прикрытия
	st.works_today = []
	st.day_time = 0.0
	st.line_ready = 20.0
	var rl: Dictionary = st.assign_work("upgrade_line")
	_check(bool(rl.ok) and st.works_today[0].worker_ids.size() == 3 and st.works_today[0].worker_ids.has(23), "на оборудование рубежа назначены 3 человека, включая сапёра")
	st.day_time = 400.0
	st._update_works()
	_check(absf(st.line_ready - 48.0) < 0.01, "рубеж прикрытия с сапёром: +28 (20 → 48)")

	# ремонт УАЗ и лодки, запчасти
	st.works_today = []
	st.day_time = 0.0
	st.uaz_cond = 30.0
	st.parts = 2
	var rr: Dictionary = st.assign_work("repair_uaz")
	_check(bool(rr.ok) and st.works_today[0].worker_ids.has(7) and st.works_today[0].worker_ids.size() == 2, "ремонт УАЗ: в бригаде водитель (id 7) и боец")
	st.day_time = 370.0
	st._update_works()
	_check(absf(st.uaz_cond - 65.0) < 0.01 and st.parts == 1, "ремонт УАЗ с запчастью: +35 и −1 запчасть (30 → 65, осталось 1)")
	st.works_today = []
	st.day_time = 0.0
	st.uaz_cond = 30.0
	st.parts = 0
	var rr0: Dictionary = st.assign_work("repair_uaz")
	st.day_time = 370.0
	st._update_works()
	_check(bool(rr0.ok) and absf(st.uaz_cond - 45.0) < 0.01 and st.parts == 0, "ремонт УАЗ без запчасти: только +15 подручными средствами (30 → 45)")
	st.works_today = []
	st.day_time = 0.0
	st.boat_cond = 40.0
	st.parts = 1
	var rb: Dictionary = st.assign_work("repair_boat")
	_check(bool(rb.ok) and st.works_today[0].worker_ids.has(8), "ремонт лодки: в бригаде моторист (id 8)")
	st.day_time = 370.0
	st._update_works()
	_check(absf(st.boat_cond - 75.0) < 0.01 and st.parts == 0, "ремонт лодки с запчастью: +35 и −1 запчасть (40 → 75)")

	# политинформация и боевой листок
	st.works_today = []
	st.works_done_log = []
	st.day_time = 0.0
	st.weather = "clear"
	_set_all_morale(st, 60.0)
	var rpol: Dictionary = st.assign_work("political")
	var pol_ok: bool = bool(rpol.ok) and st.works_today[0].worker_ids.size() == 1 and bool(st.soldier(int(st.works_today[0].worker_ids[0])).commander)
	_check(pol_ok, "политинформацию проводит один свободный командир")
	var pol_gain: float = 10.0 if st._is_officer(st.soldier(int(st.works_today[0].worker_ids[0]))) else 8.0
	st.day_time = 1145.0
	st._update_works()
	_check(absf(float(st.soldier(10).morale) - (60.0 + pol_gain)) < 0.01, "политинформация поднимает мораль всем на %d" % int(pol_gain))
	_check(absf(float(st.soldier(16).morale) - (60.0 + pol_gain + 4.0)) < 0.01, "брюзге (id 16) политинформация добавляет ещё +4")
	st.works_today = []
	st.day_time = 0.0
	st.last_day_detained = 0
	_set_all_morale(st, 60.0)
	var rlf: Dictionary = st.assign_work("leaflet")
	var lf_ok: bool = bool(rlf.ok) and not bool(st.soldier(int(st.works_today[0].worker_ids[0])).commander)
	_check(lf_ok, "боевой листок выпускает боец, а не командир")
	st.day_time = 1170.0
	st._update_works()
	_check(absf(float(st.soldier(4).morale) - 65.0) < 0.01, "боевой листок без вчерашних задержаний: мораль +5")
	st.works_today = []
	st.day_time = 0.0
	st.last_day_detained = 1
	_set_all_morale(st, 60.0)
	st.assign_work("leaflet")
	st.day_time = 1170.0
	st._update_works()
	_check(absf(float(st.soldier(4).morale) - 69.0) < 0.01, "боевой листок после вчерашних задержаний: мораль +9")

	# ================= 9. рубеж прикрытия в деле
	st = _fresh(922)
	st.weather = "clear"
	_set_all_morale(st, 60.0)
	var vv2: Dictionary = st._make_violator({"type": "lone", "sector": 3, "time": 0.0, "period": "day"})
	vv2.id = 1
	vv2.state = "moving"
	vv2.pos = Vector2(10.5, 10.5)
	st.violators = [vv2]
	var p_near: Dictionary = {"id": 1, "label": "Тест", "type": "secret", "state": "post", "pos": MapData.OUTPOST, "commander_id": 4, "member_ids": [13, 14], "dog": false, "target_vid": -1}
	var p_far: Dictionary = {"id": 2, "label": "Тест", "type": "secret", "state": "post", "pos": Vector2(24.5, 15.5), "commander_id": 4, "member_ids": [13, 14], "dog": false, "target_vid": -1}
	st.line_ready = 0.0
	var rn0: float = st._detect_radius(p_near, vv2)
	var rf0: float = st._detect_radius(p_far, vv2)
	st.line_ready = 50.0
	var rn1: float = st._detect_radius(p_near, vv2)
	var rf1: float = st._detect_radius(p_far, vv2)
	_check(absf((rn1 - rn0) - 0.5 * float(GameData.VIOLATORS["lone"].stealth)) < 0.01, "рубеж 50%% у заставы добавляет +0,5 к радиусу обнаружения с учётом скрытности (%.3f → %.3f)" % [rn0, rn1])
	_check(absf(rf1 - rf0) < 0.0001, "вдали от заставы рубеж обнаружение не усиливает")

	# отражение вооружённой группы от узла связи
	st = _fresh(923)
	st.line_ready = 100.0
	st.weather = "clear"
	st.rating = 50.0
	st.alerts = []
	st.day_stats = st._empty_stats()
	var va: Dictionary = st._make_violator({"type": "armed", "sector": 2, "time": 0.0, "period": "night"})
	va.id = 1
	va.sector = 2
	va.state = "moving"
	st.violators = [va]
	st._on_path_finished(va)
	_check(str(va.result) == "escaped" and str(va.result_text).contains("Рубеж прикрытия") and st.day_stats.escaped == 1 and int(va.points) == -6 and absf(st.rating - 44.0) < 0.01,
		"рубеж 100%%: вооружённая группа отброшена от узла связи, штраф −6 вместо диверсии")
	_check(st.alerts.size() == 1 and str(st.alerts[0].title) == "РУБЕЖ ПРИКРЫТИЯ" and st.alerts[0].kind == "escape", "об отражении группы доложено тревогой «РУБЕЖ ПРИКРЫТИЯ»")
	st = _fresh(923)
	st.line_ready = 20.0
	st.weather = "clear"
	st.rating = 50.0
	st.alerts = []
	st.day_stats = st._empty_stats()
	va = st._make_violator({"type": "armed", "sector": 2, "time": 0.0, "period": "night"})
	va.id = 1
	va.sector = 2
	va.state = "moving"
	st.violators = [va]
	st._on_path_finished(va)
	_check(str(va.result_text).contains("диверсия") and int(va.points) < -6, "без рубежа (20%%) вооружённая группа совершает диверсию со штрафом %d" % int(va.points))
	st = _fresh(923)
	st.line_ready = 55.0
	st.alerts = []
	st.day_stats = st._empty_stats()
	va = st._make_violator({"type": "armed", "sector": 2, "time": 0.0, "period": "night"})
	va.id = 1
	va.sector = 2
	va.state = "moving"
	st.violators = [va]
	st._on_path_finished(va)
	_check(str(va.result) != "", "при рубеже 55%% исход детерминирован для данного зерна")

	# бой с вооружённой группой near outpost: рубеж заметно повышает шансы
	st = _fresh(924)
	var w0: float = _win_rate(st, 0.0, 240)
	var w100: float = _win_rate(st, 100.0, 240)
	_check(w100 > w0 + 0.08, "рубеж 100%% у заставы повышает долю побед над вооружённой группой (%.2f → %.2f)" % [w0, w100])

	# ================= 10. медали за хозяйство и мораль
	st = _fresh(925)
	st.stats = st._empty_stats()
	st.rating = 50.0
	_check(not st.campaign_medals().has("caretaker") and not st.campaign_medals().has("soul_of_outpost"), "в начале кампании медали «Рачительный хозяин» и «Душа заставы» не даются")
	st.ksp_fresh = 70.0
	st.uaz_cond = 72.0
	st.boat_cond = 71.0
	st.line_ready = 75.0
	_set_all_morale(st, 80.0)
	var meds: Array = st.campaign_medals()
	_check(meds.has("caretaker") and meds.has("soul_of_outpost"), "КСП/техника/рубеж ≥ 70 и средняя мораль ≥ 80 дают обе новые медали")

	# ================= 11. события с выбором: структура
	if not GameData.WAVE5_ENABLED:
		# сборка v1.6 «Забота о заставе»: волна 5 отключена, проверяем только хозяйство
		print("OUTPOST CHECK: pass=%d fail=%d (волна 5 отключена)" % [_pass, _fail])
		quit(1 if _fail > 0 else 0)
		return
	var morning_n: int = 0
	var midday_n: int = 0
	var struct_ok := true
	var ops_ok := true
	var supported: Array = ["points", "morale_all", "absent_commander", "commander_morale", "block_random", "ksp_profile", "ksp_fresh", "uaz_cond", "boat_cond", "line_ready", "parts", "flag", "clear_flag", "chain", "intel_reliable_next", "temp_soldier", "stat", "redirect_plan"]
	for eid in GameData.CHOICE_EVENTS.keys():
		var ed: Dictionary = GameData.CHOICE_EVENTS[eid]
		if str(ed.get("phase", "")) == "morning":
			morning_n += 1
		elif str(ed.get("phase", "")) == "midday":
			midday_n += 1
		else:
			struct_ok = false
		if str(ed.get("title", "")) == "" or str(ed.get("text", "")).length() < 30:
			struct_ok = false
		var opts: Array = ed.get("options", [])
		if opts.is_empty():
			struct_ok = false
		for o in opts:
			if str(o.get("label", "")) == "" or str(o.get("hint", "")) == "":
				struct_ok = false
			for op in o.get("ops", []):
				if not supported.has(str(op.get("op", ""))):
					ops_ok = false
				if str(op.get("op", "")) == "chain" and not GameData.CHOICE_EVENTS.has(str(op.get("id", ""))):
					ops_ok = false
	_check(struct_ok, "у каждого события есть фаза, заголовок, текст, варианты с подсказками")
	_check(ops_ok, "все операции вариантов поддерживаются движком, цепочки ведут на существующие события")
	_check(morning_n >= 8, "утренних событий не меньше 8 (включая цепочки и разбор): %d" % morning_n)
	_check(midday_n >= 5, "дневных событий не меньше 5: %d" % midday_n)
	var chains: Array = ["neighbors_thanks", "shepherd_warning", "courier_tip"]
	var chains_ok: Array = []
	for cid in ["spare_parts_offer", "kolkhoz_help", "detained_talks"]:
		for o in GameData.CHOICE_EVENTS[cid].options:
			for op in o.ops:
				if str(op.get("op", "")) == "chain":
					chains_ok.append(str(op.get("id", "")))
	var chains_all := true
	for cid2 in chains:
		if not chains_ok.has(cid2):
			chains_all = false
	_check(chains_all and chains_ok.size() == 3 and GameData.CHOICE_EVENTS.has("razbor"), "три цепочки («Долг соседей», «Осведомитель», «Колхоз») и вынужденный разбор на месте")

	# ================= 12. операции событий
	# «Помощь колхозу»: занимает бойцов, даёт оценку и флаг
	st = _fresh(930)
	st.day = 3
	st.rating = 50.0
	st.day_stats = st._empty_stats()
	var ev: Dictionary = st._make_event("kolkhoz_help")
	var ok_ev: bool = not ev.is_empty() and str(ev.title) == "ПРОСЬБА КОЛХОЗА" and ev.target == -1
	_check(ok_ev, "событие «Просьба колхоза» создаётся движком")
	st.resolve_event_choice(ev, ev.options[0])
	var abs_ok := false
	for w in st.works_today:
		if str(w.get("kind", "")) == "_absent" and str(w.get("label", "")) == "Помощь колхозу" and (w.worker_ids as Array).size() == 2:
			abs_ok = st.is_soldier_busy(int(w.worker_ids[0]), 300.0, 400.0) and st.is_soldier_busy(int(w.worker_ids[1]), 300.0, 400.0)
	_check(abs_ok, "«Дать двух бойцов»: двое свободных бойцов заняты помощью колхозу до 16:00")
	_check(is_equal_approx(st.rating, 54.0) and bool(st.event_flags.get("helped_kolkhoz", false)), "«Дать двух бойцов»: +4 к оценке и флаг helped_kolkhoz")
	_check(st.scheduled_events.size() == 1 and str(st.scheduled_events[0].id) == "shepherd_warning" and int(st.scheduled_events[0].day) == 4, "цепочка «Колхоз»: пастух предупредит на следующий день")
	_check(st.pending_event.is_empty() and st.chronicle.size() == 1 and str(st.last_choice_text).contains("ПРОСЬБА КОЛХОЗА"), "выбор записан в хронику и снял утреннее донесение")
	st.day = 4
	st.setup_day()
	_check(str(st.pending_event.get("id", "")) == "shepherd_warning" and st.pending_event.get("phase", "") == "morning", "запланированная цепочка приходит утром и имеет приоритет над случайным событием")
	var before_rating: float = st.rating
	var det0: int = int(st.day_stats.detained)
	var ev_sw: Dictionary = st.pending_event
	st.resolve_event_choice(ev_sw, ev_sw.options[0])
	_check(absf(st.rating - (before_rating + 5.0)) < 0.01 and int(st.day_stats.detained) == det0 + 1 and int(st.day_stats.contraband_rub) == 2500,
		"«Устроить засаду у реки»: +5 к оценке, задержан курьер, 2500 руб. контрабанды")

	# отказ колхозу
	st = _fresh(931)
	st.day = 3
	st.rating = 50.0
	ev = st._make_event("kolkhoz_help")
	st.resolve_event_choice(ev, ev.options[2])
	_check(is_equal_approx(st.rating, 48.0) and st.works_today.is_empty() and st.scheduled_events.is_empty(), "отказ колхозу: −2 к оценке, без последствий и цепочек")

	# рапорт об увольнении
	st = _fresh(932)
	st.day = 3
	st.rating = 50.0
	_set_all_morale(st, 60.0)
	ev = st._make_event("sergeant_leave")
	var tid: int = int(ev.target)
	_check(tid >= 0 and bool(st.soldier(tid).commander) and str(ev.text).contains(str(st.soldier(tid).surname)), "рапорт об увольнении подаёт конкретный сержант (id %d)" % tid)
	var others0: float = float(st.soldier(10).morale)
	st.resolve_event_choice(ev, ev.options[0])
	_check(str(st.soldier(tid).status) == "away" and absf(float(st.soldier(tid).morale) - 76.0) < 0.01 and absf(float(st.soldier(10).morale) - (others0 + 4.0)) < 0.01 and bool(st.event_flags.get("leave_given", false)),
		"«Отпустить на сутки»: командир отсутствует, его мораль +12 (и +4 всем), остальным +4")
	_check(_errs_contain(st.compute_plan_draft("foot", [Vector2(11.5, 5.5), Vector2(14.5, 5.5)], 300.0, 120.0, tid).errors, "ранен или отсутствует"), "уволенный командир не может возглавить наряд")
	st.day = 4
	st._refresh_away_and_temps()
	_check(str(st.soldier(tid).status) == "ok", "на следующий день командир возвращается в строй")
	st = _fresh(932)
	st.day = 3
	_set_all_morale(st, 60.0)
	ev = st._make_event("sergeant_leave")
	tid = int(ev.target)
	st.resolve_event_choice(ev, ev.options[1])
	_check(absf(float(st.soldier(tid).morale) - 47.0) < 0.01 and str(st.soldier(tid).status) == "ok" and absf(float(st.soldier(10).morale) - 57.0) < 0.01,
		"«Отказать»: командир на месте, его мораль −10 (и −3 всем), остальным −3")

	# внезапная проверка и пастух
	st = _fresh(933)
	st.day = 5
	st.rating = 50.0
	ev = st._make_event("drill")
	st.resolve_event_choice(ev, ev.options[0])
	var block2: bool = false
	for w in st.works_today:
		if str(w.get("label", "")) == "Проверка боеготовности" and (w.worker_ids as Array).size() == 2 and is_equal_approx(float(w.start), 60.0) and is_equal_approx(float(w.end), 180.0):
			block2 = true
	_check(block2 and is_equal_approx(st.rating, 54.0), "«Принять проверку»: двое бойцов заняты 07:00–09:00, +4 к оценке")
	st = _fresh(934)
	st.day = 3
	st.rating = 50.0
	st.ksp_profile = 70.0
	ev = st._make_event("shepherd")
	st.resolve_event_choice(ev, ev.options[1])
	_check(absf(st.ksp_profile - 60.0) < 0.01 and is_equal_approx(st.rating, 50.0), "«Не отвлекать людей» (пастух): профиль КСП −10")
	st = _fresh(935)
	st.day = 3
	st.rating = 50.0
	ev = st._make_event("shepherd")
	st.resolve_event_choice(ev, ev.options[0])
	_check(is_equal_approx(st.rating, 52.0) and st.works_today.size() == 1 and (st.works_today[0].worker_ids as Array).size() == 1, "«Выслать наряд» к пастуху: −1 боец на час, +2 к оценке")

	# запчасти соседям и «Долг соседей»
	st = _fresh(936)
	st.day = 4
	st.rating = 50.0
	st.parts = 2
	ev = st._make_event("spare_parts_offer")
	st.resolve_event_choice(ev, ev.options[0])
	_check(st.parts == 1 and bool(st.event_flags.get("helped_neighbors", false)) and st.scheduled_events.size() == 1 and int(st.scheduled_events[0].day) == 6 and str(st.scheduled_events[0].id) == "neighbors_thanks",
		"«Поделиться запчастью»: −1 запчасть, через 2 дня соседи вернут долг")
	_check(st._morning_event_ok("spare_parts_offer") == false and st._morning_event_ok("trainee") == true, "повторно занять запчасти и стажёра нельзя, остальные события доступны")
	st.day = 6
	st.setup_day()
	var ev_nt: Dictionary = st.pending_event
	_check(str(ev_nt.get("id", "")) == "neighbors_thanks", "через 2 дня приходит событие «Соседи вернули долг»")
	if str(ev_nt.get("id", "")) == "neighbors_thanks":
		var r_nt: float = st.rating
		st.resolve_event_choice(ev_nt, ev_nt.options[0])
		_check(st.parts == 3 and absf(st.rating - (r_nt + 3.0)) < 0.01 and bool(st.event_flags.get("neighbors_paid", false)), "«Принять»: +2 запчасти, +3 к оценке, флаг neighbors_paid")

	# стажёр
	st = _fresh(937)
	st.day = 4
	st.rating = 50.0
	ev = st._make_event("trainee")
	st.resolve_event_choice(ev, ev.options[0])
	var tr_s: Dictionary = st.soldier(24)
	_check(st.soldiers.size() == 23 and not tr_s.is_empty() and str(tr_s.surname) == "Соколов" and str(tr_s.trait) == "green" and int(tr_s.get("temp_until", 0)) == 6 and bool(st.event_flags.get("had_trainee", false)),
		"«Взять на стажировку»: в составе 23 человека, стажёр Соколов (зелёный) до дня 6")
	_check(not st._morning_event_ok("trainee"), "стажёр из учебки приходит только один раз")
	st.day = 7
	st._refresh_away_and_temps()
	_check(st.soldiers.size() == 22 and st.soldier(24).is_empty(), "после окончания стажировки стажёр убывает")

	# осведомитель и курьер
	st = _fresh(938)
	st.day = 5
	st.rating = 50.0
	ev = st._make_event("detained_talks")
	_check(str(ev.get("phase", "")) == "midday", "«Задержанный готов говорить» — дневное событие")
	st.resolve_event_choice(ev, ev.options[0])
	_check(absf(st.rating - 49.0) < 0.01 and bool(st.event_flags.get("informant", false)) and bool(st.event_flags.get("next_intel_reliable", false)) and st.scheduled_events.size() == 1 and str(st.scheduled_events[0].id) == "courier_tip",
		"«Пообещать послабление»: −1 к оценке, флаги осведомителя, точная разведка и наводка на курьера")
	st.day = 6
	st.setup_day()
	_check(st.intel_boost and not bool(st.event_flags.get("next_intel_reliable", false)), "на следующий день разведка достоверна, флаг израсходован")
	var ev_ct: Dictionary = st.pending_event
	_check(str(ev_ct.get("id", "")) == "courier_tip", "осведомитель сдержал слово: событие «Курьер в условленном месте»")
	if str(ev_ct.get("id", "")) == "courier_tip":
		var r_ct: float = st.rating
		st.resolve_event_choice(ev_ct, ev_ct.options[0])
		_check(absf(st.rating - (r_ct + 6.0)) < 0.01 and int(st.day_stats.detained) == 1 and int(st.day_stats.contraband_rub) == 3000, "«Взять с поличным»: +6 к оценке, задержан курьер, 3000 руб.")
	st = _fresh(939)
	st.day = 5
	st.rating = 50.0
	st.day_stats = st._empty_stats()
	ev = st._make_event("detained_talks")
	st.resolve_event_choice(ev, ev.options[1])
	_check(is_equal_approx(st.rating, 52.0) and st.day_stats.detained == 0 and not st.event_flags.has("informant"), "«Сдать по инструкции»: +2 к оценке, без сделок")

	# ================= 13. вынужденный «Разбор в отряде»
	st = _fresh(940)
	_quiet_day(st)
	st.weather = "clear"
	st.works_done_log = []
	_set_all_morale(st, 40.0)
	st.force_razbor = false
	var rl1: Array = st._outpost_after_day()
	_check(st.force_razbor and st.outpost_morale() < 45.0, "низкая мораль без воспитательной работы включает вынужденный разбор")
	var has_note := false
	for ln in rl1:
		if str(ln).contains("разбора"):
			has_note = true
	_check(has_note, "о грядущем разборе сказано в итогах суток")
	_set_all_morale(st, 40.0)
	st.force_razbor = false
	st.works_done_log = [{"kind": "political", "text": "Политинформация"}]
	st._outpost_after_day()
	_check(not st.force_razbor, "если воспитательная работа была, разбор не назначается")
	_set_all_morale(st, 55.0)
	st.force_razbor = false
	st.works_done_log = []
	st._outpost_after_day()
	_check(not st.force_razbor, "при нормальной морали разбор не назначается")
	_set_all_morale(st, 40.0)
	st.force_razbor = false
	st.works_done_log = []
	st._outpost_after_day()
	st.day = 5
	st.rating = 50.0
	st.setup_day()
	_check(str(st.pending_event.get("id", "")) == "razbor", "утром приходит вынужденное событие «Разбор в отряде»")
	var ev_rb: Dictionary = st.pending_event
	if str(ev_rb.get("id", "")) == "razbor":
		st.resolve_event_choice(ev_rb, ev_rb.options[1])
		_check(absf(st.rating - 52.0) < 0.01 and st.outpost_morale() < 40.0, "«Наказать зачинщиков»: +2 к оценке, мораль −3")

	# ================= 14. дневные события в ходе суток
	st = _fresh(941)
	st.start_day()
	st.rating = 50.0
	st.day_time = 600.0
	st.alerts = []
	st.day_stats = st._empty_stats()
	st.midday_plan = "civilian_ksp"
	st.choice_time = 600.0
	st.pause_pending = false
	st._check_events()
	_check(st.choice_pending and not st.pending_choice.is_empty() and str(st.pending_choice.id) == "civilian_ksp" and st.pause_pending and st.midday_plan == "",
		"в назначенное время срабатывает дневное событие и ставит игру на паузу")
	_check(absf(float(st._plan_detect_mod({"commander_id": 4, "member_ids": [13, 14]})) - (0.92 + 0.16 * st.outpost_morale() / 100.0)) < 0.001, "множитель обнаружения наряда считается от средней морали заставы")
	st.resolve_pending_choice_ai()
	_check(not st.choice_pending and st.pending_choice.is_empty() and absf(st.rating - 52.0) < 0.01, "выбор в дневном событии применён, событие снято (+2 к оценке)")
	# тревога важнее дневного события
	st.day_time = 700.0
	st.midday_plan = "light_on_river"
	st.choice_time = 700.0
	st.alerts.append({"id": 99, "kind": "sensor", "handled": false, "resolved": false, "pos": Vector2(10.0, 4.0)})
	st._check_events()
	_check(not st.choice_pending and st.midday_plan == "light_on_river" and str(st.pending_choice.get("id", "")) != "light_on_river", "пока есть необработанная тревога, дневное событие ждёт")
	st.alerts.clear()
	st._check_events()
	_check(st.choice_pending and str(st.pending_choice.get("id", "")) == "light_on_river", "после снятия тревоги дневное событие срабатывает")

	# перенаправление ближайшего наряда
	st = _fresh(942)
	st.start_day()
	st.rating = 50.0
	st.alerts = []
	st.day_stats = st._empty_stats()
	st.save_plan(-1, "foot", [Vector2(20.5, 10.5), Vector2(22.5, 10.5)], 120.0, 240.0, 4)
	var p_red: Dictionary = st.plans[0]
	p_red.active = true
	p_red.started = true
	p_red.finished = false
	p_red.state = "route"
	p_red.pos = Vector2(20.5, 10.5)
	ev = st._make_event("light_on_river")
	st.resolve_event_choice(ev, ev.options[0])
	_check(is_equal_approx(st.rating, 51.0) and str(p_red.state) == "manual" and (p_red.manual_target as Vector2).distance_to(MapData.snap_cell(Vector2(26.5, 9.5))) < 0.01,
		"«Послать наряд к реке»: ближайший наряд получает приказ выдвинуться к берегу, +1 к оценке")

	# ================= 15. реакции мира
	# нарушители меняют сектор после вчерашних задержаний
	st = _fresh(943)
	st.last_day_detained = 1
	st.last_detained_sector = 2
	var hit2: int = 0
	var all_valid: bool = true
	for i in range(400):
		var sec: int = st._pick_violator_sector("contraband")
		if sec == 2:
			hit2 += 1
		if sec < 1 or sec > 4:
			all_valid = false
	_check(all_valid and hit2 < 60, "после задержания в секторе №2 контрабандисты заметно реже идут в тот же сектор (%d из 400 против ~100 без реакции)" % hit2)
	st.last_day_detained = 0
	var seen2: bool = false
	for i in range(120):
		if st._pick_violator_sector("drugs") == 2:
			seen2 = true
	_check(seen2, "без вчерашних задержаний сектор №2 снова возможен")
	_check(st._pick_violator_sector("poachers") == 4, "браконьеры всегда идут на реку (сектор №4)")

	# случайные события и дневные планы за 24 суток
	st = _fresh(944)
	var seen_morning := {}
	var midday_seen := 0
	var morning_ok := true
	var midday_ok := true
	for cyc in range(2):
		for d in range(2, 14):
			st.day = d
			st.setup_day()
			if not st.pending_event.is_empty():
				var pid_ev: String = str(st.pending_event.get("id", ""))
				if not GameData.CHOICE_EVENTS.has(pid_ev) or str(GameData.CHOICE_EVENTS[pid_ev].get("phase", "")) != "morning":
					morning_ok = false
				if not ["neighbors_thanks", "shepherd_warning", "courier_tip", "razbor"].has(pid_ev):
					seen_morning[pid_ev] = true
			if st.midday_plan != "":
				midday_seen += 1
				if not GameData.MIDDAY_EVENT_ORDER.has(st.midday_plan) or st.choice_time < 600.0 or st.choice_time > 930.0:
					midday_ok = false
	_check(morning_ok and seen_morning.size() >= 4, "за 24 суток выпадают разные утренние события (%d видов), все — из таблицы" % seen_morning.size())
	_check(midday_seen >= 1 and midday_ok, "дневные события планируются на 10:00–15:30 (%d суток)" % midday_seen)
	var mid_events := 0
	for eid in GameData.CHOICE_EVENTS.keys():
		if str(GameData.CHOICE_EVENTS[eid].get("phase", "")) == "midday":
			mid_events += 1
	_check(mid_events == 5, "в таблице ровно 5 дневных событий (включая разговор с задержанным)")

	# ================= 16. сохранение и загрузка новых полей
	st = _fresh(950)
	st.day = 4
	st.ksp_fresh = 55.5
	st.ksp_profile = 44.5
	st.uaz_cond = 61.0
	st.boat_cond = 72.0
	st.line_ready = 36.0
	st.parts = 1
	st.rating = 53.0
	st.day_stats = st._empty_stats()
	st.assign_work("plow_ksp")
	st.modifiers = {"detect": 0.05, "power": -0.05}
	st.event_flags = {"informant": true}
	st.scheduled_events = [{"day": 6, "id": "courier_tip"}]
	st.pending_event = st._make_event("drill")
	st.chronicle = ["День 3: ТЕСТ → Выбор"]
	st.last_detained_sector = 3
	st.last_day_detained = 1
	var saved: bool = st.save_game("slot3")
	var ld := GameState.new(MapData.new(1985))
	var loaded: bool = ld.load_game("slot3")
	_check(saved and loaded, "сохранение и загрузка состояния волны 4–5")
	_check(absf(ld.ksp_fresh - 55.5) < 0.01 and absf(ld.ksp_profile - 44.5) < 0.01 and absf(ld.uaz_cond - 61.0) < 0.01 and absf(ld.boat_cond - 72.0) < 0.01 and absf(ld.line_ready - 36.0) < 0.01 and ld.parts == 1,
		"КСП, техника, рубеж и запчасти восстановлены")
	_check(ld.works_today.size() == 1 and str(ld.works_today[0].kind) == "plow_ksp" and (ld.works_today[0].worker_ids as Array).has(23), "назначенные работы и их исполнители восстановлены")
	_check(str(ld.pending_event.get("id", "")) == "drill" and bool(ld.event_flags.get("informant", false)) and ld.scheduled_events.size() == 1 and ld.chronicle.size() == 1,
		"отложенное событие, флаги, цепочки и хроника восстановлены")
	_check(is_equal_approx(float(ld.modifiers.get("detect", 0.0)), 0.05) and is_equal_approx(float(ld.modifiers.get("power", 0.0)), -0.05) and ld.last_detained_sector == 3,
		"модификаторы суток и память о секторе задержания восстановлены")
	var tr_ld: Dictionary = ld.soldier(23)
	_check(absf(float(tr_ld.get("morale", 0.0)) - float(st.soldier(23).morale)) < 0.01 and absf(float(ld.soldier(16).get("morale", 0.0)) - float(st.soldier(16).morale)) < 0.01,
		"мораль бойцов (включая сапёра) после загрузки совпадает")
	# дневной выбор в ходе суток
	ld.start_day()
	ld.rating = 50.0
	ld.day_stats = ld._empty_stats()
	ld.pending_event = {}
	ld.choice_pending = true
	ld.pending_choice = ld._make_event("light_on_river")
	ld.midday_plan = ""
	ld.pause_pending = false
	ld.save_game("slot3")
	var ld2 := GameState.new(MapData.new(1985))
	ld2.load_game("slot3")
	_check(ld2.mode == "execution" and ld2.choice_pending and str(ld2.pending_choice.get("id", "")) == "light_on_river", "неразрешённое дневное событие сохраняется в ходе суток")
	cleaner.delete_save("slot3")

	print("OUTPOST CHECK: pass=%d fail=%d" % [_pass, _fail])
	quit(1 if _fail > 0 else 0)
