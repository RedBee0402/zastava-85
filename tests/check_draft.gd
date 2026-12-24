extends SceneTree
func _initialize() -> void:
	var st := GameState.new(MapData.new(1985))
	st.start_campaign(777)
	var pts: Array = [Vector2(11.5, 5.3), Vector2(14.5, 5.3)]
	var d: Dictionary = st.compute_plan_draft("foot", pts, 120.0, 360.0, -1)
	print("draft1 errors=", d.errors, " warnings=", d.warnings, " raid=", snapped(d.cycle_time, 1), " team=", d.team)
	var free = st.free_commanders(120.0, 480.0, -1)
	print("free commanders=", free.size())
	var d2: Dictionary = st.compute_plan_draft("foot", pts, 120.0, 360.0, int(free[0].id))
	print("draft2 errors=", d2.errors, " team=", d2.team)
	var k: Dictionary = st.compute_route_info("foot", pts)
	print("route path=", k.path, " raid=", k.raid_time)
	quit()
