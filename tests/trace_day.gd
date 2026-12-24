extends SceneTree
## Трассировка выбранного дня кампании с тестовым AI.
## Запуск: --headless --path . --script res://tests/trace_day.gd -- --seed=2024 --day=2 --step=20

func _initialize() -> void:
	var seed_val := 2024
	var target_day := 2
	var step := 20.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--seed="):
			seed_val = int(a.substr(7))
		elif a.begins_with("--day="):
			target_day = int(a.substr(6))
		elif a.begins_with("--step="):
			step = float(a.substr(7))
	var ai = preload("res://tests/ai_player.gd").new()
	var m := MapData.new(1985)
	var st := GameState.new(m)
	st.start_campaign(seed_val)
	for d in range(1, target_day + 1):
		ai.plan_ai(st)
		if d < target_day:
			st.start_day()
			var okq: bool = _run_day(st, ai, false, step)
			if not okq:
				print("quick day failed: mode=", st.mode, " day=", st.day, " time=", st.day_time)
			if st.pending_reward and not st.reward_options.is_empty():
				st.apply_upgrade(str(st.reward_options[0]))
			st.end_day_continue()
			continue
		print("=== DAY ", st.day, " ", st.weather, " order_sec=", st.priority_sector)
		print("hint: ", st.hint_text, " [", st.hint_sector, " ", st.hint_period, " ", st.hint_type, " rel=", st.hint_reliable, "]")
		for p in st.plans:
			print("  plan ", p.label, " ", st.plan_time_text(p), " n=", st.plan_people_count(p), " dog=", p.dog, " driver=", p.driver, " raid=", snapped(p.cycle_time, 1), " ids=", st.plan_people(p))
		for v in st.violators:
			print("  truth: ", v.type, " s", v.sector, " at ", st.clock_str(v.spawn_time), " spawn=", v.spawn_pos, " goal=", v.goal_pos, " path=", v.plan_path.size())
		st.start_day()
		_run_day(st, ai, true, step)
		print("--- messages:")
		for mm in st.messages:
			print("  [", mm.clock, "] ", mm.text)
		for r in st.day_summary.get("results", []):
			print("  RESULT ", r.name, " ", r.outcome, " ", r.points, " | ", r.text)
	quit()


func _run_day(st: GameState, ai, trace: bool, step: float) -> bool:
	var next_print := 0.0
	var guard := 0
	while st.mode == "execution" and guard < 40000:
		guard += 1
		st.advance(0.5)
		if trace and st.day_time >= next_print:
			next_print += step
			var line := "t=%s" % st.clock_str()
			for v in st.violators:
				if v.state != "pending":
					line += " | V:%s %s (%.1f,%.1f) cr=%s sp=%s" % [v.short, v.state, v.pos.x, v.pos.y, str(v.crossed), str(v.spotted)]
			for p in st.plans:
				if p.state != "scheduled" and not (p.state == "finished" and p.type in ["reserve"]):
					line += " | P:%s %s (%.1f,%.1f) f=%.0f" % [p.label, p.state, p.pos.x, p.pos.y, st._plan_avg_fatigue(p)]
			print(line)
		if st.pause_pending:
			st.pause_pending = false
			if st.mode != "execution":
				break
			if trace:
				for a in st.unhandled_alerts():
					print("   ALERT @", a.clock, " ", a.kind, ": ", a.text, " pos=", a.pos, " track_ok=", a.get("track_ok", "-"))
					var resp: Array = st.find_responders(a)
					for r in resp:
						print("      candidate ", r.label, " ", r.state, " at ", r.pos)
			ai.handle_alerts(st)
			if trace:
				for a in st.alerts:
					if a.get("taken_by", "") != "" and absf(float(a.t) - st.day_time) < 3.0:
						print("      -> taken by ", a.taken_by, ": ", a.title)
	return st.mode == "debrief"
