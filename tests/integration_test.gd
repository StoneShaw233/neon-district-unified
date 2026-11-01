extends RefCounted
## 在真实 autoload 和 HUD 中回归系统边界，使用独立测试存档。

const Save := preload("res://scripts/core/save_game.gd")
var failures := 0
var checks := 0

func _expect(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		print("INTEGRATION FAIL: " + message)

func _fresh() -> void:
	Game.new_game()
	Game.at_menu = false
	Game.set_speed(0)
	Game.money = 100000
	Game.star = 10

func run(main) -> int:
	var hud = main.hud
	_fresh()
	for entry in [["neon_noodle", 2, 2], ["neon_bar", 4, 2], ["neon_noodle", 12, 8], ["neon_bar", 14, 8], ["neon_noodle", 0, 10]]:
		_expect(Game.build(entry[0], entry[1], entry[2]), "build combo fixture")
	for i in 4:
		_expect(is_equal_approx(Game.combo_mult_for(i), 1.3), "all independent combo clusters receive bonus %d" % i)
	_expect(is_equal_approx(Game.combo_mult_for(4), 1.0), "isolated duplicate gets no bonus")
	Game.remove_bid(int(Game.buildings[1]["bid"]))
	_expect(is_equal_approx(Game.combo_mult_for(0), 1.0), "removed partner invalidates first cluster")
	_expect(is_equal_approx(Game.combo_mult_for(1), 1.3), "second cluster stays active after removal")
	var bank = main.world._bank
	for f in ConfigDB.facility_list:
		_expect(bank.building_tex(String(f["id"]), 0) != null, "building art: " + String(f["id"]))

	_fresh()
	_expect(Game.build("neon_noodle", 5, 5), "build entrance fixture")
	for c in [Vector2i(3, 5), Vector2i(4, 4), Vector2i(4, 6)]:
		Game.ruins[c] = true
	Game._rebuild_walk_grid()
	var route: Array = Game.approach_path(0, Vector2i(2, 5))
	_expect(not route.is_empty(), "reachable alternate entrance found")
	_expect(not route.is_empty() and route[-1] != Vector2i(4, 5), "isolated nearest entrance skipped")

	_fresh()
	Game.build("neon_noodle", 3, 3)
	Game.build("neon_noodle", 10, 3)
	for c in [Vector2i(2, 3), Vector2i(2, 4), Vector2i(5, 3), Vector2i(5, 4), Vector2i(3, 2), Vector2i(4, 2), Vector2i(3, 5), Vector2i(4, 5)]:
		Game.ruins[c] = true
	Game._rebuild_walk_grid()
	var resident = Game.residents[0]
	resident.cell = Vector2i(0, 3)
	resident.pos = Vector2(resident.cell)
	resident.state = Resident.State.IDLE
	resident.needs = {"hunger": 10.0, "fun": 100.0, "health": 100.0, "cyberware": 100.0}
	_expect(resident._pick_facility(Game, "hunger") == 1, "unreachable best shop skipped")
	for i in 240:
		resident.step(Game)
		if int(Game.buildings[1]["visits"]) > 0:
			break
	_expect(int(Game.buildings[1]["visits"]) > 0 and float(resident.needs["hunger"]) > 10.0, "resident reaches reachable shop and consumes")

	_fresh()
	Game.build("fight_cage", 2, 2)
	Game.set_speed(0)
	var rid := int(Game.residents[0].id)
	_expect(Game.train_stat(rid, "body"), "training starts")
	hud._open_tab("gig", false)
	var page = hud._pages["gig"]
	page.refresh()
	await main.get_tree().process_frame
	var found_training := false
	for child in page._missions.get_children():
		if child is Label and "训练" in child.text:
			found_training = true
	_expect(found_training, "training task renders in gig panel")
	var card = page._list.get_child(0)
	Game.missions[0]["left"] = int(Game.missions[0]["left"]) - 1
	page.refresh()
	_expect(page._list.get_child(0) == card and not card.is_queued_for_deletion(), "countdown preserves gig cards")
	var before := int(Game.residents[0].stats["body"])
	for i in Game.TRAIN_HOURS * Game.TICKS_PER_HOUR:
		Game._tick_missions()
	_expect(Game.missions.is_empty() and int(Game.residents[0].stats["body"]) > before, "training completes and restores resident")
	hud._slide_drawer(true, false)
	_expect(is_equal_approx(hud._drawer.offset_right - hud._drawer.offset_left, 480.0), "drawer starts at 480px")
	hud._slide_drawer(false, true)
	await main.get_tree().create_timer(0.25).timeout
	hud._slide_drawer(true, true)
	await main.get_tree().create_timer(0.25).timeout
	_expect(is_equal_approx(hud._drawer.offset_right - hud._drawer.offset_left, 480.0), "drawer animation preserves width")

	_fresh()
	Game.set_speed(3)
	hud._on_news_paper("first", "one")
	hud._on_news_paper("second", "two")
	_expect(hud._news_title.text == "first" and Game.speed == 0, "news queues instead of overwriting")
	Game.set_speed(1)
	_expect(Game.speed == 0, "speed cannot bypass modal pause")
	hud._dismiss_news()
	_expect(hud._news_title.text == "second" and Game.speed == 0, "next news stays paused")
	hud._dismiss_news()
	_expect(Game.speed == 3, "news restores original speed")
	Game.set_speed(0)
	hud._on_news_paper("paused", "")
	hud._dismiss_news()
	_expect(Game.speed == 0, "news preserves manual pause")
	Game.set_speed(2)
	Game.pause_for("intro")
	Game.intro_warning = true
	hud._on_intro_boss("test", 24, 200)
	hud._on_news_paper("after intro", "")
	_expect(not hud._news.visible and hud._news_queue.size() == 1, "intro defers news")
	hud._dismiss_intro()
	_expect(hud._news.visible and Game.speed == 0, "intro hands pause to news")
	hud._dismiss_news()
	_expect(Game.speed == 2, "nested modal restores original speed")
	Game.set_speed(0)
	hud._on_news_paper("stale", "")
	Game.new_game()
	_expect(not hud._news.visible and hud._news_queue.is_empty() and not Game.has_modal_pause(), "new session clears stale dialogs")

	_fresh()
	var path := "user://tests/recovery/slot.json"
	var first: Dictionary = Game.to_state()
	first["v"] = 1
	first["money"] = 111
	_expect(Save.write_state(first, path), "v1 save writes and migrates")
	var second: Dictionary = first.duplicate(true)
	second["money"] = 222
	_expect(Save.write_state(second, path), "atomic replace existing save")
	_expect(int(Save.read_state(path).get("money", -1)) == 222, "latest save loaded")
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string("{broken")
	file.close()
	var recovered := Save.read_state(path)
	_expect(int(recovered.get("money", -1)) == 111 and int(recovered.get("v", 0)) == 2, "corrupt main recovers migrated backup")
	_expect(Save.write_state(second, path), "saving after recovery succeeds")
	_expect(int(Save._read_file(path + ".bak").get("money", -1)) == 111, "bad main never replaces valid backup")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	_expect(int(Save.read_state(path).get("money", -1)) == 111, "missing main recovers backup")
	var invalid: Dictionary = first.duplicate(true)
	invalid["v"] = 999
	_expect(not Save.write_state(invalid, path), "future save version refused")
	invalid = first.duplicate(true)
	invalid["residents"][0]["pos"] = []
	_expect(Save.migrate(invalid).is_empty(), "invalid resident rejected before load")
	_expect(Save.migrate({}).is_empty(), "empty state rejected")
	_expect(Save.slot_path() != Save.PATH, "test saves isolated from player progress")
	# 音乐资源和场景优先级：不播放声音也能验证每个界面的选曲。
	var score = preload("res://scripts/core/music.gd").new()
	for cue in score.TRACKS:
		var stream: AudioStream = score._stream(String(score.TRACKS[cue]))
		_expect(stream is AudioStreamOggVorbis, "compressed soundtrack loads: " + String(cue))
		if stream is AudioStreamOggVorbis:
			_expect(stream.loop and stream.get_length() >= 80.0, "full-length looping soundtrack: " + String(cue))
	for row in [[true, true, 0, "research", "menu"], [false, true, 1, "people", "boss"],
		[false, false, 0, "build", "district_night"], [false, false, 3, "expand", "district_night"],
		[false, false, 1, "build", "district_day"], [false, false, 2, "", "district_day"],
		[false, false, 2, "people", "residents"], [false, false, 2, "gig", "contracts"],
		[false, false, 2, "threat", "contracts"], [false, false, 2, "armory", "market"],
		[false, false, 2, "research", "technology"], [false, false, 2, "cyber", "technology"],
		[false, false, 2, "combos", "milestones"], [false, false, 2, "ach", "milestones"],
		[false, true, 2, "result", "milestones"]]:
		_expect(score.track_for_state(row[0], row[1], row[2], row[3]) == row[4], "soundtrack routing: " + String(row[3]))
	var contexts: Array = []
	var capture := func(context: String) -> void: contexts.append(context)
	EventBus.music_context_changed.connect(capture)
	hud._open_tab("research", false)
	_expect(contexts.back() == "research", "opening panel sends music context")
	hud._close_drawer(false)
	_expect(contexts.back() == "", "closing panel returns street music context")
	EventBus.music_context_changed.disconnect(capture)
	score.free()
	print("INTEGRATION TOTAL: %d checks, %d failures" % [checks, failures])
	return failures
