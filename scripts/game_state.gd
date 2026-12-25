class_name GameState
extends RefCounted
## Состояние кампании и вся логика игры «Застава-85».
## Режимы: intro -> planning -> execution -> debrief -> ... -> end

const DAY_LEN := 1440.0          # сутки от 06:00 до 06:00, в игровых минутах
const NIGHT_START := 840.0       # 20:00
const ROUTE_POINT_MAX := 6

const DAY_COUNTS := [1, 2, 2, 2, 3, 3, 3, 3, 3, 4, 4, 4]
const SAVE_VERSION := 3
const SAVE_DIR := "user://saves"
const SAVE_SLOTS := ["auto", "slot1", "slot2", "slot3"]

var map: MapData
var rng := RandomNumberGenerator.new()

var mode: String = "intro"
var speed: int = 0
var day: int = 1
var rating: float = 50.0
var difficulty: String = "normal"
var daily_task: Dictionary = {}     # задача дня: {"id", "text", "bonus", "done", ...}
# --- хозяйство заставы (волна 4)
var ksp_fresh: float = 80.0        # свежесть вспашки КСП 0..100
var ksp_profile: float = 65.0      # качество профилирования КСП 0..100
var uaz_cond: float = 80.0
var boat_cond: float = 85.0
var line_ready: float = 20.0       # готовность рубежа прикрытия 0..100
var parts: int = 2                 # запчасти
var works_today: Array = []        # [{kind, worker_ids, start, end, started, done}]
var works_done_log: Array = []     # [{kind, text}] — для разбора суток
var uaz_used_today: bool = false
var boat_used_today: bool = false
var last_day_detained: int = 0
# --- события с выбором (волна 5)
var modifiers: Dictionary = {}     # модификаторы на сутки: {"detect": ±, "power": ±}
var event_flags: Dictionary = {}
var pending_event: Dictionary = {}     # утреннее событие, ждущее выбора в планировании
var pending_choice: Dictionary = {}    # дневное событие, ждущее выбора в ходе суток
var choice_pending: bool = false
var midday_plan: String = ""           # запланированное дневное событие на сутки
var choice_time: float = 0.0           # когда оно может сработать
var last_detained_sector: int = 0      # сектор последнего задержания (нарушители меняют тактику)
var force_razbor: bool = false         # на следующее утро — вынужденный «Разбор в отряде»
var scheduled_events: Array = []       # [{day, id}] — отложенные события цепочек
var chronicle: Array = []              # записи о решениях для истории
var last_choice_text: String = ""      # текст последнего выбора (для разбора)
var day_time: float = 0.0
var weather: String = "clear"
var priority_sector: int = 2
var order_text: String = ""
var hint_text: String = ""
var hint_reliable: bool = true
var hint_sector: int = 2
var hint_period: String = "day"
var hint_type: String = "contraband"

var soldiers: Array = []
var plans: Array = []
var next_plan_id: int = 1
var violators: Array = []
var alerts: Array = []
var next_alert_id: int = 1
var messages: Array = []
var next_msg_id: int = 1
var traces: Array = []
var false_alarm_schedule: Array = []

var day_events: Array = []
var day_results: Array = []
var day_summary: Dictionary = {}
var day_stats: Dictionary = {}
var stats: Dictionary = {}
var start_rating_today: float = 50.0
var order_failed: bool = false
var pause_pending: bool = false

# --- прогрессия и улучшения заставы
var upgrades: Array = []
var pending_reward: bool = false
var reward_options: Array = []
var rewards_given: int = 0
var tutorial_step: int = 0          # 1..5 — активный шаг обучения; -1 — обучение пройдено/пропущено
# --- события суток
var events_today: Array = []        # [{"id": "...", "kind": "good/warn/bad", "text": "..."}]
var inspection_pending: bool = false
var inspection_time: float = 390.0
var inspection_done: bool = false
var disabled_sensor: int = -1
var uaz_ready_t: float = 0.0
var boat_ready_t: float = 0.0
var intel_boost: bool = false       # событие «разведка уточнена»: сведения за сутки достоверны
var pending_levelups: Array = []    # повышения квалификации бойцов (объявляются утром следующего дня)
# --- итоги кампании для «Книги службы»
var earned_medals: Array = []       # новые медали, полученные за эту кампанию
var medals_recorded: bool = false


func has_upgrade(key: String) -> bool:
	return upgrades.has(key)


func night_vis_factor() -> float:
	return 0.80 if has_upgrade("night_vision") else 0.68


func boat_speed() -> float:
	return MapData.BOAT_SPEED * (1.2 if has_upgrade("boat_motor") else 1.0) * _tech_factor(boat_cond)


func difficulty_info() -> Dictionary:
	return GameData.DIFFICULTIES.get(difficulty, GameData.DIFFICULTIES["normal"])


func difficulty_name() -> String:
	return str(difficulty_info().name)


func penalty_mult() -> float:
	return float(difficulty_info().penalty_mult)


func has_snow_cover() -> bool:
	return weather in ["snow", "blizzard"] or day >= 9


## Сброс хозяйства заставы и событийной памяти в начале кампании.
func _reset_outpost_campaign() -> void:
	ksp_fresh = 80.0
	ksp_profile = 65.0
	uaz_cond = 80.0
	boat_cond = 85.0
	line_ready = 20.0
	parts = 3 if difficulty == "easy" else (1 if difficulty == "hard" else 2)
	works_today = []
	works_done_log = []
	uaz_used_today = false
	boat_used_today = false
	last_day_detained = 0
	modifiers = {}
	event_flags = {}
	pending_event = {}
	pending_choice = {}
	choice_pending = false
	scheduled_events = []
	chronicle = []
	last_choice_text = ""
	var base_m: float = 65.0 if difficulty == "easy" else (55.0 if difficulty == "hard" else 60.0)
	for s in soldiers:
		s["morale"] = clampf(base_m + float((int(s.id) * 7) % 11 - 5), 0.0, 100.0)
		if not s.has("trait"):
			s["trait"] = str(GameData.TRAIT_BY_ID.get(int(s.id), ""))


func _init(map_data: MapData = null) -> void:
	map = map_data if map_data != null else MapData.new()


# ================================================================ кампания и сутки

func _empty_stats() -> Dictionary:
	return {"detained": 0, "escaped": 0, "false_searches": 0, "wounded": 0, "killed": 0,
		"contraband_rub": 0, "drugs_kg": 0.0, "fish_kg": 0.0, "armed": 0, "cars": 0, "order_done_days": 0}


func start_campaign(seed_val: int = -1, diff: String = "") -> void:
	if diff != "" and GameData.DIFFICULTIES.has(diff):
		difficulty = diff
	if not GameData.DIFFICULTIES.has(difficulty):
		difficulty = "normal"
	if seed_val >= 0:
		rng.seed = seed_val
	else:
		rng.randomize()
	day = 1
	rating = float(GameData.DIFFICULTIES[difficulty].start_rating)
	daily_task = {}
	speed = 0
	soldiers = GameData.make_roster()
	for s in soldiers:
		s.fatigue = rng.randf_range(5.0, 22.0)
	_reset_outpost_campaign()
	stats = _empty_stats()
	next_plan_id = 1
	upgrades = []
	pending_reward = false
	reward_options = []
	rewards_given = 0
	tutorial_step = 1
	events_today = []
	intel_boost = false
	pending_levelups = []
	earned_medals = []
	medals_recorded = false
	setup_day()
	mode = "planning"


func setup_day() -> void:
	day_time = 0.0
	speed = 0
	plans = []
	violators = []
	alerts = []
	messages = []
	traces = []
	false_alarm_schedule = []
	day_events = []
	day_results = []
	day_summary = {}
	order_failed = false
	pause_pending = false
	next_plan_id = 1
	next_alert_id = 1
	next_msg_id = 1
	start_rating_today = rating
	day_stats = _empty_stats()
	events_today = []
	inspection_pending = false
	inspection_time = 390.0
	inspection_done = false
	disabled_sensor = -1
	uaz_ready_t = 0.0
	boat_ready_t = 0.0
	intel_boost = false
	daily_task = {}
	works_today = []
	works_done_log = []
	uaz_used_today = false
	boat_used_today = false
	modifiers = {}
	pending_event = {}
	pending_choice = {}
	choice_pending = false
	midday_plan = ""
	choice_time = 0.0
	last_choice_text = ""
	_build_weather()
	if day > 1:
		_outpost_decay_day()
	# раненые и больные выздоравливают (с «фельдшером» — вдвое быстрее)
	if day > 1:
		_recover_soldiers()
		_refresh_away_and_temps()
	# повышения квалификации, заработанные вчера
	for ev in pending_levelups:
		events_today.append(ev)
	pending_levelups = []
	_generate_events()
	_generate_day()
	# события с выбором (волна 5): план дневного события и утреннее донесение
	if GameData.WAVE5_ENABLED:
		if day >= 2 and rng.randf() < 0.4:
			midday_plan = str(GameData.MIDDAY_EVENT_ORDER[rng.randi_range(0, GameData.MIDDAY_EVENT_ORDER.size() - 1)])
			choice_time = round(rng.randf_range(600.0, 930.0) / 5.0) * 5.0
		_roll_morning_event()
	log_msg("День %d. %s. Погода: %s." % [day, GameData.date_text(day), weather_info().name], "info")


## Возвращает в строй отсутствовавших (увольнение) и убирает стажёров с истёкшим сроком.
func _refresh_away_and_temps() -> void:
	for s in soldiers:
		if str(s.status) == "away":
			s.status = "ok"
			s.erase("away_text")
	var keep: Array = []
	for s in soldiers:
		if s.has("temp_until") and day > int(s.get("temp_until", 0)) and str(s.status) != "killed":
			log_msg("Стажёр %s убыл в училище." % soldier_name(int(s.id), false), "muted")
			continue
		keep.append(s)
	soldiers = keep


func _build_weather() -> void:
	if day == 1:
		weather = "clear"
		return
	var roll: float = rng.randf()
	if day <= 4:
		# ранняя осень: дожди и туманы, иногда гроза; снега не бывает
		if roll < 0.30:
			weather = "clear"
		elif roll < 0.56:
			weather = "cloudy"
		elif roll < 0.78:
			weather = "rain"
		elif roll < 0.91:
			weather = "fog"
		else:
			weather = "storm"
	elif day <= 8:
		# поздняя осень: первый снег, метели и последние грозы
		if roll < 0.26:
			weather = "clear"
		elif roll < 0.48:
			weather = "cloudy"
		elif roll < 0.61:
			weather = "rain"
		elif roll < 0.74:
			weather = "fog"
		elif roll < 0.83:
			weather = "storm"
		elif roll < 0.93:
			weather = "snow"
		else:
			weather = "blizzard"
	else:
		# зима: снежный покров, снегопады, метели и морозные ясные дни
		if roll < 0.22:
			weather = "clear"
		elif roll < 0.40:
			weather = "cloudy"
		elif roll < 0.64:
			weather = "snow"
		elif roll < 0.82:
			weather = "blizzard"
		else:
			weather = "fog"


func _recover_soldiers() -> void:
	var step: int = 2 if has_upgrade("medical") else 1
	for s in soldiers:
		if s.status == "wounded":
			s.wound_days = int(s.wound_days) - step
			if int(s.wound_days) <= 0:
				s.wound_days = 0
				s.status = "ok"
				events_today.append({"kind": "good", "text": "Вернулся в строй: %s." % soldier_name(int(s.id), false)})


func _generate_events() -> void:
	if day <= 1:
		return
	var cands: Array = []
	if rng.randf() < 0.22:
		cands.append("sick")
	if day >= 3 and rng.randf() < 0.30:
		cands.append("inspection")
	if day >= 2 and rng.randf() < 0.26:
		cands.append("sensor")
	if day >= 3 and rng.randf() < 0.26:
		cands.append("repair")
	if day >= 2 and rng.randf() < 0.20:
		cands.append("intel")
	if day >= 5 and day <= 11 and weather not in ["snow", "blizzard"] and rng.randf() < 0.18:
		cands.append("snow")
	while cands.size() > 2:
		cands.pop_back()
	for cid in cands:
		match str(cid):
			"sick":
				var pool: Array = []
				for s in soldiers:
					if s.status == "ok" and not s.commander:
						pool.append(s)
				if pool.is_empty():
					continue
				var s2: Dictionary = pool[rng.randi_range(0, pool.size() - 1)]
				s2.status = "wounded"
				s2.wound_days = rng.randi_range(1, 2)
				events_today.append({"kind": "bad", "text": "Заболел %s — выбыл на %d сут." % [soldier_name(int(s2.id), false), int(s2.wound_days)]})
			"inspection":
				inspection_pending = true
				inspection_done = false
				events_today.append({"kind": "warn", "text": "В 12:30 комендатура проверит службу: если вне заставы будут нести службу не менее двух нарядов — +5 к оценке, иначе −5."})
			"sensor":
				var sidx: int = rng.randi_range(0, MapData.SENSORS_X.size() - 1)
				disabled_sensor = sidx
				events_today.append({"kind": "bad", "text": "Неисправен сигнализационный комплекс С-%d (сектор №%d): сегодня он не сработает." % [sidx + 1, sidx + 1]})
			"repair":
				if rng.randf() < 0.55:
					uaz_ready_t = 360.0 if rng.randf() < 0.6 else 420.0
					events_today.append({"kind": "warn", "text": "УАЗ в ремонте до %s — тревожная группа до этого времени выезжает пешком, мобильный дозор может выйти не раньше." % clock_str(uaz_ready_t)})
				else:
					boat_ready_t = 480.0 if rng.randf() < 0.6 else 600.0
					events_today.append({"kind": "warn", "text": "Моторная лодка в ремонте до %s — лодочный дозор может выйти не раньше этого времени." % clock_str(boat_ready_t)})
			"intel":
				intel_boost = true
				events_today.append({"kind": "good", "text": "Штаб уточнил данные разведки: сведения на сутки достоверны."})
			"snow":
				weather = "snow"
				events_today.append({"kind": "warn", "text": "К вечеру похолодало и пошёл снег: видимость хуже, но следы сохраняются дольше."})


## Сектор нарушения. После вчерашних задержаний нарушители чаще меняют участок.
func _pick_violator_sector(t: String) -> int:
	if t == "poachers":
		return 4
	if GameData.WAVE5_ENABLED and last_day_detained > 0 and last_detained_sector > 0 and rng.randf() < 0.65:
		var secs: Array = []
		for s in range(1, 5):
			if s != last_detained_sector:
				secs.append(s)
		if not secs.is_empty():
			return int(secs[rng.randi_range(0, secs.size() - 1)])
	return rng.randi_range(1, 4)


func _pick_weighted(weights: Dictionary) -> String:
	var total: float = 0.0
	for k in weights.keys():
		total += float(weights[k])
	var roll: float = rng.randf() * total
	for k in weights.keys():
		roll -= float(weights[k])
		if roll <= 0.0:
			return k
	return weights.keys()[0]


func _pick_type(is_night: bool, used: Dictionary, day_no: int) -> String:
	var w := {}
	if is_night:
		if int(used.get("poachers", 0)) < 1:
			w["poachers"] = 2.6
		w["lone"] = 1.8
		w["drugs"] = 1.6
		w["contraband"] = 1.0
		if day_no >= 6 and int(used.get("armed", 0)) < 1:
			w["armed"] = 0.6
		if day_no >= 3 and int(used.get("decoy", 0)) < 1:
			w["decoy"] = 1.0
	else:
		w["contraband"] = 2.6
		w["drugs"] = 2.2
		w["lone"] = 1.8
		if day_no >= 3 and int(used.get("decoy", 0)) < 1:
			w["decoy"] = 1.1
		if day_no >= 3 and int(used.get("car", 0)) < 1:
			w["car"] = 1.0
	return _pick_weighted(w)


func _gen_time_for(type: String, period: String) -> float:
	var t: float = 0.0
	if type == "poachers":
		t = rng.randf_range(930.0, 1080.0)
	elif type == "armed":
		t = rng.randf_range(1020.0, 1260.0)
	elif period == "day":
		t = rng.randf_range(60.0, 780.0)
	else:
		t = rng.randf_range(900.0, 1275.0)
	return round(t / 5.0) * 5.0


func _generate_day() -> void:
	# обещание осведомителя: сегодня разведка точная
	if bool(event_flags.get("next_intel_reliable", false)):
		intel_boost = true
		event_flags.erase("next_intel_reliable")
	var count: int = int(DAY_COUNTS[clampi(day - 1, 0, DAY_COUNTS.size() - 1)])
	if difficulty == "hard" and day >= int(difficulty_info().extra_from_day):
		count += 1   # напряжённая сложность: с 7-х суток на одного нарушителя больше
	var slots: Array = []   # [type, period]
	var used := {"poachers": 0, "armed": 0, "decoy": 0, "car": 0}
	if day == 1:
		slots = [["contraband", "day"]]
	elif day == 2:
		slots = [[_pick_type(false, used, day), "day"], ["poachers", "night"]]
	else:
		var night_n: int = count / 2
		var day_n: int = count - night_n
		for i in range(night_n):
			var tn: String = _pick_type(true, used, day)
			used[tn] = int(used.get(tn, 0)) + 1
			slots.append([tn, "night"])
		for i in range(day_n):
			var td: String = _pick_type(false, used, day)
			used[td] = int(used.get(td, 0)) + 1
			slots.append([td, "day"])
		if day in [7, 11] and int(used.get("armed", 0)) == 0:
			# заменяем первый ночной слот на вооружённую группу
			for i in range(slots.size()):
				if slots[i][1] == "night":
					used[slots[i][0]] = maxi(0, int(used.get(slots[i][0], 0)) - 1)
					slots[i] = ["armed", "night"]
					used["armed"] = 1
					break
	# реальные нарушения
	var reals: Array = []
	var decoy_periods: Array = []
	for slot in slots:
		var t: String = slot[0]
		var period: String = slot[1]
		if t == "decoy":
			decoy_periods.append(period)
			continue
		var sector: int = _pick_violator_sector(t)
		var tm: float = _gen_time_for(t, period)
		reals.append({"type": t, "sector": sector, "time": tm, "period": period})
	# отвлекающие группы привязываем к реальным нарушениям
	for dp in decoy_periods:
		if reals.is_empty():
			continue
		var partner: Dictionary = reals[rng.randi_range(0, reals.size() - 1)]
		var secs: Array = []
		for s in range(1, 5):
			if s != int(partner.sector):
				secs.append(s)
		var dsec: int = secs[rng.randi_range(0, secs.size() - 1)]
		var tm2: float = clampf(float(partner.time) + rng.randf_range(-75.0, 75.0), 60.0, 1320.0)
		if partner.period == "day":
			tm2 = clampf(tm2, 60.0, 780.0)
		else:
			tm2 = clampf(tm2, 900.0, 1290.0)
		tm2 = round(tm2 / 5.0) * 5.0
		reals.append({"type": "decoy", "sector": dsec, "time": tm2, "period": partner.period})
	reals.sort_custom(func(a, b): return float(a.time) < float(b.time))
	for spec in reals:
		var v: Dictionary = _make_violator(spec)
		v.id = violators.size() + 1
		violators.append(v)
	# ложные срабатывания датчиков
	var fa_count: int = 0
	if day > 1:
		fa_count = 1
		if weather in ["rain", "fog", "snow", "storm", "blizzard"] or day >= 7:
			fa_count = 2
	var enabled_sensors: Array = []
	for si in range(MapData.SENSORS_X.size()):
		if si != disabled_sensor:
			enabled_sensors.append(si)
	for i in range(fa_count):
		if enabled_sensors.is_empty():
			break
		false_alarm_schedule.append({"t": rng.randf_range(45.0, 1395.0), "sensor": int(enabled_sensors[rng.randi_range(0, enabled_sensors.size() - 1)]), "fired": false})
	_generate_daily_task(count)
	_make_brief()


## Дополнительная задача дня (без штрафа за невыполнение, с прибавкой к оценке).
func _generate_daily_task(count: int) -> void:
	if day <= 1:
		daily_task = {"id": "catch_one", "bonus": 3, "text": "Задержать хотя бы одного нарушителя.", "done": -1}
		return
	var has_night := false
	for v in violators:
		if v.type != "decoy" and v.period == "night":
			has_night = true
	var roll: float = rng.randf()
	if count >= 2 and roll < 0.35:
		daily_task = {"id": "catch_two", "bonus": 4, "text": "Задержать за сутки не менее двух нарушителей.", "done": -1}
	elif has_night and roll < 0.62:
		daily_task = {"id": "no_night_escape", "bonus": 4, "text": "Не допустить прорыва нарушителей в тёмное время суток.", "done": -1}
	elif roll < 0.84:
		var cands: Array = []
		for v in violators:
			if v.type != "decoy" and not cands.has(int(v.sector)):
				cands.append(int(v.sector))
		if cands.is_empty():
			daily_task = {"id": "catch_one", "bonus": 3, "text": "Задержать хотя бы одного нарушителя.", "done": -1}
		else:
			var sec: int = int(cands[rng.randi_range(0, cands.size() - 1)])
			daily_task = {"id": "sector_clean", "sector": sec, "bonus": 3, "text": "Не допустить прорыва нарушителей в секторе №%d." % sec, "done": -1}
	else:
		daily_task = {"id": "catch_one", "bonus": 3, "text": "Задержать хотя бы одного нарушителя.", "done": -1}


## Выполнена ли задача дня (считается в конце суток).
func _task_done() -> bool:
	var id: String = str(daily_task.get("id", ""))
	match id:
		"catch_one":
			return int(day_stats.detained) >= 1
		"catch_two":
			return int(day_stats.detained) >= 2
		"no_night_escape":
			for v in violators:
				if v.type != "decoy" and v.period == "night" and v.result == "escaped":
					return false
			return true
		"sector_clean":
			for v in violators:
				if v.type != "decoy" and int(v.sector) == int(daily_task.get("sector", -1)) and v.result == "escaped":
					return false
			return true
	return false


func _compute_trace_pts(path: Array) -> Array:
	var out: Array = []
	var acc: float = 0.0
	var cross_acc: float = -1.0
	for i in range(path.size() - 1):
		var a: Vector2 = path[i]
		var b: Vector2 = path[i + 1]
		if cross_acc < 0.0 and a.y < MapData.KSP_Y and b.y >= MapData.KSP_Y:
			var f: float = (MapData.KSP_Y - a.y) / maxf(b.y - a.y, 0.0001)
			cross_acc = acc + a.distance_to(b) * f
		acc += a.distance_to(b)
	if cross_acc < 0.0:
		return out
	var total_len: float = acc
	var next_mark: float = cross_acc + 2.0
	while next_mark < total_len - 0.8:
		var run: float = 0.0
		for i in range(path.size() - 1):
			var a2: Vector2 = path[i]
			var b2: Vector2 = path[i + 1]
			var d: float = a2.distance_to(b2)
			if run + d >= next_mark and d > 0.0001:
				var f2: float = (next_mark - run) / d
				out.append({"pt": a2.lerp(b2, f2), "dist": next_mark})
				break
			run += d
		next_mark += 2.3
	return out


func _path_progress(path: Array, path_i: int, pos: Vector2) -> float:
	if path.is_empty():
		return 0.0
	var total: float = 0.0
	var limit: int = clampi(path_i - 1, 0, path.size() - 1)
	for i in range(limit):
		total += (path[i] as Vector2).distance_to(path[i + 1])
	if limit < path.size():
		total += (path[limit] as Vector2).distance_to(pos)
	return total


func _make_violator(spec: Dictionary) -> Dictionary:
	var type: String = spec.type
	var tinfo: Dictionary = GameData.VIOLATORS[type]
	var v := {
		"id": 0, "type": type, "name": tinfo.name, "short": tinfo.short,
		"sector": int(spec.sector), "spawn_time": float(spec.time), "period": spec.period,
		"state": "pending", "pos": Vector2.ZERO, "spawn_pos": Vector2.ZERO, "goal_pos": Vector2.ZERO,
		"plan_path": [], "path": [], "path_i": 0,
		"crossed": false, "cross_pos": Vector2.ZERO, "spotted": false, "rush": false,
		"trace_pts": [], "trace_next": 0,
		"boat_s": 0.0, "loot_s": 0.0, "dir": 1, "dwell_until": 0.0,
		"result": "", "result_text": "", "points": 0, "caught_by": "", "caught_t": -1.0,
		"loot_rub": 0, "loot_kg": 0.0, "description": tinfo.see,
	}
	if type == "poachers":
		v.spawn_pos = map.river_pos(map.river_len - 0.25)
		v.boat_s = map.river_len - 0.25
		v.loot_s = map.river_project(Vector2(28.15, 8.9))
		v.goal_pos = map.river_pos(v.loot_s)
		v.pos = v.spawn_pos
		return v
	if type == "car":
		# автомобиль-нарушитель: прорыв по тракту от границы к селу Верхнему
		var spawn_c: Vector2 = map.road_main[0]
		for rp in map.road_main:
			if (rp as Vector2).y >= 0.6:
				spawn_c = rp
				break
		# пересечение КСП (y = 4.0) — по нему определяется сектор
		var cross_x: float = spawn_c.x
		for i in range(map.road_main.size() - 1):
			var ra: Vector2 = map.road_main[i]
			var rb: Vector2 = map.road_main[i + 1]
			if ra.y <= MapData.KSP_Y and rb.y >= MapData.KSP_Y and absf(rb.y - ra.y) > 0.0001:
				cross_x = lerpf(ra.x, rb.x, (MapData.KSP_Y - ra.y) / (rb.y - ra.y))
				break
		v.sector = clampi(int(floor(cross_x / 8.0)) + 1, 1, 4)
		var goal_c: Vector2 = map.road_main[map.road_main.size() - 1]
		var cpath: Array = map.find_path(spawn_c, goal_c, "uaz")
		if cpath.is_empty() or cpath.size() < 2:
			cpath = [spawn_c, goal_c]
		v.spawn_pos = spawn_c
		v.pos = spawn_c
		v.plan_path = cpath
		v.goal_pos = cpath[cpath.size() - 1]
		v.trace_pts = []
		return v
	var x: float = float(int(spec.sector) - 1) * 8.0 + rng.randf_range(1.6, 6.4)
	# Правый берег реки отрезан: нарушители выходят только на нашем берегу,
	# западнее русла (у реки на востоке участка русло проходит около x = 28).
	x = clampf(x, 0.8, 27.3)
	var spawn := Vector2(x, 0.35)
	var goal := Vector2.ZERO
	match type:
		"lone":
			goal = Vector2(clampf(x + rng.randf_range(-5.0, 5.0), 9.0, 24.0), 19.4)
		"contraband":
			goal = MapData.VILLAGE + Vector2(rng.randf_range(-0.55, 0.55), rng.randf_range(-0.5, 0.5))
		"drugs":
			goal = Vector2(18.2, 10.2) + Vector2(rng.randf_range(-0.35, 0.35), rng.randf_range(-0.35, 0.35))
		"armed":
			goal = Vector2(9.3, 12.2) + Vector2(rng.randf_range(-0.3, 0.3), rng.randf_range(-0.3, 0.3))
		"decoy":
			goal = Vector2(clampf(x + rng.randf_range(-1.0, 1.0), 1.5, 25.5), MapData.KSP_Y + 2.3)
		_:
			goal = Vector2(x, 10.0)
	# Подбираем точку выхода так, чтобы она была на суше и до цели вёл сухопутный путь.
	# Прямая линия через реку в качестве запасного маршрута не используется.
	var path: Array = []
	for attempt in range(12):
		spawn = Vector2(clampf(x - 0.3 * float(attempt), 0.8, 27.3), 0.35)
		if not map.is_land(spawn):
			continue
		path = map.find_path(spawn, goal, "foot")
		if not path.is_empty():
			break
	if path.is_empty():
		# крайний случай (не должен возникать): выходим с суши в центре сектора
		x = clampf(float(int(spec.sector) - 1) * 8.0 + 4.0, 1.0, 26.5)
		spawn = Vector2(x, 0.35)
		goal = Vector2(clampf(goal.x, 1.0, 27.0), clampf(goal.y, 2.6, 19.5))
		if type == "decoy":
			goal = Vector2(clampf(spawn.x, 1.5, 25.5), MapData.KSP_Y + 2.3)
		path = map.find_path(spawn, goal, "foot")
		if path.is_empty():
			path = [spawn, Vector2(spawn.x, spawn.y + 1.0)]
	v.spawn_pos = spawn
	v.pos = spawn
	v.plan_path = path
	v.goal_pos = path[path.size() - 1]
	v.trace_pts = _compute_trace_pts(path)
	return v


func _make_brief() -> void:
	var real_vs: Array = []
	for v in violators:
		if v.type != "decoy":
			real_vs.append(v)
	if real_vs.is_empty():
		real_vs = violators.duplicate()
	var focus: Dictionary = real_vs[0]
	if day > 2:
		focus = real_vs[rng.randi_range(0, real_vs.size() - 1)]
	var truthful: bool = day <= 2 or rng.randf() < 0.72
	if intel_boost:
		truthful = true   # событие «Штаб уточнил данные разведки»
	var hs: int = int(focus.sector)
	var hp: String = focus.period
	var ht: String = focus.type
	if not truthful:
		hs = rng.randi_range(1, 4)
		if hs == int(focus.sector):
			hs = (hs % 4) + 1
		hp = "night" if focus.period == "night" else "day"
		var pool: Array = GameData.INTEL_NIGHT_TYPES.duplicate()
		if hp == "night" and day >= 6:
			pool.append("armed")
		var cands: Array = []
		for tt in pool:
			if tt == "poachers" and hs != 4:
				continue
			cands.append(tt)
		ht = cands[rng.randi_range(0, cands.size() - 1)]
	if hp == "night" and ht == "poachers":
		hs = 4
	hint_sector = hs
	hint_period = hp
	hint_type = ht
	var period_txt: String = "днём" if hp == "day" else "в тёмное время суток"
	var tinfo: Dictionary = GameData.VIOLATORS[ht]
	hint_text = "По данным разведки, %s ожидается: %s. Сектор №%d." % [period_txt, tinfo.intel, hs]
	var conf: String = "средняя"
	if day <= 2 or intel_boost:
		conf = "высокая"
	elif not truthful:
		conf = "низкая"
	hint_text += " Достоверность сведений: %s." % conf
	hint_reliable = truthful
	if day == 1 or rng.randf() < 0.6:
		priority_sector = int(focus.sector)
	else:
		priority_sector = rng.randi_range(1, 4)
	order_text = "Не допустить прорыва нарушителей и перемещения ценностей через участок. Особое внимание — сектор №%d." % priority_sector


# ================================================================ время, погода

func clock_minutes(t: float = -1.0) -> int:
	if t < 0.0:
		t = day_time
	return (360 + int(floor(t + 0.0001))) % 1440


func clock_str(t: float = -1.0) -> String:
	var m: int = clock_minutes(t)
	return "%02d:%02d" % [m / 60, m % 60]


func is_night(t: float = -1.0) -> bool:
	if t < 0.0:
		t = day_time
	return t >= NIGHT_START


func weather_info() -> Dictionary:
	return GameData.WEATHER[weather]


func log_msg(text: String, kind: String = "info") -> void:
	messages.append({"id": next_msg_id, "t": day_time, "clock": clock_str(), "text": text, "kind": kind})
	next_msg_id += 1
	if messages.size() > 220:
		messages.pop_front()


# ================================================================ личный состав

func soldier(id: int) -> Dictionary:
	for s in soldiers:
		if int(s.id) == id:
			return s
	return {}


func soldier_name(id: int, with_rank: bool = true) -> String:
	var s: Dictionary = soldier(id)
	if s.is_empty():
		return "—"
	if with_rank:
		return "%s %s" % [s.rank_short, s.surname]
	return "%s %s" % [s.surname, s.initials]


func soldier_short(id: int) -> String:
	var s: Dictionary = soldier(id)
	if s.is_empty():
		return "—"
	return "%s %s" % [s.rank_short, s.surname]


func _plan_avg_fatigue(p: Dictionary) -> float:
	var total: float = 0.0
	var n: int = 0
	var ids: Array = []
	if int(p.commander_id) >= 0:
		ids.append(int(p.commander_id))
	for sid in p.member_ids:
		ids.append(int(sid))
	for sid in ids:
		var s: Dictionary = soldier(sid)
		if not s.is_empty() and s.status == "ok":
			total += float(s.fatigue)
			n += 1
	if n == 0:
		return 0.0
	return total / float(n)


func _plan_avg_att(p: Dictionary) -> float:
	var total: float = 0.0
	var n: int = 0
	var ids: Array = []
	if int(p.commander_id) >= 0:
		ids.append(int(p.commander_id))
	for sid in p.member_ids:
		ids.append(int(sid))
	for sid in ids:
		var s: Dictionary = soldier(sid)
		if not s.is_empty() and s.status == "ok":
			total += float(s.att)
			n += 1
	if n == 0:
		return 0.0
	return total / float(n)


func _plan_has_spec(p: Dictionary, spec: String) -> bool:
	for sid in p.member_ids:
		var s: Dictionary = soldier(int(sid))
		if not s.is_empty() and s.spec == spec and s.status == "ok":
			return true
	return false


func _plan_power(p: Dictionary) -> float:
	var total: float = 0.0
	var n: int = 0
	var ids: Array = []
	if int(p.commander_id) >= 0:
		ids.append(int(p.commander_id))
	for sid in p.member_ids:
		ids.append(int(sid))
	for sid in ids:
		var s: Dictionary = soldier(int(sid))
		if s.is_empty() or s.status != "ok":
			continue
		total += 1.0 + float(s.combat) * 0.45 + float(s.exp) * 0.15
		n += 1
	if n == 0:
		return 0.5
	total *= (1.0 - 0.35 * _plan_avg_fatigue(p) / 100.0)
	if p.dog:
		total += 0.7
	if _plan_has_spec(p, "пулемётчик"):
		total += 0.8
	if _plan_has_spec(p, "снайпер"):
		total += 0.6
	return maxf(total, 0.5)


func is_soldier_busy(sid: int, ws: float, we: float, exclude_id: int = -1) -> bool:
	for p in plans:
		if int(p.id) == exclude_id:
			continue
		if int(p.commander_id) != sid and not p.member_ids.has(sid):
			continue
		if ws < float(p.busy_end) - 0.01 and float(p.busy_start) < we - 0.01:
			return true
	for w in works_today:
		if (w.worker_ids as Array).has(sid):
			if ws < float(w.end) - 0.01 and float(w.start) < we - 0.01:
				return true
	return false


func free_commanders(ws: float, we: float, exclude_id: int = -1) -> Array:
	var out: Array = []
	for s in soldiers:
		if not s.commander or s.status != "ok":
			continue
		if is_soldier_busy(int(s.id), ws, we, exclude_id):
			continue
		out.append(s)
	out.sort_custom(func(a, b):
		if absf(float(a.fatigue) - float(b.fatigue)) > 1.0:
			return float(a.fatigue) < float(b.fatigue)
		return (int(a.exp) + int(a.att)) > (int(b.exp) + int(b.att)))
	return out


func soldier_busy_plan(sid: int, exclude_id: int = -1) -> Dictionary:
	for p in plans:
		if int(p.id) == exclude_id:
			continue
		if int(p.commander_id) == sid or p.member_ids.has(sid):
			return p
	for w in works_today:
		if (w.worker_ids as Array).has(sid):
			return {"id": -1, "label": GameData.work_name(str(w.kind), has_snow_cover()), "type": "work"}
	return {}


# ================================================================ планирование нарядов

func _valid_ground_point(pt: Vector2) -> bool:
	return pt.x >= 0.35 and pt.x <= 31.65 and pt.y >= 2.45 and pt.y <= 19.65 and map.is_land(pt)


func _valid_boat_point(pt: Vector2) -> bool:
	return pt.x >= 0.35 and pt.x <= 31.65 and pt.y >= 2.3 and pt.y <= 19.75 and map.dist_to_river(pt) < 1.0


## Можно ли пешему наряду дойти до точки от заставы (правый берег реки отрезан).
func is_reachable_point(pt: Vector2) -> bool:
	if not _valid_ground_point(pt):
		return false
	return not map.find_path(MapData.OUTPOST, pt, "foot").is_empty()


## Привязка маршрута к клеткам: точки наземных нарядов (дозор, секрет, КПП)
## ставятся в центр клетки. У дозора подряд идущие одинаковые клетки схлопываются.
## Лодочный дозор идёт по руслу реки и к клеткам не привязывается.
func snap_points(type: String, points: Array) -> Array:
	if not type in ["foot", "secret", "kpp", "mobile"]:
		return points.duplicate()
	var out: Array = []
	for pt in points:
		var c: Vector2 = MapData.snap_cell(pt)
		if type in ["foot", "mobile"] and not out.is_empty() and (out[out.size() - 1] as Vector2) == c:
			continue
		out.append(c)
	return out


func _uniq(arr: Array) -> Array:
	var out: Array = []
	for x in arr:
		if not out.has(x):
			out.append(x)
	return out


func plan_by_id(pid: int) -> Dictionary:
	for p in plans:
		if int(p.id) == pid:
			return p
	return {}


func violator_by_id(vid: int) -> Dictionary:
	for v in violators:
		if int(v.id) == vid:
			return v
	return {}


func alert_by_id(aid: int) -> Dictionary:
	for a in alerts:
		if int(a.id) == aid:
			return a
	return {}


func compute_timing(type: String, points: Array, start: float, duration: float) -> Dictionary:
	var r := {"errs": [], "travel_out": 0.0, "travel_back": 0.0,
		"work_start": start, "service_end": start + duration, "busy_start": start, "busy_end": start + duration}
	if type == "reserve":
		r.work_start = 0.0
		r.service_end = DAY_LEN
		r.busy_start = 0.0
		r.busy_end = DAY_LEN
		return r
	if type in ["secret", "kpp"]:
		if points.size() >= 1 and _valid_ground_point(points[0]):
			var path: Array = map.find_path(MapData.OUTPOST, points[0], "foot")
			if path.is_empty():
				# правый берег реки отрезан: наряд не сможет занять позицию
				r.errs.append("Позиция за рекой недоступна — выберите место на нашем берегу.")
			else:
				# запас 2% + 2 мин компенсирует усталость бойцов: наряд занимает позицию вовремя
				var tt: float = map.foot_est_time(path) * 1.02 + 2.0
				r.travel_out = tt
				r.travel_back = tt
				r.work_start = start - tt
				r.busy_start = r.work_start
				r.service_end = start + duration
				r.busy_end = r.service_end + tt
		if r.work_start < -0.01:
			r.errs.append("Наряд не успевает занять позицию к %s — сдвиньте начало смены позже." % clock_str(start))
		if r.busy_end > DAY_LEN + 0.01:
			r.errs.append("Наряд не успевает вернуться на заставу до 06:00.")
		if start + duration > DAY_LEN + 0.01:
			r.errs.append("Смена должна закончиться до 06:00.")
	else:
		if start + duration > DAY_LEN + 0.01:
			r.errs.append("Смена должна закончиться до 06:00.")
	return r


func compute_route_info(type: String, points: Array) -> Dictionary:
	var res := {"path": [], "raid_time": 0.0, "unreachable": false}
	match type:
		"foot", "mobile":
			if points.is_empty():
				return res
			var mode: String = "uaz" if type == "mobile" else "foot"
			var path: Array = []
			var prev: Vector2 = MapData.OUTPOST
			for pt in points:
				var leg: Array = map.find_path(prev, pt, mode)
				if leg.is_empty():
					# никаких прямых линий через реку: маршрут обрывается, помечаем недоступность
					res.unreachable = true
					break
				if path.is_empty():
					path.append_array(leg)
				else:
					for i in range(1, leg.size()):
						path.append(leg[i])
				prev = pt
			res.path = path
			res.raid_time = map.uaz_est_time(path) if type == "mobile" else map.foot_est_time(path)
		"boat":
			if points.is_empty():
				return res
			if points.size() == 1:
				res.path = [points[0]]
				return res
			var s_prev: float = map.river_project(points[0])
			var bpath: Array = []
			var total_len: float = 0.0
			for i in range(1, points.size()):
				var s_cur: float = map.river_project(points[i])
				var pts: Array = map.river_path_points(s_prev, s_cur)
				if bpath.is_empty():
					bpath.append_array(pts)
				else:
					for k in range(1, pts.size()):
						bpath.append(pts[k])
				total_len += absf(s_cur - s_prev)
				s_prev = s_cur
			res.path = bpath
			res.raid_time = total_len / boat_speed()
		"secret", "kpp":
			if points.size() >= 1 and _valid_ground_point(points[0]):
				res.path = map.find_path(MapData.OUTPOST, points[0], "foot")
				res.raid_time = map.foot_est_time(res.path)
		_:
			pass
	return res


func _auto_team(type: String, timing: Dictionary, commander_id: int, exclude_id: int, warns: Array, errs: Array) -> Dictionary:
	var tinfo: Dictionary = GameData.PATROL_TYPES[type]
	var res := {"commander_id": -1, "member_ids": [], "dog": false, "driver": false, "motorist": false}
	if timing.errs.size() > 0:
		return res
	var ws: float = float(timing.busy_start)
	var we: float = float(timing.busy_end)
	var cmd_cands: Array = free_commanders(ws, we, exclude_id)
	var chosen_cmd: Dictionary = {}
	if commander_id >= 0:
		for s in cmd_cands:
			if int(s.id) == commander_id:
				chosen_cmd = s
				break
		if chosen_cmd.is_empty():
			var cs: Dictionary = soldier(commander_id)
			if cs.is_empty():
				errs.append("Командир не найден.")
			elif cs.status != "ok":
				errs.append("Командир «%s» ранен или отсутствует." % soldier_short(commander_id))
			else:
				errs.append("Командир «%s» уже занят в это время." % soldier_short(commander_id))
	else:
		if cmd_cands.is_empty():
			errs.append("Нет свободного командира (сержант или офицер) на это время.")
		else:
			chosen_cmd = cmd_cands[0]
	if not chosen_cmd.is_empty():
		res.commander_id = int(chosen_cmd.id)
	# свободные бойцы
	var avail: Array = []
	for s in soldiers:
		if s.commander or s.status != "ok":
			continue
		if is_soldier_busy(int(s.id), ws, we, exclude_id):
			continue
		avail.append(s)
	var slots: int = int(tinfo.target) - 1
	var picked: Array = []

	var take_spec := func(spec: String, max_fatigue: float) -> Dictionary:
		var best: Dictionary = {}
		for s in avail:
			if s.spec != spec or picked.has(s) or float(s.fatigue) > max_fatigue:
				continue
			if best.is_empty():
				best = s
			elif float(s.fatigue) < float(best.fatigue) - 1.0 or (absf(float(s.fatigue) - float(best.fatigue)) <= 1.0 and (int(s.att) + int(s.combat)) > (int(best.att) + int(best.combat))):
				best = s
		if not best.is_empty():
			picked.append(best)
		return best

	if type == "boat":
		if take_spec.call("моторист", 999.0).is_empty():
			errs.append("Нет свободного моториста — лодочный дозор сформировать нельзя.")
	if type == "mobile":
		if take_spec.call("водитель", 999.0).is_empty():
			errs.append("Нет свободного водителя — мобильный дозор сформировать нельзя.")
	var priority: Array = []
	match type:
		"foot":
			priority = ["кинолог", "следопыт", "пулемётчик", "снайпер", "санитар"]
		"secret":
			priority = ["пулемётчик", "снайпер", "следопыт", "санитар"]
		"kpp":
			priority = ["пулемётчик", "снайпер", "санитар"]
		"reserve":
			priority = ["водитель", "пулемётчик", "снайпер", "санитар"]
		"mobile":
			priority = ["водитель", "пулемётчик", "снайпер", "санитар"]
		"boat":
			priority = ["пулемётчик", "снайпер", "санитар"]
	for sp in priority:
		if picked.size() >= slots:
			break
		if sp == "водитель" and type == "reserve" and _has_plan_type("mobile", exclude_id):
			continue   # УАЗ занят мобильным дозором
		var max_f: float = 999.0
		# собаку и следопыта берём, только если они не вымотаны
		if sp == "кинолог":
			max_f = 55.0
		elif sp == "следопыт":
			max_f = 70.0
		elif sp in ["пулемётчик", "снайпер", "санитар"]:
			max_f = 75.0
		take_spec.call(sp, max_f)
	# добираем лучших по сумме качеств (с учётом усталости)
	var rest: Array = []
	for s in avail:
		if picked.has(s):
			continue
		rest.append(s)
	rest.sort_custom(func(a, b):
		var sa: float = float(a.att) * 1.0 + float(a.combat) * 0.8 + float(a.fit) * 0.5 - float(a.fatigue) * 0.12
		var sb2: float = float(b.att) * 1.0 + float(b.combat) * 0.8 + float(b.fit) * 0.5 - float(b.fatigue) * 0.12
		return sa > sb2)
	for s in rest:
		if picked.size() >= slots:
			break
		picked.append(s)
	var free_regulars: int = avail.size()
	if picked.size() < int(tinfo.min) - 1:
		errs.append("Не хватает свободных бойцов: нужно минимум %d чел. в наряд, свободно — %d." % [int(tinfo.min), free_regulars + (0 if chosen_cmd.is_empty() else 1)])
	# проверка дубликатов (на случай, если picked взял больше слотов)
	for s in picked:
		res.member_ids.append(int(s.id))
		if s.spec == "кинолог":
			res.dog = true
		elif s.spec == "водитель":
			res.driver = true
		elif s.spec == "моторист":
			res.motorist = true
	if type == "reserve":
		if _has_plan_type("mobile", exclude_id):
			# УАЗ на заставе один: пока есть мобильный дозор, тревожная группа — пешая
			res.driver = false
			warns.append("УАЗ занят мобильным дозором — тревожная группа будет выезжать пешком, пока дозор на смене.")
		elif not res.driver:
			warns.append("Водитель занят или отсутствует — тревожная группа будет выдвигаться бегом.")
	if type == "mobile" and not res.driver and errs.is_empty():
		errs.append("Мобильному дозору нужен водитель.")
	if type == "foot" and not res.dog:
		pass
	return res


func compute_plan_draft(type: String, points: Array, start: float, duration: float, commander_id: int, exclude_id: int = -1) -> Dictionary:
	# наземные маршруты и позиции всегда привязаны к клеткам (центр клетки)
	points = snap_points(type, points)
	var tinfo: Dictionary = GameData.PATROL_TYPES[type]
	var errs: Array = []
	var warns: Array = []
	var timing: Dictionary = compute_timing(type, points, start, duration)
	errs.append_array(timing.errs)
	# проверка маршрута/точки
	if type in ["secret", "kpp"]:
		if points.size() != 1:
			errs.append("Укажите точку на карте.")
		else:
			var pt: Vector2 = points[0]
			if not _valid_ground_point(pt):
				errs.append("Точка вне участка или на воде.")
			elif type == "kpp" and map.dist_to_road(pt) > 0.95:
				errs.append("КПП размещается только у дороги.")
			elif not is_reachable_point(pt):
				errs.append("Позиция за рекой недоступна — выберите место на нашем берегу.")
	elif type in ["foot", "boat", "mobile"]:
		if points.is_empty():
			errs.append("Задайте маршрут на карте.")
		elif type in ["boat", "mobile"] and points.size() < 2:
			errs.append("Для лодочного дозора нужно минимум 2 точки на реке." if type == "boat" else "Для мобильного дозора нужно минимум 2 точки у дороги.")
		else:
			for pt in points:
				if type == "boat":
					if not _valid_boat_point(pt):
						errs.append("Точка маршрута вне русла реки.")
						break
				elif not _valid_ground_point(pt):
					errs.append("Точка маршрута вне участка или на воде.")
					break
				elif type == "foot" and not is_reachable_point(pt):
					errs.append("Точка маршрута за рекой недоступна для пешего наряда — выберите место на нашем берегу.")
					break
				elif type == "mobile" and map.dist_to_road(pt) > 1.0:
					errs.append("Мобильный дозор идёт по дорогам — точки маршрута должны быть не дальше 1 км от тракта.")
					break
				elif not is_reachable_point(pt):
					errs.append("Точка маршрута недоступна — выберите место на нашем берегу.")
					break
	# лодка и УАЗ на ремонте (событие дня) — смену можно начинать только после ремонта
	if type == "boat" and start < boat_ready_t - 0.01:
		errs.append("Моторная лодка в ремонте до %s — начните смену позже." % clock_str(boat_ready_t))
	if type == "mobile" and start < uaz_ready_t - 0.01:
		errs.append("УАЗ в ремонте до %s — начните смену позже." % clock_str(uaz_ready_t))
	# сильно изношенная техника не выйдет, пока её не отремонтируют
	if type == "mobile" and uaz_cond < 10.0:
		errs.append("УАЗ неисправен — сначала отремонтируйте машину (работа «Ремонт УАЗ»).")
	if type == "boat" and boat_cond < 10.0:
		errs.append("Лодка неисправна — сначала отремонтируйте её (работа «Ремонт лодки»).")
	# проверка существования тревожной группы
	if type == "reserve":
		for p in plans:
			if int(p.id) != exclude_id and p.type == "reserve":
				errs.append("Тревожная группа на сутки может быть только одна.")
				break
	# протяжённость маршрута
	var rinfo: Dictionary = {"path": [], "raid_time": 0.0, "unreachable": false}
	if type in ["foot", "boat", "mobile"] and not points.is_empty():
		rinfo = compute_route_info(type, points)
		var raid: float = float(rinfo.raid_time)
		if type in ["foot", "mobile"] and points.size() >= 1 and raid > 0.0 and not bool(rinfo.unreachable) and duration < raid + 10.0:
			errs.append("Маршрут длиннее смены (%s) — сократите маршрут или увеличьте продолжительность." % GameData.hours_text(raid))
		if type == "boat" and points.size() >= 2 and raid > 0.0 and duration < raid + 10.0:
			errs.append("Маршрут по реке длиннее смены (%s) — сократите маршрут или увеличьте продолжительность." % GameData.hours_text(raid))
	errs = _uniq(errs)
	var team: Dictionary = _auto_team(type, timing, commander_id, exclude_id, warns, errs)
	errs = _uniq(errs)
	return {"errors": errs, "warnings": _uniq(warns), "timing": timing, "team": team, "route": rinfo, "cycle_time": float(rinfo.raid_time)}


func _next_num_for_type(type: String, exclude_id: int) -> int:
	var mx: int = 0
	for p in plans:
		if int(p.id) == exclude_id:
			continue
		if p.type == type:
			mx = maxi(mx, int(p.get("num", 0)))
	return mx + 1


func _reset_plan_runtime(p: Dictionary) -> void:
	p.active = false
	p.finished = false
	p.started = false
	p.no_uaz = false
	p.state = "scheduled"
	p.pos = MapData.OUTPOST
	p.path = []
	p.path_i = 0
	p.run_seq = []
	p.run_idx = 1
	p.run_dir = 1
	p.boat_s = 0.0
	p.boat_target_s = 0.0
	p.target_vid = -1
	p.pursuit_kind = ""
	p.last_tgt = Vector2(-99, -99)
	p.manual_target = Vector2.ZERO
	p.manual_alert = -1
	p.search_until = -1.0
	p.search_center = Vector2.ZERO
	p.stun_until = -1.0
	p.finished_at = -1.0
	p.commander_lost = false


func save_plan(existing_id: int, type: String, points: Array, start: float, duration: float, commander_id: int) -> Dictionary:
	points = snap_points(type, points)
	var draft: Dictionary = compute_plan_draft(type, points, start, duration, commander_id, existing_id)
	if draft.errors.size() > 0:
		return draft
	var timing: Dictionary = draft.timing
	var team: Dictionary = draft.team
	var p: Dictionary = {}
	if existing_id >= 0:
		p = plan_by_id(existing_id)
		if p.is_empty():
			return draft
	else:
		p = {}
		p.id = next_plan_id
		next_plan_id += 1
	p.type = type
	p.points = points.duplicate()
	p.start = start
	p.duration = duration
	p.commander_id = int(team.commander_id)
	p.member_ids = team.member_ids.duplicate()
	p.dog = bool(team.dog)
	p.driver = bool(team.driver)
	p.motorist = bool(team.motorist)
	p.work_start = float(timing.work_start)
	p.service_end = float(timing.service_end)
	p.busy_start = float(timing.busy_start)
	p.busy_end = float(timing.busy_end)
	p.travel_out = float(timing.travel_out)
	p.travel_back = float(timing.travel_back)
	p.cycle_time = float(draft.cycle_time)
	if type == "reserve":
		p.num = 0
		p.label = "Тревожная группа"
	else:
		p.num = int(p.get("num", 0)) if existing_id >= 0 else _next_num_for_type(type, existing_id)
		p.label = "%s №%d" % [GameData.PATROL_TYPES[type].short, int(p.num)]
	_reset_plan_runtime(p)
	if existing_id < 0:
		plans.append(p)
	log_msg("Наряд «%s» включён в план на сутки." % p.label, "muted")
	return draft


func delete_plan(pid: int) -> void:
	for i in range(plans.size()):
		if int(plans[i].id) == pid:
			var lbl: String = plans[i].label
			plans.remove_at(i)
			log_msg("Наряд «%s» исключён из плана." % lbl, "muted")
			return


func plan_people(p: Dictionary) -> Array:
	var ids: Array = []
	if int(p.commander_id) >= 0:
		ids.append(int(p.commander_id))
	for sid in p.member_ids:
		ids.append(int(sid))
	return ids


func plan_people_count(p: Dictionary) -> int:
	return plan_people(p).size()


func plan_brief(p: Dictionary) -> String:
	var cmd: String = soldier_name(int(p.commander_id))
	return "Командир: %s · %s" % [cmd, GameData.plural(plan_people_count(p), "человек", "человека", "человек")]


func plan_time_text(p: Dictionary) -> String:
	if p.type == "reserve":
		return "дежурство с 06:00 до 06:00"
	if p.type in ["secret", "kpp"]:
		return "на позиции %s–%s · выход %s" % [clock_str(float(p.start)), clock_str(float(p.service_end)), clock_str(float(p.work_start))]
	return "выход %s · смена до %s" % [clock_str(float(p.work_start)), clock_str(float(p.service_end))]


func format_schedule(timing: Dictionary, type: String) -> String:
	if type == "reserve":
		return "Дежурство в расположении заставы с 06:00 до 06:00. Выезд — по вашему приказу."
	var parts: Array = []
	if type in ["secret", "kpp"]:
		parts.append("Выход с заставы: %s" % clock_str(float(timing.work_start)))
		parts.append("На позиции: %s–%s" % [clock_str(float(timing.work_start) + float(timing.travel_out)), clock_str(float(timing.service_end))])
		parts.append("Возвращение: ~%s" % clock_str(float(timing.busy_end)))
	else:
		parts.append("Выход: %s" % clock_str(float(timing.work_start)))
		parts.append("Окончание смены: %s" % clock_str(float(timing.service_end)))
	return " · ".join(parts)


# ================================================================ начало исполнения

func start_day() -> void:
	if mode != "planning":
		return
	mode = "execution"
	day_time = 0.0
	speed = 0
	alerts = []
	traces = []
	messages = []
	day_events = []
	day_results = []
	pause_pending = false
	start_rating_today = rating
	day_stats = _empty_stats()
	order_failed = false
	next_alert_id = 1
	for p in plans:
		_reset_plan_runtime(p)
	for v in violators:
		v.state = "pending"
		v.path = []
		v.path_i = 0
		v.pos = v.spawn_pos
		v.crossed = false
		v.cross_pos = Vector2.ZERO
		v.spotted = false
		v.rush = false
		v.trace_next = 0
		v.dir = 1
		v.result = ""
		v.result_text = ""
		v.points = 0
		v.caught_by = ""
		v.caught_t = -1.0
		v.dwell_until = 0.0
		v.loot_rub = 0
		v.loot_kg = 0.0
		if v.type == "poachers":
			v.boat_s = map.river_len - 0.25
			v.pos = map.river_pos(v.boat_s)
	for fa in false_alarm_schedule:
		fa.fired = false
	add_msg_only("Сутки начались. Застава приступила к охране участка.")
	add_msg_only("Погода: %s. %s" % [weather_info().name, weather_info().hint])
	add_msg_only("Приказ дня: сектор №%d на особом контроле." % priority_sector)
	for e in events_today:
		var k: String = str(e.get("kind", "warn"))
		if k not in ["warn", "bad", "good", "info", "alarm", "muted"]:
			k = "warn"
		add_msg_only("Событие дня: " + str(e.text), k)


func add_msg_only(text: String, kind: String = "info") -> void:
	messages.append({"id": next_msg_id, "t": day_time, "clock": clock_str(), "text": text, "kind": kind})
	next_msg_id += 1


func advance(dt: float) -> void:
	if mode != "execution":
		return
	dt = clampf(dt, 0.0001, 1.0)
	day_time += dt
	if day_time >= DAY_LEN:
		day_time = DAY_LEN
		_spawn_due()
		_finish_day()
		return
	_spawn_due()
	_start_due_plans()
	_check_events()
	_update_fatigue(dt)
	_update_works()
	_update_violators(dt)
	_update_plans(dt)
	_sync_alerts()
	_check_detection()
	_check_encounters()
	if day_time >= DAY_LEN:
		_finish_day()


func _check_events() -> void:
	if inspection_pending and not inspection_done and day_time >= inspection_time:
		_run_inspection()
	# дневное событие с выбором
	if GameData.WAVE5_ENABLED and not midday_plan.is_empty() and not choice_pending and day_time >= choice_time and unhandled_alerts().is_empty():
		var mid: String = midday_plan
		midday_plan = ""
		if mid == "civilian_ksp" and int(day_stats.detained) >= 1 and rng.randf() < 0.5:
			mid = "detained_talks"
		var evm: Dictionary = _make_event(mid)
		if not evm.is_empty():
			pending_choice = evm
			choice_pending = true
			pause_pending = true


func _run_inspection() -> void:
	inspection_done = true
	var cnt: int = 0
	for p in plans:
		if p.type == "reserve":
			continue
		if not p.active or p.finished:
			continue
		if p.state in ["route", "route_to_post", "post", "manual", "pursuit", "search"]:
			cnt += 1
	var cnt_txt: String = GameData.plural(cnt, "наряд", "наряда", "нарядов")
	if cnt >= 2:
		_apply_points(5, "Инспекция комендатуры пройдена: на участке %s (+5)" % cnt_txt)
		log_msg("Инспекция комендатуры: на участке несут службу %s — замечаний нет (+5 к оценке)." % cnt_txt, "good")
	else:
		_apply_points(-5, "Инспекция комендатуры: на участке всего %s (−5)" % cnt_txt)
		log_msg("Инспекция комендатуры: на участке всего %s — служба организована плохо (−5 к оценке)." % cnt_txt, "bad")


func _spawn_due() -> void:
	for fa in false_alarm_schedule:
		if not fa.fired and day_time >= float(fa.t):
			fa.fired = true
			_raise_sensor_alert(int(fa.sensor), true)
	for v in violators:
		if v.state == "pending" and day_time >= float(v.spawn_time):
			if v.type == "poachers":
				v.state = "moving"
				v.dir = 1
				v.pos = map.river_pos(float(v.boat_s))
			else:
				v.state = "moving"
				v.path = v.plan_path.duplicate()
				v.path_i = 0
				v.pos = v.spawn_pos


func _start_due_plans() -> void:
	for p in plans:
		if p.state == "scheduled" and day_time >= float(p.work_start):
			_begin_plan(p)


func _begin_plan(p: Dictionary) -> void:
	p.active = true
	p.finished = false
	p.started = true
	p.pos = MapData.OUTPOST
	log_msg("Наряд «%s» приступил к выполнению задачи." % p.label, "muted")
	if p.type == "reserve":
		p.state = "reserve_idle"
		return
	if p.type == "mobile":
		uaz_used_today = true
		if uaz_cond < 40.0 and rng.randf() < (40.0 - uaz_cond) * 0.008:
			uaz_cond = 15.0
			p.no_uaz = true
			log_msg("УАЗ заглох — мобильный дозор «%s» выходит пешком." % p.label, "bad")
	if p.type == "boat":
		boat_used_today = true
		if boat_cond < 40.0 and rng.randf() < (40.0 - boat_cond) * 0.008:
			boat_cond = 15.0
			log_msg("Моторная лодка не заводится — лодочный дозор «%s» не вышел." % p.label, "bad")
			p.started = false
			_finish_plan(p, true)
			return
		p.state = "route"
		p.run_seq = p.points.duplicate()
		p.boat_s = map.river_project(p.run_seq[0])
		p.pos = map.river_pos(p.boat_s)
		p.run_idx = 1
		p.run_dir = 1
		if p.run_seq.size() < 2:
			p.run_idx = 0
		p.boat_target_s = map.river_project(p.run_seq[p.run_idx])
		return
	if p.type in ["foot", "mobile"]:
		p.state = "route"
		p.run_seq = [MapData.OUTPOST]
		for pt in p.points:
			p.run_seq.append(pt)
		p.run_idx = 1
		p.run_dir = 1
		p.path = map.find_path(p.pos, p.run_seq[1], _plan_ground_mode(p))
		p.path_i = 0
		if p.path.is_empty():
			# защита от недостижимой точки (например, из-за реки): наряд не «зависает» на заставе
			log_msg("Наряд «%s» не может выйти на маршрут: нет прохода к точке." % p.label, "bad")
			_finish_plan(p, true)
		return
	p.state = "route_to_post"
	p.path = map.find_path(MapData.OUTPOST, p.points[0], "foot")
	p.path_i = 0
	if p.path.is_empty():
		log_msg("Наряд «%s» не может занять позицию: нет прохода к месту." % p.label, "bad")
		_finish_plan(p, true)


func _finish_plan(p: Dictionary, quiet: bool = false) -> void:
	if p.finished:
		return
	var was_active: bool = p.active
	p.finished = true
	p.active = false
	p.state = "finished"
	p.finished_at = day_time
	p.target_vid = -1
	p.pursuit_kind = ""
	if not quiet and was_active:
		log_msg("Наряд «%s» завершил смену и убыл в расположение." % p.label, "muted")


func _duty_rate(p: Dictionary) -> float:
	match p.type:
		"foot":
			return 1.75
		"mobile":
			return 1.25
		"secret":
			return 1.0
		"kpp":
			return 1.1
		"boat":
			return 1.4
		"reserve":
			return 0.1 if p.state == "reserve_idle" else 1.6
	return 1.0


func _update_fatigue(dt: float) -> void:
	var h: float = dt / 60.0
	var rest_rate: float = -3.75 if has_upgrade("better_food") else -3.0
	for s in soldiers:
		if s.status != "ok":
			continue
		var rate: float = rest_rate
		for p in plans:
			if not p.active or p.finished:
				continue
			if day_time < float(p.work_start) or day_time >= float(p.service_end):
				continue
			if int(p.commander_id) != int(s.id) and not p.member_ids.has(int(s.id)):
				continue
			rate = _duty_rate(p)
			break
		s.fatigue = clampf(float(s.fatigue) + rate * h, 0.0, 100.0)


func _has_plan_type(t: String, exclude_id: int = -1) -> bool:
	for p in plans:
		if p.type == t and int(p.id) != exclude_id:
			return true
	return false


## Идёт ли сейчас смена мобильного дозора (УАЗ занят).
func _mobile_active() -> bool:
	for p in plans:
		if p.type == "mobile" and p.active and not p.finished:
			return true
	return false


func _plan_ground_mode(p: Dictionary) -> String:
	# мобильный дозор едет на УАЗ (пока машина не в ремонте и не заглохла)
	if p.type == "mobile":
		if bool(p.get("no_uaz", false)):
			return "foot"
		return "uaz" if day_time >= uaz_ready_t else "foot"
	# пока УАЗ в ремонте, сильно изношен или занят мобильным дозором, тревожная группа выходит пешком
	if p.type == "reserve" and p.driver and day_time >= uaz_ready_t and uaz_cond >= 30.0 and not _mobile_active():
		uaz_used_today = true
		return "uaz"
	return "foot"


func _plan_speed_at(p: Dictionary, pos: Vector2, mode: String) -> float:
	var ff: float = 1.0 - 0.13 * _plan_avg_fatigue(p) / 100.0
	if mode == "uaz":
		return maxf(map.uaz_speed_at(pos) * ff * _tech_factor(uaz_cond) * (1.0 + float(modifiers.get("speed", 0.0))), 0.04)
	var base: float = MapData.FOOT_BASE_SPEED
	if p.type == "reserve":
		base = 0.15
	elif p.state == "pursuit":
		base *= 2.0       # преследование бегом
	elif p.state == "manual":
		base *= 1.45      # выдвижение ускоренным шагом
	elif p.state == "retreat":
		base *= 1.30
	return maxf(base * map.foot_factor(pos) * ff * (1.0 + float(modifiers.get("speed", 0.0))), 0.02)


func _move_plan_path(p: Dictionary, dt: float, mode: String) -> void:
	var rem: float = dt
	var guard: int = 0
	while rem > 0.00001 and p.path_i < p.path.size() and guard < 80:
		guard += 1
		var tgt: Vector2 = p.path[p.path_i]
		var d: float = (p.pos as Vector2).distance_to(tgt)
		if d < 0.0005:
			p.pos = tgt
			p.path_i += 1
			continue
		var sp: float = _plan_speed_at(p, p.pos, mode)
		var step: float = sp * rem
		if step >= d:
			p.pos = tgt
			rem -= d / sp
			p.path_i += 1
		else:
			p.pos = (p.pos as Vector2) + (tgt - p.pos) / d * step
			rem = 0.0


func _foot_route_arrive(p: Dictionary) -> void:
	var n: int = p.run_seq.size()
	var nxt: int = int(p.run_idx) + int(p.run_dir)
	if nxt >= n:
		p.run_dir = -1
		nxt = int(p.run_idx) - 1
	if nxt < 0:
		p.run_dir = 1
		nxt = int(p.run_idx) + 1
	p.run_idx = nxt
	p.path = map.find_path(p.pos, p.run_seq[p.run_idx], _plan_ground_mode(p))
	p.path_i = 0
	if p.path.is_empty():
		log_msg("Наряд «%s» не может продолжить маршрут и убывает на заставу." % p.label, "bad")
		_finish_plan(p, true)


func _move_boat_route(p: Dictionary, dt: float) -> void:
	var diff: float = float(p.boat_target_s) - float(p.boat_s)
	var step: float = boat_speed() * dt
	if absf(diff) <= step:
		p.boat_s = p.boat_target_s
		p.pos = map.river_pos(float(p.boat_s))
		var n: int = p.run_seq.size()
		var nxt: int = int(p.run_idx) + int(p.run_dir)
		if nxt >= n:
			p.run_dir = -1
			nxt = int(p.run_idx) - 1
		if nxt < 0:
			p.run_dir = 1
			nxt = int(p.run_idx) + 1
		p.run_idx = nxt
		p.boat_target_s = map.river_project(p.run_seq[p.run_idx])
	else:
		p.boat_s = float(p.boat_s) + signf(diff) * step
		p.pos = map.river_pos(float(p.boat_s))


func _move_boat_manual(p: Dictionary, dt: float) -> void:
	var diff: float = float(p.boat_target_s) - float(p.boat_s)
	var step: float = boat_speed() * dt
	if absf(diff) <= step:
		p.boat_s = p.boat_target_s
	else:
		p.boat_s = float(p.boat_s) + signf(diff) * step
	p.pos = map.river_pos(float(p.boat_s))


func _manual_arrived(p: Dictionary) -> bool:
	if p.type == "boat":
		return absf(float(p.boat_s) - float(p.boat_target_s)) < 0.03
	return int(p.path_i) >= p.path.size()


func _update_plans(dt: float) -> void:
	for p in plans:
		if not p.active or p.finished:
			continue
		if day_time >= float(p.service_end) and p.state in ["route", "post", "route_to_post", "manual", "search", "reserve_idle"]:
			_finish_plan(p)
			continue
		match p.state:
			"route":
				if p.type == "boat":
					_move_boat_route(p, dt)
				else:
					_move_plan_path(p, dt, _plan_ground_mode(p))
					if int(p.path_i) >= p.path.size():
						_foot_route_arrive(p)
			"route_to_post":
				_move_plan_path(p, dt, "foot")
				if int(p.path_i) >= p.path.size():
					p.state = "post"
					p.pos = p.points[0]
			"post":
				pass
			"reserve_idle":
				pass
			"manual":
				if p.type == "boat":
					_move_boat_manual(p, dt)
				else:
					_move_plan_path(p, dt, _plan_ground_mode(p))
				if _manual_arrived(p):
					_manual_arrive(p)
			"search":
				if day_time >= float(p.search_until):
					_search_finish(p)
			"return":
				_move_plan_path(p, dt, _plan_ground_mode(p))
				if int(p.path_i) >= p.path.size():
					if p.type == "reserve":
						p.state = "reserve_idle"
					else:
						_finish_plan(p)
			"retreat":
				_move_plan_path(p, dt, _plan_ground_mode(p))
				if int(p.path_i) >= p.path.size():
					if p.type == "reserve":
						p.state = "reserve_idle"
					else:
						_finish_plan(p)
			"pursuit":
				_update_pursuit(p, dt)
			_:
				pass


func _manual_arrive(p: Dictionary) -> void:
	p.path = []
	p.path_i = 0
	if int(p.manual_alert) >= 0:
		var a: Dictionary = alert_by_id(int(p.manual_alert))
		p.search_center = p.pos
		var need_search: bool = true
		if not a.is_empty() and a.kind in ["visual", "escape"]:
			need_search = false
		if need_search:
			p.state = "search"
			p.search_until = day_time + 10.0
			log_msg("Наряд «%s» прибыл в район тревоги и осматривает участок." % p.label, "info")
			return
	_resume_plan(p)


func _search_finish(p: Dictionary) -> void:
	log_msg("Наряд «%s» завершил осмотр: никого не обнаружено." % p.label, "muted")
	var a: Dictionary = alert_by_id(int(p.manual_alert))
	if not a.is_empty() and bool(a.get("false_alarm", false)):
		day_stats.false_searches += 1
	p.manual_alert = -1
	_resume_plan(p)


func _resume_plan(p: Dictionary) -> void:
	p.target_vid = -1
	p.pursuit_kind = ""
	p.manual_alert = -1
	p.search_until = -1.0
	p.path = []
	p.path_i = 0
	if day_time >= float(p.service_end) and p.type != "reserve":
		_finish_plan(p)
		return
	if p.type == "reserve":
		if day_time >= float(p.service_end):
			_finish_plan(p)
			return
		p.state = "return"
		p.path = map.find_path(p.pos, MapData.OUTPOST, _plan_ground_mode(p))
		p.path_i = 0
		return
	if p.type == "boat":
		p.state = "route"
		var best_i: int = 0
		var best_d: float = INF
		for i in range(p.points.size()):
			var d: float = (p.pos as Vector2).distance_to(p.points[i])
			if d < best_d:
				best_d = d
				best_i = i
		var n: int = p.run_seq.size()
		var nxt: int = best_i + 1
		if nxt >= n:
			nxt = maxi(0, best_i - 1)
		p.run_idx = nxt
		p.run_dir = 1
		p.boat_s = map.river_project(p.pos)
		p.boat_target_s = map.river_project(p.run_seq[p.run_idx])
		return
	if p.type in ["foot", "mobile"]:
		p.state = "route"
		var bi: int = 0
		var bd: float = INF
		for i in range(p.run_seq.size()):
			var d2: float = (p.pos as Vector2).distance_to(p.run_seq[i])
			if d2 < bd:
				bd = d2
				bi = i
		var n2: int = p.run_seq.size()
		var nx: int = bi + 1
		p.run_dir = 1
		if nx >= n2:
			p.run_dir = -1
			nx = maxi(0, bi - 1)
		p.run_idx = nx
		p.path = map.find_path(p.pos, p.run_seq[p.run_idx], _plan_ground_mode(p))
		p.path_i = 0
		if p.path.is_empty():
			log_msg("Наряд «%s» не может вернуться на маршрут и убывает на заставу." % p.label, "bad")
			_finish_plan(p, true)
		return
	# секрет / КПП
	if (p.pos as Vector2).distance_to(p.points[0]) < 0.3:
		p.state = "post"
		p.pos = p.points[0]
	else:
		p.state = "route_to_post"
		p.path = map.find_path(p.pos, p.points[0], "foot")
		p.path_i = 0
		if p.path.is_empty():
			log_msg("Наряд «%s» не может вернуться на позицию и убывает на заставу." % p.label, "bad")
			_finish_plan(p, true)


func _update_pursuit(p: Dictionary, dt: float) -> void:
	if day_time < float(p.stun_until):
		return
	var v: Dictionary = violator_by_id(int(p.target_vid))
	if v.is_empty() or not _v_is_active(v):
		_resume_plan(p)
		return
	if p.type == "boat":
		if v.type != "poachers":
			_resume_plan(p)
			return
		p.boat_target_s = map.river_project(v.pos)
		_move_boat_manual(p, dt)
		return
	var tgt: Vector2 = v.pos
	if tgt.y < 2.15:
		tgt.y = 2.15   # границу не пересекаем
	if int(p.path_i) >= p.path.size() or (p.last_tgt as Vector2).distance_to(tgt) > 1.0:
		p.last_tgt = tgt
		p.path = map.find_path(p.pos, tgt, _plan_ground_mode(p))
		p.path_i = 0
	_move_plan_path(p, dt, _plan_ground_mode(p))


# ================================================================ приказы

func order_pursue(pid: int, vid: int, kind: String) -> bool:
	var p: Dictionary = plan_by_id(pid)
	if p.is_empty() or not p.active or p.finished:
		return false
	var v: Dictionary = violator_by_id(vid)
	if v.is_empty() or not _v_is_active(v):
		return false
	if p.type == "boat" and v.type != "poachers":
		return false
	p.state = "pursuit"
	p.target_vid = vid
	p.pursuit_kind = kind
	p.manual_alert = -1
	p.search_until = -1.0
	p.last_tgt = Vector2(-99, -99)
	p.path = []
	p.path_i = 0
	if p.type == "boat":
		p.boat_target_s = map.river_project(v.pos)
	return true


func order_move(pid: int, tile: Vector2, alert_id: int = -1) -> bool:
	var p: Dictionary = plan_by_id(pid)
	if p.is_empty() or not p.active or p.finished:
		return false
	if not p.state in ["route", "post", "manual", "search", "reserve_idle", "pursuit"]:
		return false
	var target: Vector2 = tile
	if p.type == "boat":
		if map.dist_to_river(tile) > 2.5:
			return false
		p.boat_target_s = map.river_project(tile)
		target = map.river_pos(float(p.boat_target_s))
	else:
		if not map.in_bounds(tile) or map.terrain_at(tile) == MapData.Terrain.WATER:
			return false
		# привязка к клеткам: наземный наряд выдвигается в центр выбранной клетки
		target = MapData.snap_cell(tile)
		if target.y < 2.45:
			return false   # севернее границы приказ не отдаём
	p.state = "manual"
	p.target_vid = -1
	p.pursuit_kind = ""
	p.manual_target = target
	p.manual_alert = alert_id
	p.search_until = -1.0
	p.path = []
	p.path_i = 0
	if p.type != "boat":
		p.path = map.find_path(p.pos, target, _plan_ground_mode(p))
		p.path_i = 0
		if p.path.is_empty():
			return false
	return true


func return_to_task(pid: int) -> void:
	var p: Dictionary = plan_by_id(pid)
	if p.is_empty() or not p.active or p.finished:
		return
	if p.state in ["manual", "search", "pursuit", "return"]:
		_resume_plan(p)


func dispatch_plan(pid: int, alert: Dictionary) -> bool:
	var p: Dictionary = plan_by_id(pid)
	if p.is_empty() or not p.active or p.finished:
		return false
	var ok: bool = false
	var short_title: String = alert.title.to_lower()
	if alert.kind == "visual":
		var v: Dictionary = violator_by_id(int(alert.violator_id))
		if not v.is_empty() and _v_is_active(v) and not (p.type == "boat" and v.type != "poachers"):
			ok = order_pursue(pid, int(v.id), "visual")
		else:
			ok = order_move(pid, alert.pos, int(alert.id))
	elif alert.kind == "trace":
		var v2: Dictionary = violator_by_id(int(alert.violator_id))
		var can_track: bool = bool(alert.get("track_ok", false)) and not v2.is_empty() and _v_is_active(v2) and p.type != "boat"
		# по следу вооружённой группы пеший наряд идёт только до места следов (нужен резерв)
		if can_track and v2.type == "armed" and p.type != "reserve":
			can_track = false
		if can_track:
			ok = order_pursue(pid, int(v2.id), "track")
		else:
			ok = order_move(pid, alert.pos, int(alert.id))
	else:
		ok = order_move(pid, alert.pos, int(alert.id))
	if ok:
		alert.handled = true
		alert.taken_by = p.label
		var what: String = "к месту тревоги"
		if alert.kind == "visual":
			what = "на перехват нарушителя"
		elif alert.kind == "trace":
			what = "по следу" if alert.get("track_ok", false) and p.type != "boat" else "к месту обнаружения следов"
		log_msg("Наряд «%s» выдвинут %s." % [p.label, what], "info")
	return ok


func _eta_estimate(p: Dictionary, pos: Vector2) -> float:
	if p.type == "boat":
		return absf(map.river_project(pos) - float(p.boat_s)) / boat_speed()
	if p.type == "reserve":
		if p.driver:
			return (p.pos as Vector2).distance_to(pos) / 0.33 + 2.0
		return (p.pos as Vector2).distance_to(pos) / 0.13 + 2.0
	return (p.pos as Vector2).distance_to(pos) / 0.105 + 2.0


func find_responders(alert: Dictionary) -> Array:
	var entries: Array = []
	var v: Dictionary = violator_by_id(int(alert.violator_id)) if int(alert.violator_id) >= 0 else {}
	for p in plans:
		if not p.active or p.finished:
			continue
		if not p.state in ["route", "post", "manual", "search", "reserve_idle"]:
			continue
		if p.type == "boat":
			if v.is_empty() or v.type != "poachers":
				continue
		if alert.kind == "trace" and p.type == "boat":
			continue
		var eta: float = _eta_estimate(p, alert.pos)
		entries.append({"plan": p, "eta": eta})
	entries.sort_custom(func(a, b): return float(a.eta) < float(b.eta))
	var out: Array = []
	for e in entries:
		out.append(e.plan)
	return out


func plan_status_text(p: Dictionary) -> String:
	match p.state:
		"scheduled":
			if p.type == "reserve":
				return "Ожидает начала суток"
			return "Ожидает выхода (%s)" % clock_str(float(p.work_start))
		"route":
			if p.type == "boat":
				return "Патрулирует реку"
			if p.type == "foot":
				return "На маршруте"
			return "Выдвигается на позицию"
		"route_to_post":
			return "Выдвигается на позицию"
		"post":
			return "Наблюдает с позиции" if p.type == "secret" else "Контролирует дорогу"
		"reserve_idle":
			return "В резерве, в расположении"
		"manual":
			return "Выдвинут по тревоге" if p.type != "reserve" else "Выдвинута к месту тревоги"
		"pursuit":
			return "Идёт по следу" if p.pursuit_kind == "track" else "Преследует нарушителя"
		"search":
			return "Осматривает район тревоги"
		"return":
			return "Возвращается на заставу"
		"retreat":
			return "Отходит к заставе после боя"
		"finished":
			return "Задача выполнена"
	return ""


# ================================================================ нарушители

func _v_is_active(v: Dictionary) -> bool:
	return v.state in ["moving", "fleeing", "looting", "returning"]


func _v_speed_at(v: Dictionary, pos: Vector2) -> float:
	var info: Dictionary = GameData.VIOLATORS[v.type]
	if v.type == "car":
		# машина быстро идёт по тракту и заметно медленнее — по бездорожью
		var road_f: float = clampf(map.uaz_speed_at(pos) / MapData.UAZ_ROAD_SPEED, 0.0, 1.0)
		return float(info.base_speed) * (0.4 + 0.6 * road_f)
	var sp: float = float(info.base_speed) * map.foot_factor(pos)
	if v.state == "fleeing":
		sp *= float(info.flee_mult)
	elif v.rush:
		sp *= 1.2
	return sp


func _move_v(v: Dictionary, dt: float) -> void:
	var rem: float = dt
	var guard: int = 0
	while rem > 0.00001 and int(v.path_i) < v.path.size() and guard < 80:
		guard += 1
		var tgt: Vector2 = v.path[v.path_i]
		var d: float = (v.pos as Vector2).distance_to(tgt)
		if d < 0.0005:
			v.pos = tgt
			v.path_i += 1
			continue
		var sp: float = _v_speed_at(v, v.pos)
		var step: float = sp * rem
		if step >= d:
			v.pos = tgt
			rem -= d / sp
			v.path_i += 1
		else:
			v.pos = (v.pos as Vector2) + (tgt - v.pos) / d * step
			rem = 0.0


func _update_violators(dt: float) -> void:
	for v in violators:
		if not _v_is_active(v):
			continue
		if v.type == "poachers":
			_update_poacher(v, dt)
			continue
		if v.state == "looting":
			if day_time >= float(v.dwell_until) and v.type == "decoy":
				_start_flee_to(v, Vector2(clampf((v.pos as Vector2).x, 1.0, 31.0), 0.25))
			continue
		var old_y: float = (v.pos as Vector2).y
		_move_v(v, dt)
		if v.state == "moving" and not v.crossed and old_y < MapData.KSP_Y and (v.pos as Vector2).y >= MapData.KSP_Y:
			_on_cross_ksp(v)
		if v.state == "moving" and v.trace_pts.size() > 0 and int(v.trace_next) < v.trace_pts.size():
			var progress: float = _path_progress(v.path, int(v.path_i), v.pos)
			while int(v.trace_next) < v.trace_pts.size() and progress >= float(v.trace_pts[int(v.trace_next)].dist):
				var tp: Vector2 = v.trace_pts[int(v.trace_next)].pt
				traces.append({"pos": tp, "t": day_time, "vid": int(v.id), "kind": "step", "discovered": false})
				v.trace_next = int(v.trace_next) + 1
		if int(v.path_i) >= v.path.size():
			_on_path_finished(v)


func _update_poacher(v: Dictionary, dt: float) -> void:
	var info: Dictionary = GameData.VIOLATORS[v.type]
	var s_max: float = map.river_len - 0.25
	match v.state:
		"moving":
			var step: float = float(info.base_speed) * dt
			v.boat_s = maxf(float(v.boat_s) - step, float(v.loot_s))
			v.pos = map.river_pos(float(v.boat_s))
			if float(v.boat_s) <= float(v.loot_s) + 0.001:
				v.state = "looting"
				v.pos = map.river_pos(float(v.loot_s))
				v.dwell_until = day_time + rng.randf_range(80.0, 110.0)
		"looting":
			if day_time >= float(v.dwell_until):
				v.state = "returning"
				v.rush = false
		"returning":
			v.boat_s = minf(float(v.boat_s) + float(info.base_speed) * dt, s_max)
			v.pos = map.river_pos(float(v.boat_s))
			if float(v.boat_s) >= s_max - 0.01:
				_escape(v, "Браконьеры ушли вниз по реке с уловом.")
		"fleeing":
			v.boat_s = minf(float(v.boat_s) + float(info.base_speed) * float(info.flee_mult) * dt, s_max)
			v.pos = map.river_pos(float(v.boat_s))
			if float(v.boat_s) >= s_max - 0.01:
				_escape(v, "Браконьеры скрылись вниз по реке, бросив снасти.")


func _on_path_finished(v: Dictionary) -> void:
	if v.state == "fleeing":
		if v.type == "decoy":
			_escape(v, "Отвлекающая группа скрылась за границей.")
		else:
			_escape(v, _flee_text(v))
	elif v.state == "moving":
		if v.type == "decoy":
			v.state = "looting"
			v.dwell_until = day_time + 10.0
		else:
			if v.type == "armed":
				# оборудованный рубеж прикрытия может отбросить группу от узла связи
				var repel_chance: float = clampf((line_ready - 40.0) / 60.0, 0.0, 1.0)
				if repel_chance > 0.0 and rng.randf() < repel_chance:
					_escape_repelled(v)
					return
			_escape(v, _reached_text(v))


func _reached_text(v: Dictionary) -> String:
	match v.type:
		"lone":
			return "Нарушитель-одиночка пересёк участок и скрылся в глубине района."
		"contraband":
			return "Контрабандисты доставили груз в тайник в селе Верхнем."
		"drugs":
			return "Курьеры с наркотиками передали груз связному у тракта."
		"armed":
			return "Вооружённая группа вышла к узлу связи — диверсия совершена!"
		"car":
			return "Автомобиль-нарушитель прорвался в село Верхнее с контрабандой."
	return "Нарушитель скрылся."


func _flee_text(v: Dictionary) -> String:
	match v.type:
		"lone":
			return "Нарушитель-одиночка скрылся, уклонившись от преследования."
		"contraband":
			return "Контрабандисты скрылись, бросив часть груза."
		"drugs":
			return "Курьеры с наркотиками скрылись от преследования."
		"armed":
			return "Вооружённая группа отступила за границу."
		"car":
			return "Автомобиль-нарушитель развернулся и ушёл за границу."
	return "Нарушитель скрылся."


func _on_cross_ksp(v: Dictionary) -> void:
	v.crossed = true
	v.cross_pos = Vector2((v.pos as Vector2).x, MapData.KSP_Y)
	# автомобиль идёт по тракту и следов на КСП не оставляет;
	# на выветренной полосе (свежесть < 35) следы тоже не читаются
	if v.type != "car" and ksp_fresh >= 35.0:
		traces.append({"pos": v.cross_pos, "t": day_time, "vid": int(v.id), "kind": "ksp", "discovered": false, "good_profile": ksp_profile >= 45.0})
	var best_s: int = -1
	var best_d: float = 999.0
	for i in range(MapData.SENSORS_X.size()):
		var d: float = absf((v.cross_pos as Vector2).x - float(MapData.SENSORS_X[i]))
		if d < best_d:
			best_d = d
			best_s = i
	if best_s >= 0 and best_s != disabled_sensor and best_d <= MapData.SENSOR_RADIUS:
		var prob: float = 0.88
		if v.type in ["lone", "armed"]:
			prob = 0.72
		elif v.type == "decoy":
			prob = 1.0
		elif v.type == "car":
			prob = 0.96
		if rng.randf() < prob:
			_raise_sensor_alert(best_s, false, (v.cross_pos as Vector2).x)


func _start_flee_to(v: Dictionary, target_pos: Vector2 = Vector2(-1.0, -1.0)) -> void:
	if v.type == "poachers":
		v.state = "fleeing"
		return
	if v.type == "car":
		return   # машина не сворачивает с тракта
	var p: Vector2 = v.pos
	var cands: Array = []
	# желательное направление (если задано) — первым
	if target_pos.x >= 0.0:
		var pref := _nearest_land(Vector2(clampf(target_pos.x, 0.6, 31.4), clampf(target_pos.y, 0.3, 19.7)))
		if pref.x >= 0.0:
			cands.append(pref)
	var raw: Array = [
		Vector2(p.x, 0.25), Vector2(p.x, 19.75), Vector2(0.25, p.y), Vector2(31.75, p.y),
	]
	var sorted: Array = []
	for c in raw:
		var land: Vector2 = _nearest_land(c)
		if land.x < 0.0:
			continue
		var score: float = p.distance_to(land)
		if c.y > p.y + 0.1 and c.x < p.x - 0.1:
			score += 4.0   # вглубь участка — в последнюю очередь
		sorted.append([score, land])
	# на север (через границу) — всегда предпочтительнее, если достижим
	var north_land: Vector2 = _nearest_land(Vector2(p.x, 0.25))
	if north_land.x >= 0.0:
		sorted.append([p.distance_to(north_land) - 50.0, north_land])
	sorted.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
	if v.type == "decoy" and north_land.x >= 0.0:
		cands.insert(0, north_land)
	for sc in sorted:
		cands.append(sc[1])
	var best_path: Array = []
	for c2 in cands:
		var path: Array = map.find_path(p, c2, "foot")
		if not path.is_empty() and path.size() >= 2:
			best_path = path
			break
	if best_path.is_empty():
		best_path = [p, Vector2(p.x, maxf(p.y - 0.5, 0.3))]
	v.path = best_path
	v.path_i = 0
	v.state = "fleeing"
	v.rush = false


func _nearest_land(c: Vector2, reachable_only: bool = false) -> Vector2:
	c = Vector2(clampf(c.x, 0.3, 31.7), clampf(c.y, 0.3, 19.7))
	if map.is_land(c) and (not reachable_only or not map.find_path(MapData.OUTPOST, c, "foot").is_empty()):
		return c
	for k in range(1, 14):
		var off: float = 0.35 * float(k)
		for cand in [Vector2(c.x - off, c.y), Vector2(c.x + off, c.y), Vector2(c.x, c.y - off), Vector2(c.x, c.y + off)]:
			if cand.x >= 0.3 and cand.x <= 31.7 and cand.y >= 0.3 and cand.y <= 19.7 and map.is_land(cand):
				if not reachable_only or not map.find_path(MapData.OUTPOST, cand, "foot").is_empty():
					return cand
	return Vector2(-1.0, -1.0)


func _nearest_exit(v: Dictionary) -> Vector2:
	var p: Vector2 = v.pos
	var cands: Array = [
		Vector2(clampf(p.x, 1.0, 31.0), 0.25),
		Vector2(clampf(p.x, 1.0, 31.0), 19.75),
		Vector2(0.25, clampf(p.y, 0.5, 19.5)),
		Vector2(31.75, clampf(p.y, 0.5, 19.5)),
	]
	if v.type == "decoy":
		return cands[0]
	var best: Vector2 = cands[0]
	var bd: float = INF
	for c in cands:
		var dist: float = p.distance_to(c)
		var tx: int = clampi(int(floor(c.x)), 0, MapData.COLS - 1)
		var ty: int = clampi(int(floor(c.y)), 0, MapData.ROWS - 1)
		if map.terrain[ty][tx] == MapData.Terrain.WATER:
			dist += 100.0
		if dist < bd:
			bd = dist
			best = c
	return best


func _trigger_flee(v: Dictionary) -> void:
	if v.type == "car":
		v.rush = true
		return
	if v.type == "poachers":
		if v.state != "fleeing":
			v.state = "fleeing"
			v.dwell_until = 0.0
		return
	if v.type == "armed" and (v.pos as Vector2).distance_to(v.goal_pos) < 4.2:
		v.rush = true
		return
	if v.state == "fleeing":
		return
	_start_flee_to(v, _nearest_exit(v))


func _escape(v: Dictionary, text: String) -> void:
	if v.result != "":
		return
	v.state = "escaped"
	v.result = "escaped"
	var info: Dictionary = GameData.VIOLATORS[v.type]
	v.points = -int(round(float(info.penalty) * penalty_mult()))
	if v.type != "decoy" and int(info.penalty) > 0:
		v.points = -maxi(1, -int(v.points))
	v.result_text = text
	if v.type != "decoy":
		_apply_points(v.points, "Упущен: %s (сектор №%d)" % [info.name, v.sector])
		day_stats.escaped += 1
		if int(v.sector) == priority_sector:
			order_failed = true
		_raise_escape_alert(v, text)
	else:
		log_msg(text, "muted")
	_close_violator_alerts(v)


## Вооружённая группа дошла до узла связи, но рубеж прикрытия её отбросил: малый штраф вместо диверсии.
func _escape_repelled(v: Dictionary) -> void:
	if v.result != "":
		return
	v.state = "escaped"
	v.result = "escaped"
	v.points = -maxi(1, int(round(6.0 * penalty_mult())))
	var txt: String = "Рубеж прикрытия не пустил вооружённую группу к узлу связи — группа отошла за границу."
	v.result_text = txt
	_apply_points(v.points, "Отбит рубежом прикрытия: Вооружённая группа (сектор №%d)" % int(v.sector))
	day_stats.escaped += 1
	if int(v.sector) == priority_sector:
		order_failed = true
	add_alert("escape", "РУБЕЖ ПРИКРЫТИЯ", txt + " Оценка: %+d." % int(v.points), v.pos, 0.7, {"violator_id": int(v.id)})
	log_msg("Тревога: " + txt, "alarm")
	_close_violator_alerts(v)


func _apply_points(pts: int, text: String) -> void:
	rating = clampf(rating + float(pts), 0.0, 100.0)
	day_events.append({"text": text, "points": pts})


# ================================================================ тревоги и донесения

func add_alert(kind: String, title: String, text: String, pos: Vector2, radius: float, extra: Dictionary = {}) -> Dictionary:
	var a := {"id": next_alert_id, "kind": kind, "title": title, "text": text, "pos": pos, "radius": radius,
		"t": day_time, "clock": clock_str(), "handled": false, "resolved": false,
		"violator_id": -1, "plan_id": -1, "false_alarm": false, "taken_by": ""}
	next_alert_id += 1
	for k in extra.keys():
		a[k] = extra[k]
	alerts.append(a)
	pause_pending = true
	return a


func _raise_sensor_alert(sidx: int, is_false: bool, cross_x: float = -1.0) -> void:
	var sx: float = float(MapData.SENSORS_X[sidx])
	var pos := Vector2(sx + rng.randf_range(-1.0, 1.0), MapData.KSP_Y + rng.randf_range(-0.1, 0.35))
	if is_false:
		pos = Vector2(sx + rng.randf_range(-2.4, 2.4), MapData.KSP_Y + rng.randf_range(-0.5, 1.5))
	elif cross_x >= 0.0:
		# датчик указывает место перехода приблизительно
		pos = Vector2(cross_x + rng.randf_range(-0.55, 0.55), MapData.KSP_Y + rng.randf_range(-0.05, 0.35))
	# точка тревоги всегда на нашем (достижимом) берегу, чтобы наряд гарантированно мог выехать
	pos = _nearest_land(pos, true)
	if pos.x < 0.0:
		pos = Vector2(float(MapData.SENSORS_X[sidx]), MapData.KSP_Y + 0.3)
	var text: String = "Сработка сигнализационного комплекса С-%d. Сектор №%d. Характер цели не установлен — требуется проверка." % [sidx + 1, sidx + 1]
	add_alert("sensor", "СРАБОТКА СИГНАЛИЗАЦИИ", text, pos, 1.25, {"false_alarm": is_false, "sensor_idx": sidx})
	log_msg("Тревога: сработка сигнализационного комплекса С-%d (сектор №%d)." % [sidx + 1, sidx + 1], "alarm")


func _raise_trace_alert(tr: Dictionary, p: Dictionary, age: float) -> void:
	var ktxt: String = "нарушен контрольно-следовый след" if tr.kind == "ksp" else "свежие следы на маршруте"
	var v: Dictionary = violator_by_id(int(tr.vid))
	var limit: float = 120.0 if p.dog else 75.0
	if weather == "rain":
		limit *= 0.6
	elif weather == "storm":
		limit *= 0.45
	elif weather in ["snow", "blizzard"]:
		limit *= 1.25
	var good_prof: bool = bool(tr.get("good_profile", true))
	if tr.kind == "ksp":
		limit *= 1.25 if good_prof else 0.8
	var track_ok: bool = age <= limit and not v.is_empty() and _v_is_active(v) and p.type != "boat"
	var dir_txt: String = "Вероятное направление — в глубину участка." if good_prof else "След смазан — направление неясно."
	var text: String = "Наряд «%s» обнаружил: %s. Свежесть следа ~%d мин. %s" % [p.label, ktxt, int(age), dir_txt]
	add_alert("trace", "ОБНАРУЖЕНЫ СЛЕДЫ", text, tr.pos, 0.95, {"violator_id": int(tr.vid), "plan_id": int(p.id), "track_ok": track_ok})
	log_msg("Наряд «%s»: обнаружены следы (свежесть ~%d мин)." % [p.label, int(age)], "alarm")


func _ensure_visual_alert(v: Dictionary, p: Dictionary) -> Dictionary:
	for a in alerts:
		if a.kind == "visual" and int(a.violator_id) == int(v.id):
			return a
	var text: String = "Наряд «%s» видит: %s" % [p.label, v.description]
	var a2: Dictionary = add_alert("visual", "ОБНАРУЖЕН НАРУШИТЕЛЬ", text, v.pos, 0.45, {"violator_id": int(v.id), "plan_id": int(p.id)})
	log_msg("Наряд «%s» обнаружил нарушителя: %s" % [p.label, GameData.VIOLATORS[v.type].name.to_lower()], "alarm")
	return a2


func _raise_escape_alert(v: Dictionary, text: String) -> void:
	var title: String = "НАРУШИТЕЛЬ УШЁЛ"
	if v.type == "armed":
		title = "ДИВЕРСИЯ НА ОБЪЕКТЕ"
	elif v.type == "poachers":
		title = "БРАКОНЬЕРЫ УШЛИ"
	elif v.type == "car":
		title = "ПРОРЫВ НА ТРАКТЕ"
	add_alert("escape", title, text + " Оценка: %+d." % int(v.points), v.pos, 0.7, {"violator_id": int(v.id)})
	log_msg("Тревога: " + text, "alarm")


func _close_violator_alerts(v: Dictionary) -> void:
	for a in alerts:
		if int(a.violator_id) == int(v.id) and not a.handled:
			a.handled = true
			a.resolved = true


func _sync_alerts() -> void:
	for a in alerts:
		if a.kind == "visual" and not a.handled:
			var v: Dictionary = violator_by_id(int(a.violator_id))
			if not v.is_empty() and _v_is_active(v):
				a.pos = v.pos


func unhandled_alerts() -> Array:
	var out: Array = []
	for a in alerts:
		if not a.handled:
			out.append(a)
	return out


# ================================================================ обнаружение

func _trace_radius(p: Dictionary) -> float:
	var base: float = {"foot": 0.80, "secret": 0.95, "kpp": 0.75, "boat": 0.95, "reserve": 0.65, "mobile": 0.70}.get(p.type, 0.75)
	if p.dog:
		base += 1.0
		for sid in plan_people(p):
			if _has_trait(soldier(int(sid)), "dog_hand"):
				base += 0.3
				break
	if _plan_has_spec(p, "следопыт"):
		base += 0.35
	if p.state == "reserve_idle":
		base *= 0.7
	base *= (1.0 - 0.25 * _plan_avg_fatigue(p) / 100.0)
	return base


const _TERRAIN_VIS := [1.0, 0.72, 0.68, 0.86, 1.05, 0.9]


func _detect_radius(p: Dictionary, v: Dictionary) -> float:
	var base: float = {"foot": 2.2, "secret": 3.0, "kpp": 1.9, "boat": 1.9, "reserve": 1.8, "mobile": 2.5}.get(p.type, 2.0)
	if p.type == "reserve" and p.state == "reserve_idle":
		base = 1.5
	if p.type == "kpp" and p.state == "post":
		base = 2.0
	var r: float = base * float(_TERRAIN_VIS[map.terrain_at(v.pos)])
	if is_night():
		r *= night_vis_factor()
	r *= float(weather_info().vis)
	r *= (0.72 + 0.07 * _plan_avg_att(p))
	r *= (1.0 - 0.30 * _plan_avg_fatigue(p) / 100.0)
	if p.type == "secret" and p.state == "post":
		r *= 1.15
	if p.dog:
		r += 0.55 * (0.8 if is_night() else 1.0)
	if p.type == "boat":
		r *= 1.15
	# мораль, черты бойцов, модификаторы суток и оборудованный рубеж прикрытия у заставы
	r *= _plan_detect_mod(p)
	if (p.pos as Vector2).distance_to(MapData.OUTPOST) <= 3.0 and line_ready > 0.0:
		r += line_ready / 100.0
	var stealth: float = float(GameData.VIOLATORS[v.type].stealth)
	if v.type == "poachers":
		if v.state == "looting":
			stealth = 1.25
		elif v.state == "fleeing":
			stealth = 0.9
	elif v.state == "fleeing":
		stealth *= 1.05
	elif v.rush:
		stealth *= 1.15
	r *= stealth
	if int(p.target_vid) == int(v.id):
		r *= 1.25
	return maxf(r, 0.35)


func _can_auto_pursue(p: Dictionary, v: Dictionary) -> bool:
	# против вооружённой группы пеший дозор сам не бросается в бой — нужен резерв или приказ
	if v.type == "armed":
		return p.type == "reserve" and p.state in ["reserve_idle", "manual", "search"] and _plan_power(p) >= 9.0
	if v.type == "car":
		# пеший нарушителя-автомобилиста не догонит: преследуют только УАЗ и резерв
		if p.type in ["mobile", "reserve"]:
			return p.state in ["route", "manual", "search", "reserve_idle"]
		return false
	match p.type:
		"foot", "mobile":
			return p.state in ["route", "manual", "search"]
		"reserve":
			return p.state in ["reserve_idle", "manual", "search"]
		"boat":
			return v.type == "poachers" and p.state in ["route", "manual", "search"]
	return false


func _check_detection() -> void:
	var trace_life: float = float(weather_info().trace_life)
	# 1. следы
	for tr in traces:
		if tr.discovered:
			continue
		var age: float = day_time - float(tr.t)
		if age > trace_life:
			continue
		for p in plans:
			if not p.active or p.finished:
				continue
			if p.state in ["return", "retreat"]:
				continue
			if (p.pos as Vector2).distance_to(tr.pos) <= _trace_radius(p):
				tr.discovered = true
				_raise_trace_alert(tr, p, age)
				break
	# 2. прямое обнаружение и осведомлённость нарушителя
	for v in violators:
		if not _v_is_active(v):
			continue
		# на сопредельной стороне (севернее линии границы) мы нарушителя не видим
		if (v.pos as Vector2).y < MapData.BORDER_Y:
			continue
		for p in plans:
			if not p.active or p.finished:
				continue
			if p.state in ["return", "retreat"]:
				continue
			var d: float = (p.pos as Vector2).distance_to(v.pos)
			if d > 12.0:
				continue
			var r: float = _detect_radius(p, v)
			if d <= r:
				if not v.spotted:
					v.spotted = true
				_ensure_visual_alert(v, p)
				if int(p.target_vid) == -1 and _can_auto_pursue(p, v):
					order_pursue(int(p.id), int(v.id), "visual")
		if v.state in ["moving", "looting"]:
			_check_violator_awareness(v)


func _check_violator_awareness(v: Dictionary) -> void:
	if v.type == "car":
		return   # машина не сворачивает с тракта
	var vinfo: Dictionary = GameData.VIOLATORS[v.type]
	var aware: float = float(vinfo.aware)
	if is_night():
		aware *= 0.68
	if weather == "fog":
		aware *= 0.70
	elif weather == "rain":
		aware *= 0.86
	elif weather == "storm":
		aware *= 0.72
	elif weather == "blizzard":
		aware *= 0.62
	if v.type == "poachers" and v.state == "looting":
		aware *= 0.85
	if v.type == "decoy" and not v.crossed:
		aware *= 0.7
	for p in plans:
		if not p.active or p.finished:
			continue
		if p.state in ["scheduled", "return", "retreat"]:
			continue
		var d: float = (p.pos as Vector2).distance_to(v.pos)
		if d > aware + 1.5:
			continue
		var vis: float = 1.0
		match p.type:
			"secret":
				vis = 0.42 if p.state == "post" else 0.8
			"kpp":
				vis = 0.65 if p.state == "post" else 0.85
			"reserve":
				vis = 0.6 if p.state == "reserve_idle" else 1.0
			"boat":
				vis = 0.85
			"foot":
				vis = 1.0
			"mobile":
				vis = 1.15   # шумную машину замечают издалека
		if int(p.target_vid) == int(v.id):
			vis = 1.0
		if d <= aware * vis:
			_trigger_flee(v)
			return


# ================================================================ столкновения

func _check_encounters() -> void:
	for p in plans:
		if not p.active or p.finished:
			continue
		if p.state in ["return", "retreat"]:
			continue
		if day_time < float(p.stun_until):
			continue
		for v in violators:
			if not _v_is_active(v):
				continue
			if (p.pos as Vector2).distance_to(v.pos) <= 0.55:
				_resolve_encounter(p, v)
				break


func _resolve_encounter(p: Dictionary, v: Dictionary) -> void:
	var vinfo: Dictionary = GameData.VIOLATORS[v.type]
	var pp: float = _plan_power(p) * _plan_power_mod(p)
	if p.type in ["secret", "kpp"] and p.state == "post":
		pp *= 1.2
	if p.type == "mobile":
		pp *= 1.25   # экипаж на машине действует напористее
	var ep: float = float(vinfo.str) * rng.randf_range(0.85, 1.15)
	if v.state == "looting":
		ep *= 0.82
	elif v.state == "returning":
		ep *= 0.9
	# рубеж прикрытия усиливает оборону у заставы
	if v.type == "armed" and (v.pos as Vector2).distance_to(MapData.OUTPOST) <= 3.5 and line_ready > 0.0:
		pp *= 1.0 + 0.30 * line_ready / 100.0
		ep *= 1.0 - 0.20 * line_ready / 100.0
	var pwin: float = pow(pp, 1.8) / (pow(pp, 1.8) + pow(ep, 1.8))
	if rng.randf() < pwin:
		_detain(p, v)
	else:
		_fail_encounter(p, v, pp, ep)


func _detain(p: Dictionary, v: Dictionary) -> void:
	if v.result != "":
		return
	v.state = "detained"
	v.result = "detained"
	v.spotted = true
	var info: Dictionary = GameData.VIOLATORS[v.type]
	v.points = int(info.reward)
	v.caught_by = p.label
	v.caught_t = day_time
	var extra: String = ""
	if v.type == "contraband":
		v.loot_rub = rng.randi_range(1400, 4200) * (2 + rng.randi_range(0, 1))
		extra = ", изъято контрабанды на %d руб." % int(v.loot_rub)
		day_stats.contraband_rub += int(v.loot_rub)
	elif v.type == "drugs":
		v.loot_kg = snapped(rng.randf_range(2.4, 6.2), 0.1)
		extra = ", изъято наркотиков %.1f кг" % float(v.loot_kg)
		day_stats.drugs_kg += float(v.loot_kg)
	elif v.type == "poachers":
		v.loot_kg = snapped(rng.randf_range(35.0, 90.0), 1.0)
		extra = ", изъято %.0f кг рыбы и снасти" % float(v.loot_kg)
		day_stats.fish_kg += float(v.loot_kg)
	elif v.type == "armed":
		day_stats.armed += 1
	elif v.type == "car":
		v.loot_rub = rng.randi_range(2600, 5200) * 2
		extra = ", изъято контрабанды на %d руб., автомобиль задержан" % int(v.loot_rub)
		day_stats.contraband_rub += int(v.loot_rub)
		day_stats.cars += 1
	v.result_text = "Задержан нарядом «%s»%s." % [p.label, extra]
	day_stats.detained += 1
	last_detained_sector = int(v.sector)
	_apply_points(v.points, "Задержан: %s (сектор №%d)" % [info.name, v.sector])
	log_msg("Наряд «%s» задержал: %s%s." % [p.label, info.name.to_lower(), extra], "good")
	_close_violator_alerts(v)
	if v.type == "armed" and rng.randf() < (0.14 if _plan_has_spec(p, "санитар") else 0.28):
		_wound_random(p, false)
	if p.active and not p.finished and p.state == "pursuit":
		_resume_plan(p)


func _fail_encounter(p: Dictionary, v: Dictionary, pp: float, ep: float) -> void:
	var info: Dictionary = GameData.VIOLATORS[v.type]
	if bool(info.armed):
		log_msg("Бой! Наряд «%s» столкнулся с вооружённой группой и вынужден отойти." % p.label, "alarm")
		var kills: int = 0
		if rng.randf() < (0.08 if _plan_has_spec(p, "санитар") else 0.22):
			kills = 1
		var wounds: int = 1 + (1 if ep > pp * 1.15 else 0)
		for i in range(kills):
			_wound_random(p, true)
		for i in range(wounds):
			_wound_random(p, false)
		if p.active and not p.finished:
			if int(p.commander_id) >= 0 and p.member_ids.size() >= 1:
				p.state = "retreat"
				p.target_vid = -1
				p.pursuit_kind = ""
				p.manual_alert = -1
				p.search_until = -1.0
				p.path = map.find_path(p.pos, MapData.OUTPOST, _plan_ground_mode(p))
				p.path_i = 0
				log_msg("Наряд «%s» отходит к заставе." % p.label, "bad")
		if v.state == "moving":
			if (v.pos as Vector2).distance_to(v.goal_pos) < 4.5:
				v.rush = true
			else:
				_start_flee_to(v, _nearest_exit(v))
	else:
		p.stun_until = day_time + 5.0
		log_msg("Наряд «%s» попытался задержать нарушителя, но тому удалось вырваться." % p.label, "bad")
		if v.type == "car":
			log_msg("Автомобиль-нарушитель прибавил скорость и продолжил движение к селу.", "alarm")
		elif v.state != "fleeing":
			_start_flee_to(v, _nearest_exit(v))


func _wound_random(p: Dictionary, fatal: bool) -> void:
	var ids: Array = []
	if int(p.commander_id) >= 0:
		ids.append(int(p.commander_id))
	for sid in p.member_ids:
		ids.append(int(sid))
	if ids.is_empty():
		return
	var vid: int = ids[rng.randi_range(0, ids.size() - 1)]
	_casualty(p, vid, fatal)


func _casualty(p: Dictionary, sid: int, fatal: bool) -> void:
	var s: Dictionary = soldier(sid)
	if s.is_empty():
		return
	if fatal:
		s.status = "killed"
		s.wound_days = 0
		day_stats.killed += 1
		_apply_points(-15, "Погиб %s" % soldier_name(sid, false))
		log_msg("Погиб %s (наряд «%s»)." % [soldier_name(sid, false), p.label], "alarm")
	else:
		s.status = "wounded"
		s.wound_days = rng.randi_range(2, 4)
		day_stats.wounded += 1
		_apply_points(-5, "Ранен %s" % soldier_name(sid, false))
		log_msg("Ранен %s (наряд «%s») — госпиталь на %d сут." % [soldier_name(sid, false), p.label, int(s.wound_days)], "alarm")
	p.member_ids.erase(sid)
	if int(p.commander_id) == sid:
		p.commander_id = -1
		p.commander_lost = true
	if s.get("spec", "") == "кинолог":
		p.dog = false
	elif s.get("spec", "") == "водитель":
		p.driver = false
	elif s.get("spec", "") == "моторист":
		p.motorist = false
	if int(p.commander_id) < 0 or p.member_ids.is_empty():
		if p.active and not p.finished:
			p.target_vid = -1
			p.pursuit_kind = ""
			p.manual_alert = -1
			p.search_until = -1.0
			_finish_plan(p, true)
			log_msg("Наряд «%s» прекратил выполнение задачи из-за потерь." % p.label, "bad")


# ================================================================ итоги суток

func _finish_day() -> void:
	if mode != "execution":
		return
	for v in violators:
		if _v_is_active(v):
			var txt: String = "Нарушитель не задержан — с наступлением утра скрылся."
			if v.type == "armed":
				txt = "Вооружённая группа скрылась при отходе."
			elif v.type == "poachers":
				txt = "Браконьеры скрылись с уловом."
			elif v.type == "decoy":
				txt = "Отвлекающая группа скрылась."
			elif v.type == "car":
				txt = "Автомобиль-нарушитель скрылся с грузом."
			_escape(v, txt)
	for p in plans:
		if p.active and not p.finished:
			_finish_plan(p, true)
	var levelups: Array = _award_experience()
	pending_levelups.append_array(levelups)
	var order_done: bool = not order_failed
	if order_done:
		_apply_points(5, "Приказ дня выполнен (сектор №%d)" % priority_sector)
		stats.order_done_days += 1
	# задача дня: за выполнение — прибавка к оценке, за невыполнение штрафа нет
	if not daily_task.is_empty():
		var task_done: bool = _task_done()
		daily_task.done = 1 if task_done else 0
		if task_done:
			_apply_points(int(daily_task.bonus), "Задача дня выполнена: %s (+%d)" % [str(daily_task.text), int(daily_task.bonus)])
			log_msg("Задача дня выполнена: %s (+%d к оценке)." % [str(daily_task.text), int(daily_task.bonus)], "good")
		else:
			log_msg("Задача дня не выполнена: %s." % str(daily_task.text), "muted")
	# хозяйство заставы: износ техники, мораль, «душа компании»
	var outpost_lines: Array = _outpost_after_day()
	for k in stats.keys():
		stats[k] = stats.get(k, 0) + day_stats.get(k, 0)
	day_results = []
	for v in violators:
		day_results.append({
			"name": GameData.VIOLATORS[v.type].name, "type": v.type, "sector": int(v.sector),
			"outcome": v.result, "text": v.result_text, "points": int(v.points),
			"caught_by": v.caught_by, "clock": clock_str(float(v.caught_t)) if float(v.caught_t) >= 0.0 else "",
		})
	day_summary = {
		"day": day, "start_rating": start_rating_today, "end_rating": rating,
		"events": day_events.duplicate(true), "results": day_results.duplicate(true),
		"order_text": order_text, "order_done": order_done, "priority_sector": priority_sector,
		"weather": weather_info().name, "date": GameData.date_text(day),
		"stats": day_stats.duplicate(true),
		"levelups": levelups.duplicate(true),
		"task": daily_task.duplicate(true),
		"works": works_done_log.duplicate(true),
		"outpost": outpost_lines.duplicate(),
		"decision": last_choice_text,
	}
	# награда командования после 4-х и 8-х суток
	if day in GameData.REWARD_DAYS:
		_roll_reward()
	# незавершённые дневные события и отложенные донесения сгорают вместе с сутками
	pending_choice = {}
	choice_pending = false
	pending_event = {}
	midday_plan = ""
	mode = "debrief"
	speed = 0
	pause_pending = true


func end_day_continue() -> void:
	if mode != "debrief":
		return
	if pending_reward:
		return   # сначала выберите улучшение заставы
	if day >= GameData.DAYS:
		mode = "end"
		return
	day += 1
	setup_day()
	mode = "planning"


# ================================================================ события с выбором

func _morning_event_ok(ev_id: String) -> bool:
	if not GameData.CHOICE_EVENTS.has(ev_id):
		return false
	var ed: Dictionary = GameData.CHOICE_EVENTS[ev_id]
	if day < int(ed.get("min_day", 1)) or day > int(ed.get("max_day", 99)):
		return false
	match ev_id:
		"sergeant_leave":
			for s in soldiers:
				if bool(s.commander) and str(s.status) == "ok" and not _is_officer(s):
					return true
			return false
		"shepherd":
			return not (weather in ["storm", "blizzard"])
		"spare_parts_offer":
			return parts >= 1 and not bool(event_flags.get("helped_neighbors", false)) and not bool(event_flags.get("neighbors_paid", false))
		"trainee":
			if bool(event_flags.get("had_trainee", false)):
				return false
			for s in soldiers:
				if int(s.id) == 24:
					return false
			return true
	return true


func _make_event(ev_id: String) -> Dictionary:
	var ed: Dictionary = GameData.CHOICE_EVENTS.get(ev_id, {})
	if ed.is_empty():
		return {}
	var ev: Dictionary = ed.duplicate(true)
	ev["id"] = ev_id
	ev["target"] = -1
	if ev_id == "sergeant_leave":
		var cands: Array = []
		for s in soldiers:
			if bool(s.commander) and str(s.status) == "ok" and not _is_officer(s):
				cands.append(int(s.id))
		if cands.is_empty():
			return {}
		ev["target"] = int(cands[rng.randi_range(0, cands.size() - 1)])
	ev["text"] = str(ev.get("text", "")).replace("{name}", soldier_name(int(ev.get("target", -1)), true))
	return ev


## Утреннее донесение: сначала запланированные цепочки, затем случайное событие (45%).
func _roll_morning_event() -> void:
	pending_event = {}
	if day <= 1 or not GameData.WAVE5_ENABLED:
		return
	# мир реагирует: низкая мораль и отсутствие воспитательной работы — вынужденный разбор
	if force_razbor:
		force_razbor = false
		var evr: Dictionary = _make_event("razbor")
		if not evr.is_empty():
			pending_event = evr
			return
	for i in range(scheduled_events.size()):
		var se: Dictionary = scheduled_events[i]
		if int(se.get("day", 0)) <= day:
			scheduled_events.remove_at(i)
			var ev0: Dictionary = _make_event(str(se.get("id", "")))
			if not ev0.is_empty():
				pending_event = ev0
			return
	if rng.randf() >= 0.45:
		return
	var cands: Array = []
	var weights: Array = []
	for ev_id in GameData.MORNING_EVENT_ORDER:
		if _morning_event_ok(str(ev_id)):
			cands.append(str(ev_id))
			weights.append(float(GameData.CHOICE_EVENTS[ev_id].get("weight", 1.0)))
	if cands.is_empty():
		return
	var total: float = 0.0
	for w in weights:
		total += w
	var roll: float = rng.randf() * total
	var chosen: String = str(cands[cands.size() - 1])
	for i in range(cands.size()):
		roll -= float(weights[i])
		if roll <= 0.0:
			chosen = str(cands[i])
			break
	var evx: Dictionary = _make_event(chosen)
	if not evx.is_empty():
		pending_event = evx


## Применяет выбор игрока в событии (утреннем или дневном).
func resolve_event_choice(ev: Dictionary, opt: Dictionary) -> void:
	var title: String = str(ev.get("title", ""))
	var opt_label: String = str(opt.get("label", ""))
	last_choice_text = "%s — «%s»" % [title, opt_label]
	chronicle.append("День %d: %s → %s" % [day, title, opt_label])
	if chronicle.size() > 60:
		chronicle.pop_front()
	log_msg("Решение по событию «%s»: %s." % [title, opt_label], "info")
	_apply_ops(opt.get("ops", []), ev)
	if str(ev.get("phase", "morning")) == "morning":
		pending_event = {}
	else:
		pending_choice = {}
		choice_pending = false


## Упрощённый выбор для автопрогонов и ИИ-тестов: первый вариант.
func resolve_pending_choice_ai() -> void:
	if not choice_pending or pending_choice.is_empty():
		return
	var opts: Array = pending_choice.get("options", [])
	if opts.is_empty():
		choice_pending = false
		pending_choice = {}
		return
	resolve_event_choice(pending_choice, opts[0])


func _apply_ops(ops: Array, ev: Dictionary) -> void:
	for op in ops:
		if op is Dictionary:
			_apply_op(op, ev)


func _pick_free_workers(count: int, ws: float, we: float, prefer_regular: bool = true) -> Array:
	var first: Array = []
	var second: Array = []
	for s in soldiers:
		if str(s.status) != "ok":
			continue
		if is_soldier_busy(int(s.id), ws, we):
			continue
		if prefer_regular and bool(s.commander):
			second.append(s)
		else:
			first.append(s)
	first.sort_custom(func(a, b): return float(a.fatigue) < float(b.fatigue))
	second.sort_custom(func(a, b): return float(a.fatigue) < float(b.fatigue))
	var out: Array = []
	for s in first + second:
		if out.size() >= count:
			break
		out.append(int(s.id))
	return out


func _apply_op(op: Dictionary, ev: Dictionary) -> void:
	var kind: String = str(op.get("op", ""))
	match kind:
		"points":
			var reason: String = str(op.get("text", str(ev.get("title", "Событие"))))
			_apply_points(int(op.get("value", 0)), reason)
		"morale_all":
			add_morale_all(float(op.get("delta", 0.0)))
		"absent_commander":
			var tid: int = int(ev.get("target", -1))
			var s: Dictionary = soldier(tid)
			if not s.is_empty():
				# сначала поднимаем настроение (пока боец в строю), затем отправляем в увольнение
				add_morale_soldier(tid, float(op.get("morale", 0.0)))
				s.status = "away"
				s["away_text"] = "в увольнении"
			add_morale_all(float(op.get("all", 0.0)))
		"commander_morale":
			add_morale_soldier(int(ev.get("target", -1)), float(op.get("delta", 0.0)))
		"block_random":
			var ws: float = float(op.get("start", 0.0))
			var we: float = float(op.get("end", 0.0))
			var ids: Array = _pick_free_workers(int(op.get("count", 1)), ws, we, true)
			if not ids.is_empty():
				works_today.append({"kind": "_absent", "label": str(op.get("label", "Поручение")), "worker_ids": ids, "start": ws, "end": we, "started": true, "done": true})
				var nm: Array = []
				for sid in ids:
					nm.append(soldier_name(int(sid), false))
				log_msg("%s: заняты %s." % [str(op.get("label", "Поручение")), ", ".join(nm)], "info")
		"ksp_profile":
			ksp_profile = clampf(ksp_profile + float(op.get("value", 0.0)), 0.0, 100.0)
		"ksp_fresh":
			ksp_fresh = clampf(ksp_fresh + float(op.get("value", 0.0)), 0.0, 100.0)
		"uaz_cond":
			uaz_cond = clampf(uaz_cond + float(op.get("value", 0.0)), 0.0, 100.0)
		"boat_cond":
			boat_cond = clampf(boat_cond + float(op.get("value", 0.0)), 0.0, 100.0)
		"line_ready":
			line_ready = clampf(line_ready + float(op.get("value", 0.0)), 0.0, 100.0)
		"parts":
			parts = clampi(parts + int(op.get("value", 0)), 0, 9)
		"flag":
			event_flags[str(op.get("key", ""))] = true
		"clear_flag":
			event_flags.erase(str(op.get("key", "")))
		"chain":
			var due: int = day + int(op.get("in_days", 1))
			if due <= GameData.DAYS:
				scheduled_events.append({"day": due, "id": str(op.get("id", ""))})
		"intel_reliable_next":
			event_flags["next_intel_reliable"] = true
		"temp_soldier":
			if soldier(24).is_empty():
				var tr: Dictionary = GameData.make_trainee()
				tr["temp_until"] = day + int(op.get("days", 2))
				soldiers.append(tr)
				log_msg("На заставу прибыл стажёр %s." % soldier_name(24, false), "info")
		"stat":
			var key: String = str(op.get("key", ""))
			if day_stats.has(key):
				day_stats[key] = day_stats.get(key, 0) + op.get("value", 0)
		"redirect_plan":
			var tp: Vector2 = Vector2(float(op.get("x", 10.0)), float(op.get("y", 10.0)))
			var best_p: Dictionary = {}
			var best_d: float = INF
			for p in plans:
				if not p.active or p.finished:
					continue
				if p.type == "reserve":
					continue
				if not p.state in ["route", "post", "manual", "search"]:
					continue
				var dd: float = (p.pos as Vector2).distance_to(tp)
				if dd < best_d:
					best_d = dd
					best_p = p
			if not best_p.is_empty():
				order_move(int(best_p.id), tp, -1)
		_:
			pass


# ================================================================ хозяйство заставы: показатели, мораль, техника, КСП, рубеж

func _is_officer(s: Dictionary) -> bool:
	return str(s.get("rank", "")) in ["ст. лейтенант", "прапорщик", "лейтенант", "капитан"]


func outpost_morale() -> float:
	var total: float = 0.0
	var n: int = 0
	for s in soldiers:
		if s.status == "ok":
			total += float(s.get("morale", 60.0))
			n += 1
	return total / float(n) if n > 0 else 0.0


func add_morale_all(delta: float) -> void:
	# общий подъём настроения касается всех, кто жив (в том числе раненых и отсутствующих)
	for s in soldiers:
		if str(s.status) != "killed":
			s["morale"] = clampf(float(s.get("morale", 60.0)) + delta, 0.0, 100.0)


func add_morale_soldier(sid: int, delta: float) -> void:
	var s: Dictionary = soldier(sid)
	if not s.is_empty() and s.status == "ok":
		s["morale"] = clampf(float(s.get("morale", 60.0)) + delta, 0.0, 100.0)


func _has_trait(s: Dictionary, key: String) -> bool:
	return str(s.get("trait", "")) == key


## Множитель обнаружения наряда: средняя мораль, черты бойцов, «уныние», модификаторы суток.
func _plan_detect_mod(p: Dictionary) -> float:
	var m: float = 0.92 + 0.16 * outpost_morale() / 100.0
	m *= 1.0 + float(modifiers.get("detect", 0.0))
	for sid in plan_people(p):
		var s: Dictionary = soldier(int(sid))
		if s.is_empty():
			continue
		match str(s.get("trait", "")):
			"sharp":
				m *= 1.06
			"grumbler":
				m *= 0.97
		if float(s.get("morale", 60.0)) < 30.0:
			m *= 0.92
	return m


## Множитель боевой мощи наряда: средняя мораль, черты, «уныние», модификаторы суток.
func _plan_power_mod(p: Dictionary) -> float:
	var m: float = 0.92 + 0.16 * outpost_morale() / 100.0
	m *= 1.0 + float(modifiers.get("power", 0.0))
	for sid in plan_people(p):
		var s: Dictionary = soldier(int(sid))
		if s.is_empty():
			continue
		match str(s.get("trait", "")):
			"brave":
				m *= 1.10
			"green":
				m *= 0.95
		if float(s.get("morale", 60.0)) < 30.0:
			m *= 0.90
	return m


func _tech_factor(cond: float) -> float:
	if cond < 20.0:
		return 0.8
	if cond < 40.0:
		return 0.9
	return 1.0


## Ежедневный износ КСП (в начале суток, после определения погоды).
func _outpost_decay_day() -> void:
	var wf: float = 0.75 if difficulty == "easy" else (1.25 if difficulty == "hard" else 1.0)
	var fresh_loss: float = 9.0
	if weather in ["rain", "storm"]:
		fresh_loss = 17.0
	elif weather in ["snow", "blizzard"]:
		fresh_loss = 13.0
	if has_snow_cover():
		fresh_loss += 3.0
	ksp_fresh = clampf(ksp_fresh - fresh_loss * wf, 0.0, 100.0)
	var prof_loss: float = 6.0 if weather in ["rain", "storm"] else 3.0
	ksp_profile = clampf(ksp_profile - prof_loss * wf, 0.0, 100.0)


## Итоги суток для хозяйства: износ техники, мораль, «душа компании». Возвращает строки для разбора.
func _outpost_after_day() -> Array:
	var lines: Array = []
	var wf: float = 0.75 if difficulty == "easy" else (1.25 if difficulty == "hard" else 1.0)
	var bad_w: bool = weather in ["rain", "storm", "blizzard"]
	if uaz_used_today:
		var wear: float = ((4.0 + (2.0 if bad_w else 0.0)) * wf)
		uaz_cond = clampf(uaz_cond - wear, 0.0, 100.0)
		lines.append("УАЗ: износ −%d%%, состояние %d%%" % [int(round(wear)), int(round(uaz_cond))])
	if boat_used_today:
		var wear2: float = ((5.0 + (2.0 if bad_w else 0.0)) * wf)
		boat_cond = clampf(boat_cond - wear2, 0.0, 100.0)
		lines.append("Лодка: износ −%d%%, состояние %d%%" % [int(round(wear2)), int(round(boat_cond))])
	# мораль по итогам суток
	var dm: float = 0.0
	dm += 2.0 * float(day_stats.detained)
	dm -= 3.0 * float(day_stats.escaped)
	dm -= 4.0 * float(day_stats.wounded)
	dm -= 8.0 * float(day_stats.killed)
	if not order_failed:
		dm += 3.0
	if int(daily_task.get("done", 0)) == 1:
		dm += 2.0
	if bad_w:
		dm -= 2.0
	var tf: float = 0.0
	var nf: int = 0
	for s in soldiers:
		if s.status == "ok":
			tf += float(s.fatigue)
			nf += 1
	if nf > 0 and tf / float(nf) > 65.0:
		dm -= 2.0
	if absf(dm) > 0.01:
		add_morale_all(dm)
		lines.append("Мораль личного состава: %+d, средняя %d%%" % [int(round(dm)), int(round(outpost_morale()))])
	# «душа компании»: +2 морали тем, кто служил с ним в одном наряде
	var soul_ids: Array = []
	for p in plans:
		if not bool(p.get("started", false)):
			continue
		var has_soul: bool = false
		for sid in plan_people(p):
			var sp: Dictionary = soldier(int(sid))
			if not sp.is_empty() and _has_trait(sp, "soul"):
				has_soul = true
		if has_soul:
			for sid in plan_people(p):
				var sp2: Dictionary = soldier(int(sid))
				if not sp2.is_empty() and not _has_trait(sp2, "soul") and sp2.status == "ok" and not soul_ids.has(int(sid)):
					soul_ids.append(int(sid))
	if not soul_ids.is_empty():
		for sid in soul_ids:
			add_morale_soldier(int(sid), 2.0)
		lines.append("Душа компании подбодрила товарищей по наряду: +2 к морали (%d чел.)" % soul_ids.size())
	last_day_detained = int(day_stats.detained)
	# низкая мораль без воспитательной работы — завтра командир отряда приедет с разбором
	var had_political: bool = false
	for wd in works_done_log:
		if str(wd.get("kind", "")) in ["political", "leaflet"]:
			had_political = true
	if GameData.WAVE5_ENABLED and outpost_morale() < 45.0 and not had_political:
		force_razbor = true
		lines.append("Настроение в отряде упало, а воспитательной работы не было — ждите разбора.")
	return lines


# ---- работы на сутки ----

func work_by_kind(kind: String) -> Dictionary:
	for w in works_today:
		if str(w.kind) == kind:
			return w
	return {}


func _work_window(kind: String) -> Array:
	var wi: Dictionary = GameData.WORKS.get(kind, {})
	var st: float = float(wi.get("start", 0.0))
	return [st, st + float(wi.get("dur", 60.0))]


## Можно ли назначить работу (автоподбор людей). Возвращает {ok, workers, reason}.
func can_assign_work(kind: String) -> Dictionary:
	if not GameData.WORKS.has(kind):
		return {"ok": false, "reason": "Неизвестная работа."}
	if not work_by_kind(kind).is_empty():
		return {"ok": false, "reason": "Уже назначена на сегодня."}
	var wi: Dictionary = GameData.WORKS[kind]
	match kind:
		"plow_ksp":
			if weather in ["storm", "blizzard"]:
				return {"ok": false, "reason": "В грозу и метель на КСП не работают."}
			if ksp_fresh >= 98.0:
				return {"ok": false, "reason": "КСП и так свежая."}
		"profile_ksp":
			if weather in ["storm", "blizzard"]:
				return {"ok": false, "reason": "В грозу и метель на КСП не работают."}
			if ksp_profile >= 98.0:
				return {"ok": false, "reason": "Профиль КСП в порядке."}
		"upgrade_line":
			if line_ready >= 98.0:
				return {"ok": false, "reason": "Рубеж оборудован полностью."}
		"repair_uaz":
			if uaz_cond >= 98.0:
				return {"ok": false, "reason": "УАЗ в порядке, ремонт не нужен."}
		"repair_boat":
			if boat_cond >= 98.0:
				return {"ok": false, "reason": "Лодка в порядке, ремонт не нужен."}
	var win: Array = _work_window(kind)
	var ws: float = float(win[0])
	var we: float = float(win[1])
	var pool: Array = []
	for s in soldiers:
		if s.status != "ok":
			continue
		if is_soldier_busy(int(s.id), ws, we):
			continue
		pool.append(s)
	var need: int = int(wi.get("workers", 2))
	var picked: Array = []
	if kind == "political":
		var cands: Array = []
		for s in pool:
			if bool(s.commander):
				cands.append(s)
		if cands.is_empty():
			return {"ok": false, "reason": "Нет свободного командира на вечер."}
		cands.sort_custom(func(a, b):
			var ao: int = 1 if _is_officer(a) else 0
			var bo: int = 1 if _is_officer(b) else 0
			if ao != bo:
				return ao > bo
			return float(a.fatigue) < float(b.fatigue))
		picked.append(cands[0])
	elif kind in ["repair_uaz", "repair_boat"]:
		var spec: String = str(wi.get("spec", ""))
		var sp_pool: Array = []
		for s in pool:
			if str(s.spec) == spec:
				sp_pool.append(s)
		if sp_pool.is_empty():
			return {"ok": false, "reason": "Нет свободного %s на это время." % ("водителя" if kind == "repair_uaz" else "моториста")}
		sp_pool.sort_custom(func(a, b): return float(a.fatigue) < float(b.fatigue))
		var drv: Dictionary = sp_pool[0]
		picked.append(drv)
		pool.erase(drv)
	elif kind == "leaflet":
		# листок выпускает боец (не командир), лучше — «душа компании» или отдохнувший
		var best: Dictionary = {}
		for s in pool:
			if bool(s.commander):
				continue
			if best.is_empty():
				best = s
				continue
			var sa: float = (0.0 if _has_trait(s, "soul") else 5.0) + float(s.fatigue)
			var sb: float = (0.0 if _has_trait(best, "soul") else 5.0) + float(best.fatigue)
			if sa < sb:
				best = s
		if best.is_empty():
			return {"ok": false, "reason": "Нет свободного бойца на вечер."}
		picked.append(best)
		pool.erase(best)
	else:
		# на КСП и рубеж в приоритете сапёр
		if kind in ["plow_ksp", "profile_ksp", "upgrade_line"]:
			for s in pool:
				if str(s.spec) == "сапёр":
					picked.append(s)
					pool.erase(s)
					break
	var rest: Array = pool.duplicate()
	rest.sort_custom(func(a, b): return float(a.fatigue) < float(b.fatigue))
	for s in rest:
		if picked.size() >= need:
			break
		picked.append(s)
	if picked.size() < need:
		return {"ok": false, "reason": "Не хватает свободных бойцов: нужно %d, свободно %d." % [need, picked.size()]}
	var ids: Array = []
	for s in picked:
		ids.append(int(s.id))
	return {"ok": true, "workers": ids, "reason": ""}


func assign_work(kind: String) -> Dictionary:
	var res: Dictionary = can_assign_work(kind)
	if not bool(res.get("ok", false)):
		return res
	var win: Array = _work_window(kind)
	var w: Dictionary = {"kind": kind, "worker_ids": (res.workers as Array).duplicate(), "start": float(win[0]), "end": float(win[1]), "started": false, "done": false}
	works_today.append(w)
	var nm: Array = []
	for sid in w.worker_ids:
		nm.append(soldier_name(int(sid), false))
	log_msg("На работу «%s» назначены: %s." % [GameData.work_name(kind, has_snow_cover()), ", ".join(nm)], "muted")
	return res


func remove_work(kind: String) -> void:
	for i in range(works_today.size()):
		if str(works_today[i].kind) == kind and not bool(works_today[i].done):
			works_today.remove_at(i)
			return


func _update_works() -> void:
	for w in works_today:
		if bool(w.done):
			continue
		if not bool(w.started) and day_time >= float(w.start):
			w.started = true
		if bool(w.started) and day_time >= float(w.end):
			_finish_work(w)


func _finish_work(w: Dictionary) -> void:
	w.done = true
	var kind: String = str(w.kind)
	var workers: Array = w.worker_ids
	var has_sapper: bool = false
	var has_officer: bool = false
	for sid in workers:
		var s: Dictionary = soldier(int(sid))
		if s.is_empty():
			continue
		if str(s.spec) == "сапёр":
			has_sapper = true
		if _is_officer(s):
			has_officer = true
		s.fatigue = clampf(float(s.fatigue) + 4.0, 0.0, 100.0)
	var line_txt: String = ""
	match kind:
		"plow_ksp":
			var gain: float = 14.0 if weather == "rain" else 28.0
			if has_sapper:
				gain *= 1.4
			var before: float = ksp_fresh
			ksp_fresh = clampf(ksp_fresh + gain, 0.0, 100.0)
			line_txt = "КСП вспахано: свежесть %d%% → %d%%" % [int(round(before)), int(round(ksp_fresh))]
		"profile_ksp":
			var gain2: float = 15.0 if weather == "rain" else 30.0
			if has_sapper:
				gain2 *= 1.4
			var b2: float = ksp_profile
			ksp_profile = clampf(ksp_profile + gain2, 0.0, 100.0)
			line_txt = "КСП профилировано: %d%% → %d%%" % [int(round(b2)), int(round(ksp_profile))]
		"upgrade_line":
			var gain3: float = 22.0 + (6.0 if has_sapper else 0.0)
			var b3: float = line_ready
			line_ready = clampf(line_ready + gain3, 0.0, 100.0)
			line_txt = "Рубеж прикрытия: готовность %d%% → %d%%" % [int(round(b3)), int(round(line_ready))]
		"repair_uaz", "repair_boat":
			var used_part: bool = parts > 0
			if used_part:
				parts -= 1
			var g: float = 35.0 if used_part else 15.0
			var suffix: String = "" if used_part else " (без запчасти)"
			if kind == "repair_uaz":
				var b4: float = uaz_cond
				uaz_cond = clampf(uaz_cond + g, 0.0, 100.0)
				line_txt = "УАЗ отремонтирован: %d%% → %d%%%s" % [int(round(b4)), int(round(uaz_cond)), suffix]
			else:
				var b5: float = boat_cond
				boat_cond = clampf(boat_cond + g, 0.0, 100.0)
				line_txt = "Лодка отремонтирована: %d%% → %d%%%s" % [int(round(b5)), int(round(boat_cond)), suffix]
		"political":
			var gain_m: float = 10.0 if has_officer else 8.0
			add_morale_all(gain_m)
			for s in soldiers:
				if s.status == "ok" and _has_trait(s, "grumbler"):
					add_morale_soldier(int(s.id), 4.0)
			line_txt = "Политинформация: мораль личного состава +%d, средняя %d%%" % [int(gain_m), int(round(outpost_morale()))]
		"leaflet":
			var gain_l: float = 5.0 + (4.0 if last_day_detained > 0 else 0.0)
			add_morale_all(gain_l)
			line_txt = "Боевой листок: мораль личного состава +%d, средняя %d%%" % [int(gain_l), int(round(outpost_morale()))]
	works_done_log.append({"kind": kind, "text": line_txt})
	log_msg("Работа завершена. " + line_txt + ".", "good")


## Короткое описание состояния заставы для подсказок и итогов.
func outpost_brief() -> String:
	return "КСП: вспашка %d%%, профиль %d%% · УАЗ %d%% · лодка %d%% · рубеж %d%% · мораль %d%% · запчасти: %d" % [int(round(ksp_fresh)), int(round(ksp_profile)), int(round(uaz_cond)), int(round(boat_cond)), int(round(line_ready)), int(round(outpost_morale())), parts]


func order_done_total() -> int:
	return int(stats.get("order_done_days", 0))


## Опыт за службу: участники завершившихся смен получают опыт (командиры — по 2 очка,
## бойцы — по 1). За каждые 3 новых очка опыта растёт навык по специальности бойца.
## Возвращает список событий о повышении квалификации (объявляются утром следующего дня).
func _award_experience() -> Array:
	var gains := {}
	for p in plans:
		if not bool(p.get("started", false)):
			continue
		var pairs: Array = []
		if int(p.commander_id) >= 0:
			var cid: int = int(p.commander_id)
			pairs.append([cid, 2 + (1 if _has_trait(soldier(cid), "green") else 0)])
		for sid in p.member_ids:
			var msid: int = int(sid)
			pairs.append([msid, 1 + (1 if _has_trait(soldier(msid), "green") else 0)])
		for pair in pairs:
			var sid2: int = int(pair[0])
			if not gains.has(sid2) or int(pair[1]) > int(gains[sid2]):
				gains[sid2] = int(pair[1])
	var out: Array = []
	for sid in gains.keys():
		var s: Dictionary = soldier(int(sid))
		if s.is_empty() or str(s.status) == "killed":
			continue
		var old_exp: int = int(s.exp)
		var new_exp: int = old_exp + int(gains[sid])
		s.exp = new_exp
		var lvls: int = new_exp / 3 - old_exp / 3
		if lvls <= 0:
			continue
		var stat: String = "att"
		match str(s.get("spec", "")):
			"пулемётчик", "снайпер", "санитар":
				stat = "combat"
			"водитель", "моторист":
				stat = "fit"
		var stat_name: String = {"att": "внимание", "fit": "физподготовка", "combat": "боевая подготовка"}.get(stat, "внимание")
		for k in range(lvls):
			if int(s[stat]) < 9:
				s[stat] = int(s[stat]) + 1
		var txt: String = "%s — квалификация повышена: %s %d." % [soldier_name(int(sid), false), stat_name, int(s[stat])]
		out.append({"kind": "good", "text": txt})
		log_msg("Боец %s набрался опыта: %s %d." % [soldier_name(int(sid), false), stat_name, int(s[stat])], "good")
	return out


## Медали, заработанные в этой кампании (без «Ветерана заставы» — её выдаёт «Книга службы»).
func campaign_medals() -> Array:
	var out: Array = []
	if int(stats.get("detained", 0)) >= 1:
		out.append("first_arrest")
	if rating >= 80.0:
		out.append("excellent")
	if rating >= 62.0:
		out.append("reliable")
	if int(stats.get("wounded", 0)) == 0 and int(stats.get("killed", 0)) == 0:
		out.append("bloodless")
	if int(stats.get("contraband_rub", 0)) >= 20000:
		out.append("contraband")
	if int(stats.get("armed", 0)) >= 1:
		out.append("armed")
	if int(stats.get("cars", 0)) >= 1:
		out.append("intercept")
	if int(stats.get("order_done_days", 0)) >= GameData.DAYS:
		out.append("all_orders")
	if int(stats.get("escaped", 0)) == 0:
		out.append("clean")
	if ksp_fresh >= 70.0 and uaz_cond >= 70.0 and boat_cond >= 70.0 and line_ready >= 70.0:
		out.append("caretaker")
	if outpost_morale() >= 80.0:
		out.append("soul_of_outpost")
	return out


# ================================================================ прогрессия: награды командования

func _roll_reward() -> void:
	if pending_reward:
		return
	var avail: Array = []
	for k in GameData.UPGRADE_ORDER:
		if not upgrades.has(k):
			avail.append(k)
	if avail.is_empty():
		return
	# перемешиваем и предлагаем два варианта на выбор
	for i in range(avail.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var tmp = avail[i]
		avail[i] = avail[j]
		avail[j] = tmp
	reward_options = []
	var n: int = mini(2, avail.size())
	for i in range(n):
		reward_options.append(avail[i])
	pending_reward = true


func apply_upgrade(key: String) -> void:
	pending_reward = false
	reward_options = []
	if key == "" or not GameData.UPGRADES.has(key) or upgrades.has(key):
		return
	upgrades.append(key)
	rewards_given += 1
	if key == "second_dog" and soldier(22).is_empty():
		soldiers.append(GameData.make_second_kinolog())


# ================================================================ сохранение и загрузка

func _slot_path(slot: String) -> String:
	return "%s/%s.sav" % [SAVE_DIR, slot]


func _snapshot() -> Dictionary:
	return {
		"version": SAVE_VERSION, "saved_at": Time.get_datetime_string_from_system(false, true),
		"day": day, "rating": rating, "mode": mode, "day_time": day_time, "weather": weather,
		"priority_sector": priority_sector, "order_text": order_text, "hint_text": hint_text,
		"hint_reliable": hint_reliable, "hint_sector": hint_sector, "hint_period": hint_period, "hint_type": hint_type,
		"soldiers": soldiers.duplicate(true), "plans": plans.duplicate(true), "next_plan_id": next_plan_id,
		"violators": violators.duplicate(true), "alerts": alerts.duplicate(true), "next_alert_id": next_alert_id,
		"messages": messages.duplicate(true), "next_msg_id": next_msg_id, "traces": traces.duplicate(true),
		"false_alarm_schedule": false_alarm_schedule.duplicate(true),
		"day_events": day_events.duplicate(true), "day_results": day_results.duplicate(true),
		"day_summary": day_summary.duplicate(true), "day_stats": day_stats.duplicate(true),
		"stats": stats.duplicate(true), "start_rating_today": start_rating_today, "order_failed": order_failed,
		"upgrades": upgrades.duplicate(), "pending_reward": pending_reward, "reward_options": reward_options.duplicate(),
		"rewards_given": rewards_given, "tutorial_step": tutorial_step,
		"events_today": events_today.duplicate(true), "inspection_pending": inspection_pending,
		"inspection_time": inspection_time, "inspection_done": inspection_done,
		"disabled_sensor": disabled_sensor, "uaz_ready_t": uaz_ready_t, "boat_ready_t": boat_ready_t,
		"intel_boost": intel_boost, "pending_levelups": pending_levelups.duplicate(true),
		"earned_medals": earned_medals.duplicate(), "medals_recorded": medals_recorded,
		"difficulty": difficulty, "daily_task": daily_task.duplicate(true),
		"ksp_fresh": ksp_fresh, "ksp_profile": ksp_profile, "uaz_cond": uaz_cond, "boat_cond": boat_cond,
		"line_ready": line_ready, "parts": parts, "works_today": works_today.duplicate(true),
		"works_done_log": works_done_log.duplicate(true), "uaz_used_today": uaz_used_today,
		"boat_used_today": boat_used_today, "last_day_detained": last_day_detained,
		"modifiers": modifiers.duplicate(true), "event_flags": event_flags.duplicate(true),
		"pending_event": pending_event.duplicate(true), "pending_choice": pending_choice.duplicate(true),
		"choice_pending": choice_pending, "scheduled_events": scheduled_events.duplicate(true),
		"midday_plan": midday_plan, "choice_time": choice_time,
		"last_detained_sector": last_detained_sector, "force_razbor": force_razbor,
		"chronicle": chronicle.duplicate(true), "last_choice_text": last_choice_text,
		"rng_state": str(rng.state),
	}


func _restore_snapshot(d: Dictionary) -> void:
	day = int(d.get("day", 1))
	rating = float(d.get("rating", 50.0))
	mode = str(d.get("mode", "planning"))
	day_time = float(d.get("day_time", 0.0))
	weather = str(d.get("weather", "clear"))
	priority_sector = int(d.get("priority_sector", 2))
	order_text = str(d.get("order_text", ""))
	hint_text = str(d.get("hint_text", ""))
	hint_reliable = bool(d.get("hint_reliable", true))
	hint_sector = int(d.get("hint_sector", 2))
	hint_period = str(d.get("hint_period", "day"))
	hint_type = str(d.get("hint_type", "contraband"))
	soldiers = d.get("soldiers", []).duplicate(true)
	plans = d.get("plans", []).duplicate(true)
	# сохранения прежних версий могли хранить точки маршрута не в центрах клеток — привязываем к клеткам
	for p in plans:
		if p is Dictionary and p.has("points"):
			var ptype: String = str(p.get("type", ""))
			p.points = snap_points(ptype, p.get("points", []))
	next_plan_id = int(d.get("next_plan_id", 1))
	violators = d.get("violators", []).duplicate(true)
	alerts = d.get("alerts", []).duplicate(true)
	next_alert_id = int(d.get("next_alert_id", 1))
	messages = d.get("messages", []).duplicate(true)
	next_msg_id = int(d.get("next_msg_id", 1))
	traces = d.get("traces", []).duplicate(true)
	false_alarm_schedule = d.get("false_alarm_schedule", []).duplicate(true)
	day_events = d.get("day_events", []).duplicate(true)
	day_results = d.get("day_results", []).duplicate(true)
	day_summary = d.get("day_summary", {}).duplicate(true)
	day_stats = d.get("day_stats", _empty_stats()).duplicate(true)
	stats = d.get("stats", _empty_stats()).duplicate(true)
	start_rating_today = float(d.get("start_rating_today", rating))
	order_failed = bool(d.get("order_failed", false))
	upgrades = d.get("upgrades", []).duplicate()
	pending_reward = bool(d.get("pending_reward", false))
	reward_options = d.get("reward_options", []).duplicate()
	rewards_given = int(d.get("rewards_given", 0))
	tutorial_step = int(d.get("tutorial_step", -1))
	events_today = d.get("events_today", []).duplicate(true)
	inspection_pending = bool(d.get("inspection_pending", false))
	inspection_time = float(d.get("inspection_time", 390.0))
	inspection_done = bool(d.get("inspection_done", false))
	disabled_sensor = int(d.get("disabled_sensor", -1))
	uaz_ready_t = float(d.get("uaz_ready_t", 0.0))
	boat_ready_t = float(d.get("boat_ready_t", 0.0))
	intel_boost = bool(d.get("intel_boost", false))
	pending_levelups = d.get("pending_levelups", []).duplicate(true)
	earned_medals = d.get("earned_medals", []).duplicate()
	medals_recorded = bool(d.get("medals_recorded", false))
	difficulty = str(d.get("difficulty", "normal"))
	if not GameData.DIFFICULTIES.has(difficulty):
		difficulty = "normal"
	daily_task = d.get("daily_task", {}).duplicate(true)
	ksp_fresh = float(d.get("ksp_fresh", 80.0))
	ksp_profile = float(d.get("ksp_profile", 65.0))
	uaz_cond = float(d.get("uaz_cond", 80.0))
	boat_cond = float(d.get("boat_cond", 85.0))
	line_ready = float(d.get("line_ready", 20.0))
	parts = int(d.get("parts", 2))
	works_today = d.get("works_today", []).duplicate(true)
	works_done_log = d.get("works_done_log", []).duplicate(true)
	uaz_used_today = bool(d.get("uaz_used_today", false))
	boat_used_today = bool(d.get("boat_used_today", false))
	last_day_detained = int(d.get("last_day_detained", 0))
	modifiers = d.get("modifiers", {}).duplicate(true)
	event_flags = d.get("event_flags", {}).duplicate(true)
	pending_event = d.get("pending_event", {}).duplicate(true)
	pending_choice = d.get("pending_choice", {}).duplicate(true)
	choice_pending = bool(d.get("choice_pending", false))
	scheduled_events = d.get("scheduled_events", []).duplicate(true)
	midday_plan = str(d.get("midday_plan", ""))
	choice_time = float(d.get("choice_time", 0.0))
	last_detained_sector = int(d.get("last_detained_sector", 0))
	force_razbor = bool(d.get("force_razbor", false))
	chronicle = d.get("chronicle", []).duplicate(true)
	last_choice_text = str(d.get("last_choice_text", ""))
	# старые сохранения: у бойцов может не быть черты и морали
	for s in soldiers:
		if s is Dictionary:
			if not s.has("trait"):
				s["trait"] = str(GameData.TRAIT_BY_ID.get(int(s.get("id", 0)), ""))
			if not s.has("morale"):
				s["morale"] = 60.0
	speed = 0
	pause_pending = false
	# состояние ГПСЧ восстанавливаем, чтобы сутки после загрузки шли так же, как без загрузки
	rng.seed = 1
	rng.state = int(str(d.get("rng_state", "0")))


func save_game(slot: String = "auto") -> bool:
	if not slot in SAVE_SLOTS:
		return false
	if mode not in ["planning", "execution", "debrief"]:
		return false
	if not DirAccess.dir_exists_absolute(SAVE_DIR):
		DirAccess.make_dir_recursive_absolute(SAVE_DIR)
	var f: FileAccess = FileAccess.open(_slot_path(slot), FileAccess.WRITE)
	if f == null:
		return false
	f.store_var(_snapshot())
	f.close()
	return true


func load_game(slot: String = "auto") -> bool:
	if not slot in SAVE_SLOTS:
		return false
	var path: String = _slot_path(slot)
	if not FileAccess.file_exists(path):
		return false
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	if f == null:
		return false
	var data = f.get_var()
	f.close()
	if typeof(data) != TYPE_DICTIONARY:
		return false
	if int(data.get("version", 0)) != SAVE_VERSION:
		return false
	_restore_snapshot(data)
	return true


func slot_info(slot: String = "auto") -> Dictionary:
	if not slot in SAVE_SLOTS:
		return {}
	var path: String = _slot_path(slot)
	if not FileAccess.file_exists(path):
		return {}
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var data = f.get_var()
	f.close()
	if typeof(data) != TYPE_DICTIONARY or int(data.get("version", 0)) != SAVE_VERSION:
		return {}
	var md: String = str(data.get("mode", "planning"))
	var mtext: String = "планирование"
	if md == "execution":
		mtext = "ход суток, %s" % clock_str(float(data.get("day_time", 0.0)))
	elif md == "debrief":
		mtext = "разбор суток"
	var dday: int = int(data.get("day", 1))
	return {"slot": slot, "day": dday, "rating": float(data.get("rating", 50.0)), "date": GameData.date_text(dday),
		"mode": md, "mode_text": mtext, "saved_at": str(data.get("saved_at", "")), "tutorial": int(data.get("tutorial_step", -1))}


func delete_save(slot: String) -> void:
	if not slot in SAVE_SLOTS:
		return
	var path: String = _slot_path(slot)
	if FileAccess.file_exists(path):
		var dir: DirAccess = DirAccess.open(SAVE_DIR)
		if dir != null:
			dir.remove("%s.sav" % slot)


func clear_all_saves() -> void:
	for slot in SAVE_SLOTS:
		delete_save(slot)
