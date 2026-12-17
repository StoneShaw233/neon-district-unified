extends RefCounted
## 导航、模态遮挡、真实数据与窗口布局的交互回归。
var checks := 0
var failures := 0

func _expect(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		print("UI LAYOUT FAIL: " + message)

func run(main) -> int:
	Game.new_game()
	Game.at_menu = false
	Game.set_speed(0)
	var hud = main.hud
	hud.show()
	await main.get_tree().process_frame
	_expect(not hud._drawer_open and not hud._drawer.visible, "new game starts with unobstructed map")
	_expect(hud._nav_icons.size() == 6, "six primary navigation entries")
	_expect(not hud._menu.visible, "pausing does not open menu")
	await _click(hud._fold, main)
	_expect(not hud._goal_body.visible and hud._goal_card.size.y < 70, "folding frees map space")
	await _click(hud._fold, main)
	_expect(hud._goal_body.visible, "goals can reopen")
	await _click(hud._rail_buttons["build"], main)
	await main.get_tree().create_timer(0.22).timeout
	_expect(hud._drawer_open and hud._pages["build"].visible, "real mouse click opens build catalog")
	_expect(not hud._goal_card.visible, "catalog does not cover goal card")
	hud.on_build("neon_noodle")
	_expect(not hud._drawer_open and main.world.build_mode == "neon_noodle", "choosing facility clears map space and keeps tool active")
	await main.get_tree().create_timer(0.22).timeout
	await _click(hud._rail_buttons["people"], main)
	_expect(hud._tab == "people" and main.world.build_mode.is_empty(), "switching page cancels placement")
	hud._close_drawer(false)
	await _click(hud._rail_buttons["more"], main)
	_expect(hud._more.visible, "more popup opens")
	await _click(hud._rail_buttons["cyber"], main)
	_expect(hud._tab == "cyber" and not hud._more.visible, "secondary page remains reachable")
	hud._close_drawer(false)
	Game.money = 100000
	Game.star = Game.MAX_STAR
	Game.build("neon_noodle", 2, 2)
	var building: Dictionary = Game.buildings[0]
	main.world.selected_bid = int(building["bid"])
	main.world.selected_rid = -1
	var inspect = hud._pages["inspect"]
	inspect.refresh()
	_expect(inspect.visible and inspect._btn_rotate.visible, "context inspector includes building controls")
	var before: Dictionary = Game.to_state()
	inspect._btn_rotate.pressed.emit()
	_expect(int(building["rot"]) == 1 and int(building["level"]) == 1 and Game.money == before["money"], "rotation does not charge or upgrade building")
	_expect(Game.buildings_moved == before["buildings_moved"] and Game.residents[0].pos == Vector2(before["residents"][0]["pos"][0], before["residents"][0]["pos"][1]), "rotation does not move residents or count as relocation")
	building["income_acc"] = 432
	building["visits"] = 24
	hud._open_tab("business", false)
	hud._pages["business"].refresh()
	var books = hud._pages["business"]
	_expect("建造" in _text(books) and "€400" in _text(books), "daily ledger shows actual costs")
	books._mode.pressed.emit()
	_expect(_text(hud._pages["business"]).contains("€432"), "business ranking uses actual building income")
	_expect(_text(hud._pages["business"]).contains("24"), "business overview uses actual visits")
	hud._close_drawer(false)
	hud._on_notice("first")
	hud._on_notice("second")
	_expect(hud._notice_box.get_child_count() == 1 and _text(hud._notice_box).contains("second"), "only latest notice occupies map space")
	Game.set_speed(2)
	hud._toggle_menu()
	_expect(Game.speed == 0 and hud._menu.visible and hud._modal_shade.visible, "menu pauses and shades background")
	await _click(hud._rail_buttons["build"], main)
	_expect(not hud._drawer_open, "modal shade blocks navigation clicks")
	hud._resume_play()
	_expect(Game.speed == 2 and not hud._modal_shade.visible, "menu resumes previous speed")
	Game.set_speed(0)
	hud._toggle_menu()
	hud._resume_play()
	_expect(Game.speed == 0 and not hud._menu.visible, "menu preserves intentional pause")
	var returned := [false]
	var listen := func() -> void: returned[0] = true
	EventBus.return_to_menu.connect(listen)
	Game.set_speed(2)
	hud._toggle_menu()
	for child in hud._menu.get_child(0).get_children():
		if child is Button and child.text == "返回主菜单":
			child.pressed.emit()
	_expect(returned[0] and not Game.has_modal_pause() and not hud._menu.visible, "return home releases menu pause reason")
	EventBus.return_to_menu.disconnect(listen)
	Game.set_speed(0)
	hud._on_news_paper("headline", "test")
	_expect(hud._modal_shade.visible, "news also blocks background")
	hud._dismiss_news()
	hud._sync_modals()
	_expect(not hud._modal_shade.visible, "closing last dialog removes shade")
	var window: Window = main.get_tree().root
	var original: Vector2i = window.size
	for dimensions in [Vector2i(1280, 720), Vector2i(1600, 900), Vector2i(1024, 768), Vector2i(1920, 1080)]:
		window.size = dimensions
		await main.get_tree().process_frame
		await main.get_tree().process_frame
		hud._layout_hud()
		inspect.refresh()
		var bounds: Rect2 = hud.get_global_rect()
		_expect(bounds.grow(1).encloses(hud._dock.get_global_rect()), "navigation fits window " + str(dimensions))
		_expect(bounds.grow(1).encloses(inspect.get_global_rect()), "inspector fits window " + str(dimensions))
		_expect(not hud._dock.get_global_rect().intersects(inspect.get_global_rect()), "inspector stays above navigation " + str(dimensions))
		_expect(hud._top.size.x <= bounds.size.x + 1, "top bar fits window " + str(dimensions))
	window.size = original
	await main.get_tree().process_frame
	hud._open_tab("build", false)
	hud.on_build("neon_noodle")
	Game.new_game()
	_expect(main.world.build_mode.is_empty() and not hud._drawer_open and not hud._more.visible, "new session clears stale UI tools")
	Game.set_speed(0)
	Game.build("neon_noodle", 2, 2)
	var paid := Game.payout(Game.residents[0], 0)
	var saved := Game.to_state()
	_expect(Game.ledger.back().flows["居民消费"] == paid and Game.ledger.back().flows["建造"] == -400, "daily classifications")
	_expect(Game.from_state(saved) and Game.money - Game.opening_cash == paid - 400, "daily net survives save/load")
	Game.tick = Game.TICKS_PER_DAY - 1
	Game._tick()
	_expect(Game.buildings[0].yesterday_visits == 1 and Game.buildings[0].yesterday_income == paid and Game.buildings[0].today_income == 0, "midnight rolls over actual receipts")
	books.refresh()
	books._prev.pressed.emit()
	_expect("已结算" in _text(books) and "居民消费" in _text(books), "yesterday remains available")
	books._next.pressed.emit()
	_expect("今日" in _text(books) and not "居民消费" in _text(books), "today does not repeat yesterday")
	saved.erase("ledger")
	saved.erase("opening_cash")
	saved.erase("history_start_day")
	for field in ["today_visits", "today_income", "yesterday_visits", "yesterday_income"]:
		saved.buildings[0].erase(field)
	_expect(Game.from_state(saved) and Game.opening_cash == Game.money and Game.history_start_day > Game.day(), "old saves label incomplete history")
	_expect(Game.ledger.back().partial and Game.ledger.back().shops.is_empty(), "P1 saves do not invent shop history")
	var gig: Dictionary = Game.gig_board[0]
	Game.residents[0].injured_until = Game.tick + 100
	var team: Array = hud.recommend_team(gig.power, gig.need)
	_expect(not team.is_empty() and team.size() <= Game.MAX_SQUAD and not team.has(Game.residents[0].id), "suggest eligible team only")
	var forecast := Game.MissionService.gig_preview(Game, team, gig)
	var balance := Game.money
	_expect(Game.dispatch_gig(gig.uid, team) and Game.missions[0].left == forecast.ticks, "duration matches forecast")
	for i in forecast.ticks:
		Game._tick_missions()
	_expect(Game.money - balance == forecast.pay and Game.rep == maxi(0, forecast.rep), "forecast agrees with payout")
	for step in ConfigDB.tutorial_steps:
		Game._tutorial_done[step.id] = true
	hud._tick_goal_card()
	_expect("下一目标" in hud._goal_title.text and not hud._goal_action.visible, "star goals replace completed tutorial")
	print("UI LAYOUT TOTAL: %d checks, %d failures" % [checks, failures])
	return failures

func _click(button: Control, main) -> void:
	await main.get_tree().process_frame
	var point := button.get_global_rect().get_center()
	var motion := InputEventMouseMotion.new()
	motion.position = point
	main.get_viewport().push_input(motion, true)
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = point
		event.pressed = down
		main.get_viewport().push_input(event, true)
	await main.get_tree().process_frame

func _text(node: Node) -> String:
	if node.is_queued_for_deletion():
		return ""
	var value := ""
	if node is Label or node is Button:
		value += node.text
	for child in node.get_children():
		value += _text(child)
	return value
