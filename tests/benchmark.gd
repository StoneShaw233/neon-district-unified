extends RefCounted
## 固定种子的规模基准。耗时只报告；CI 不用易抖动的墙钟阈值决定通过。
const Building = preload("res://scripts/sim/building_record.gd")
const Graph = preload("res://scripts/sim/layout_graph.gd")
var failures := 0

func run(main) -> int:
	Engine.max_fps = 60
	var samples: Array = []
	for spec in [[12, 8], [64, 24], [112, 40]]:
		Game.new_game()
		Game.at_menu = false
		Game.set_speed(0)
		Game.star = Game.MAX_STAR
		Game.money = 1000000
		Game.unlocked_w = 32
		Game.unlocked_h = 24
		Game.buildings.clear()
		for i in int(spec[0]):
			var fid: String = "luxury_apartment" if i < 4 else ["neon_noodle", "neon_bar", "used_cyber_stall"][i % 3]
			Game.buildings.append(Building.create(ConfigDB.facilities[fid], i + 1, (i % 16) * 2, (i / 16) * 3, 0).to_state())
		Game._next_bid = Game.buildings.size() + 1
		Game._rebuild_walk_grid()
		Game._region_dirty = true
		Game._scan_combos()
		Game._spawn_residents(int(spec[1]) - Game.residents.size())
		for r in Game.residents:
			r.cell = Game.nearest_walkable(r.cell)
			r.pos = Vector2(r.cell)
		var before: int = Time.get_ticks_usec()
		for repeat in 8:
			var graph = Graph.new(Game.buildings)
			for combo in ConfigDB.combos:
				graph.combo_members(combo)
		var graph_ms := float(Time.get_ticks_usec() - before) / 8000.0
		before = Time.get_ticks_usec()
		for i in Game.buildings.size():
			for j in range(i + 1, Game.buildings.size()):
				Game._footprints_touch(Game.buildings[i], Game.buildings[j])
		var pairwise_ms := float(Time.get_ticks_usec() - before) / 1000.0
		var origin := Vector2i(0, 2)
		Game.navigation.invalidate()
		var searches: int = Game.navigation.searches
		before = Time.get_ticks_usec()
		for i in Game.buildings.size():
			Game.approach_path(i, origin)
		var nav_ms := float(Time.get_ticks_usec() - before) / 1000.0
		var bfs_count: int = Game.navigation.searches - searches
		before = Time.get_ticks_usec()
		for i in Game.buildings.size():
			_legacy_approach(i, origin)
		var old_nav_ms := float(Time.get_ticks_usec() - before) / 1000.0
		var ticks: Array[float] = []
		for i in 240:
			before = Time.get_ticks_usec()
			Game._tick()
			ticks.append(float(Time.get_ticks_usec() - before) / 1000.0)
		var average := 0.0
		for duration in ticks:
			average += duration / float(ticks.size())
		ticks.sort()
		# 快进不经过绘制，清掉其累计的飘字，避免把 40 秒反馈挤到一帧。
		main.world._floaters.clear()
		main.hud._reset_dialogs()
		Game._pause_reasons.clear()
		Game.set_speed(3)
		main.hud.visible = true
		main.hud._open_tab("people", false)
		var frames: Array[float] = []
		var frame_clock: int = Time.get_ticks_usec()
		for i in 90:
			await main.get_tree().process_frame
			var now := Time.get_ticks_usec()
			if i >= 10:
				frames.append(float(now - frame_clock) / 1000.0)
			frame_clock = now
		Game.set_speed(0)
		frames.sort()
		var sample := {"buildings": spec[0], "residents": Game.residents.size(), "graph_ms": graph_ms, "pairwise_geometry_ms": pairwise_ms, "all_shops_ms": nav_ms, "legacy_all_shops_ms": old_nav_ms, "bfs_searches": bfs_count, "tick_avg_ms": average, "tick_p95_ms": ticks[int(ticks.size() * 0.95)], "tick_max_ms": ticks.back(), "frame_p95_ms": frames[int(frames.size() * 0.95)], "renderer": DisplayServer.get_name()}
		samples.append(sample)
		print("BENCHMARK " + JSON.stringify(sample))
		if bfs_count != 1 or Game._Save.migrate(Game.to_state()).is_empty():
			failures += 1
	var args := OS.get_cmdline_user_args()
	var screenshot_arg := args.find("--benchmark-screenshot")
	if screenshot_arg >= 0 and screenshot_arg + 1 < args.size() and DisplayServer.get_name() != "headless":
		await main.get_tree().process_frame
		await RenderingServer.frame_post_draw
		main.get_viewport().get_texture().get_image().save_png(args[screenshot_arg + 1])
	print("BENCHMARK TOTAL: %d failures" % failures)
	return failures

func _legacy_approach(index: int, origin: Vector2i) -> Array:
	var b: Dictionary = Game.buildings[index]
	var s := int(b["size"])
	var candidates: Array[Vector2i] = []
	for offset in s:
		candidates.append(Vector2i(int(b["gx"]) - 1, int(b["gy"]) + offset))
		candidates.append(Vector2i(int(b["gx"]) + s, int(b["gy"]) + offset))
		candidates.append(Vector2i(int(b["gx"]) + offset, int(b["gy"]) - 1))
		candidates.append(Vector2i(int(b["gx"]) + offset, int(b["gy"]) + s))
	var best: Array = []
	for cell in candidates:
		var route: Array = Game.resident_path(origin, cell)
		if not route.is_empty() and (best.is_empty() or route.size() < best.size()):
			best = route
	return best
