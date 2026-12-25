extends SceneTree
## Автопрогон кампании тестовым «разумным игроком» (см. ai_player.gd).
## Запуск: --headless --path . --script res://tests/sim_campaign.gd -- --seed=2024 --verbose

func _initialize() -> void:
	var seed_val := 2024
	var verbose := false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--seed="):
			seed_val = int(a.substr(7))
		elif a == "--verbose":
			verbose = true
	var ai = preload("res://tests/ai_player.gd").new()
	ai.verbose = verbose
	var m := MapData.new(1985)
	var st := GameState.new(m)
	st.start_campaign(seed_val)
	var total_det := 0
	var total_esc := 0
	var by_type := {}
	for d in range(1, 13):
		ai.plan_ai(st)
		if verbose:
			print("DAY ", st.day, " weather=", st.weather, " order_sec=", st.priority_sector, " hint: ", st.hint_text, " [", st.hint_sector, " ", st.hint_period, " ", st.hint_type, " rel=", st.hint_reliable, "]")
			for p in st.plans:
				print("   plan ", p.label, " ", st.plan_time_text(p), " n=", st.plan_people_count(p), " dog=", p.dog, " driver=", p.driver)
			for v in st.violators:
				print("   truth: ", v.type, " s", v.sector, " at ", st.clock_str(v.spawn_time))
		st.start_day()
		var guard := 0
		while st.mode == "execution" and guard < 40000:
			guard += 1
			st.advance(0.5)
			if st.pause_pending:
				st.pause_pending = false
				if st.mode == "execution":
					if st.choice_pending and not st.pending_choice.is_empty():
						st.resolve_pending_choice_ai()
					ai.handle_alerts(st)
		if st.mode != "debrief":
			print("ERROR mode=", st.mode)
			break
		var s: Dictionary = st.day_summary
		var det := 0
		var esc := 0
		for r in s.results:
			if r.outcome == "detained":
				det += 1
			else:
				esc += 1
			if not by_type.has(r.type):
				by_type[r.type] = [0, 0]
			if r.outcome == "detained":
				by_type[r.type][0] += 1
			else:
				by_type[r.type][1] += 1
		total_det += det
		total_esc += esc
		print("DAY %2d %-6s rating %2.0f->%2.0f (%+.0f) order=%s results: det=%d esc=%d  [%s]" % [d, st.weather, s.start_rating, s.end_rating, s.end_rating - s.start_rating, str(s.order_done), det, esc, _results_brief(s)])
		if verbose:
			for e in s.events:
				print("      event ", e.points, ": ", e.text)
			var top := []
			for so in st.soldiers:
				if so.status == "ok":
					top.append([so.fatigue, so.surname])
			top.sort_custom(func(a, b): return a[0] > b[0])
			if top.size() >= 2:
				print("      most tired: ", top[0][1], " ", snapped(top[0][0], 1), ", ", top[1][1], " ", snapped(top[1][0], 1))
			var st_lines: Array = []
			for so in st.soldiers:
				if so.status != "ok":
					st_lines.append("%s(%s,%d)" % [so.surname, so.status, so.wound_days])
			if st_lines.size() > 0:
				print("      casualties: ", ", ".join(st_lines))
		if st.pending_reward and not st.reward_options.is_empty():
			st.apply_upgrade(str(st.reward_options[0]))
		st.end_day_continue()
	var bt: Array = []
	for k in by_type.keys():
		bt.append("%s %d/%d" % [k, by_type[k][0], by_type[k][0] + by_type[k][1]])
	print("CAMPAIGN seed=%d rating=%.0f (%s) det=%d/%d | %s" % [seed_val, st.rating, Ui.rating_word(st.rating), total_det, total_det + total_esc, ", ".join(bt)])
	quit()


func _results_brief(s: Dictionary) -> String:
	var parts: Array = []
	for r in s.results:
		parts.append("%s:%s(%+d)" % [r.type, "D" if r.outcome == "detained" else "E", r.points])
	return " ".join(parts)
