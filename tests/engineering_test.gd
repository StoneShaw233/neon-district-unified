extends RefCounted
## 对故障边界和优化前后的行为一致性做回归。
const Save = preload("res://scripts/core/save_game.gd")
const Validator = preload("res://scripts/core/config_validator.gd")
const Graph = preload("res://scripts/sim/layout_graph.gd")
const Mission = preload("res://scripts/sim/mission_record.gd")
var checks := 0
var failures := 0

func _expect(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		print("ENGINEERING FAIL: " + label)

func _fresh() -> void:
	Game.new_game()
	Game.at_menu = false
	Game.set_speed(0)
	Game.money = 100000
	Game.star = Game.MAX_STAR

func run(main) -> int:
	_check_p0(main.hud)
	_check_p1(main.hud)
	_check_p2()
	_fresh()
	var baseline: Dictionary = Game.to_state()
	for edit in [
		["research", {"cyberware_tech": 2}], ["research", {"cyberware_tech": {"left": 1, "total": 5, "rids": [9999]}}],
		["boss", {"id": "berserk"}], ["missions", [{"kind": "train", "left": 1, "stat": "body", "gain": 2, "rids": [9999]}]],
		["tick", -1], ["tick", 0.5], ["speed", 20], ["unlocked_w", 999], ["warehouse", {"knife": "bad"}],
		["rng_state", {}], ["event_name", []], ["research_done", ["missing"]],
	]:
		var invalid: Dictionary = baseline.duplicate(true)
		invalid[edit[0]] = edit[1]
		_expect(Save.migrate(invalid).is_empty(), "reject malformed " + edit[0])
		_expect(not Game.from_state(invalid) and Game.to_state() == baseline, "failed load preserves current session: " + edit[0])
	for edit in [["state", 99], ["stats", {"body": "bad"}], ["needs", {"hunger": -1}], ["implants", {"arm": {"id": "missing", "dur": 2}}], ["mastered", 2]]:
		var invalid: Dictionary = baseline.duplicate(true)
		invalid["residents"][0][edit[0]] = edit[1]
		_expect(Save.migrate(invalid).is_empty(), "reject malformed resident " + edit[0])
	Game.dispatch_gig(int(Game.gig_board[0]["uid"]), [Game.residents[0].id])
	var active: Dictionary = Game.to_state()
	_expect(Game.missions[0] is Mission, "runtime missions have typed records")
	_expect(Game.from_state(active) and Game.to_state() == active, "active typed mission survives save roundtrip")
	var bad_quote := active.duplicate(true)
	bad_quote.missions[0].gig.quote.pay = "bad"
	_expect(not Game.from_state(bad_quote), "invalid dispatch quote rejected")
	var duplicate: Dictionary = active.duplicate(true)
	duplicate["missions"].append(duplicate["missions"][0].duplicate(true))
	_expect(Save.migrate(duplicate).is_empty(), "same resident cannot belong to two missions")
	var notices: Array[String] = []
	var listen := func(message: String) -> void: notices.append(message)
	EventBus.notice.connect(listen)
	var old_money := Game.money
	Game.money = 12345
	Game.tick = -1
	_expect(not Game.save_slot(true), "invalid live state cannot overwrite save")
	_expect(not notices.is_empty() and notices.back().begins_with("存档失败"), "quiet autosave failure is visible")
	Game.tick = int(active["tick"])
	Game.money = old_money
	EventBus.notice.disconnect(listen)
	# 此处故意触发目录创建失败；仅屏蔽这一条已预期的引擎 I/O 日志。
	Engine.print_error_messages = false
	var io_failed := not Save.write_state(active, "res://project.godot/impossible/slot.json")
	Engine.print_error_messages = true
	_expect(io_failed and not Save.last_error.is_empty(), "write failure reports reason")
	var tables := Validator.read_tables()
	_expect(Validator.validate(tables).is_empty(), "shipped tables and resource fallbacks valid")
	for kind in ["duplicate", "range", "reference", "structure", "asset"]:
		var broken := tables.duplicate(true)
		match kind:
			"duplicate": broken["facilities"].append(broken["facilities"][0].duplicate(true))
			"range": broken["gigs"][0]["hours"] = -1
			"reference": broken["research"][0]["unlocks"] = "missing"
			"structure": broken["weapons"][0]["bonus"] = []
			"asset": broken["jobs"][0]["sprite"] = "missing"
		var errors := Validator.validate(broken)
		_expect(not errors.is_empty() and ".json" in errors[0], "config diagnostics locate " + kind)
	# Differential graph test: independent pairwise reference checks all neighboring pairs.
	var random := RandomNumberGenerator.new()
	random.seed = 78123
	for sample in 12:
		var layout: Array = []
		for y in 6:
			for x in 8:
				if random.randf() < 0.65:
					layout.append({"gx": x * 2, "gy": y * 2, "size": 2, "fid": "a" if random.randf() < 0.5 else "b", "theme": "street"})
		var graph = Graph.new(layout)
		var same := true
		for i in layout.size():
			for j in layout.size():
				if i != j and graph.neighbors[i].has(j) != Game._footprints_touch(layout[i], layout[j]):
					same = false
		_expect(same, "adjacency matches pairwise geometry sample %d" % sample)
		var expected := {}
		var seen := {}
		for start in layout.size():
			if seen.has(start):
				continue
			var group := {start: true}
			var queue: Array = [start]
			while not queue.is_empty():
				var current: int = queue.pop_back()
				for j in layout.size():
					if not group.has(j) and Game._footprints_touch(layout[current], layout[j]):
						group[j] = true
						queue.append(j)
			seen.merge(group)
			var covered := {}
			for i in group:
				covered[layout[i]["fid"]] = true
			if covered.size() == 2:
				expected.merge(group)
		_expect(graph.combo_members({"fids": ["a", "b"]}) == expected, "all valid combo clusters preserved %d" % sample)
	_fresh()
	Game.build("neon_noodle", 5, 5)
	Game.build("neon_bar", 10, 5)
	for origin in [Vector2i(0, 0), Vector2i(4, 5), Vector2i(9, 9), Vector2i(19, 14)]:
		var route: Array = Game.approach_path(0, origin)
		var best := 2147483647
		for cell in [Vector2i(4, 5), Vector2i(4, 6), Vector2i(7, 5), Vector2i(7, 6), Vector2i(5, 4), Vector2i(6, 4), Vector2i(5, 7), Vector2i(6, 7)]:
			var reference: Array = Game.resident_path(origin, cell)
			if not reference.is_empty():
				best = mini(best, reference.size())
		_expect(route.size() == best, "cached route has same shortest length as AStar")
		var searches: int = Game.navigation.searches
		Game.approach_path(1, origin)
		_expect(Game.navigation.searches == searches, "same origin reuses BFS across shops")
	var searches: int = Game.navigation.searches
	Game.build("neon_noodle", 1, 1)
	Game.approach_path(0, Vector2i(0, 0))
	_expect(Game.navigation.searches > searches, "construction invalidates navigation cache")
	Game.navigation.invalidate()
	Game.navigation.begin_tick()
	for origin in [Vector2i(0, 3), Vector2i(0, 4), Vector2i(0, 5), Vector2i(0, 6)]:
		Game.approach_path(0, origin)
	_expect(not Game.navigation.can_decide(Vector2i(0, 7)), "cold search budget defers further decisions")
	Game.navigation.begin_tick()
	_expect(Game.navigation.can_decide(Vector2i(0, 7)), "next tick resumes deferred decisions")
	_fresh()
	_expect(Game.dispatch_gig(int(Game.gig_board[0]["uid"]), [Game.residents[0].id]), "dispatch typed gig mission")
	Game._spawn_boss(ConfigDB.bosses[0])
	_expect(Game.dispatch_boss([Game.residents[1].id]), "dispatch typed boss mission")
	var dispatched: Dictionary = Game.to_state()
	_expect(Game.from_state(dispatched) and Game.missions.size() == 2 and Game.to_state() == dispatched, "gig and boss records roundtrip together")
	# UI identity is part of the interaction contract: income and status updates preserve cards.
	var hud = main.hud
	hud._open_tab("armory", false)
	var armory = hud._pages["armory"]
	armory.refresh()
	var buy: Button = armory._rows["knife"]["buy"]
	var card: Node = buy.get_parent().get_parent()
	Game.money = 0
	armory.refresh()
	_expect(buy.disabled and card == armory._rows["knife"]["buy"].get_parent().get_parent() and not card.is_queued_for_deletion(), "income updates army card in place")
	hud._open_tab("cyber", false)
	var cyber = hud._pages["cyber"]
	cyber.refresh()
	var cyber_button: Button = cyber._rows["memory_boost"]["buy"]
	Game.money = 100000
	cyber.refresh()
	_expect(cyber_button == cyber._rows["memory_boost"]["buy"], "cyberware updates existing rows")
	hud._open_tab("people", false)
	var people = hud._pages["people"]
	people.refresh()
	var resident = Game.residents[0]
	var resident_card: Node = people._cards[resident.id]["card"]
	resident.level += 1
	resident.job_id = "netrunner"
	resident.job_name = "网络黑客"
	resident.state = Resident.State.CONSUME
	people.refresh()
	_expect(resident_card == people._cards[resident.id]["card"] and not resident_card.is_queued_for_deletion(), "resident updates preserve card and selection")
	_expect("Lv2" in people._cards[resident.id]["sub"].text, "resident level label updates")
	await main.get_tree().process_frame
	_fresh()
	var inspect = hud._pages["inspect"]
	var selected = Game.residents[0]
	hud.view.selected_bid = -1
	hud.view.selected_rid = selected.id
	inspect.refresh()
	_expect(inspect._need_bars.size() == 3, "resident detail has three needs")
	for wid in ["memory_boost", "synth_lungs", "fortified_ankles"]:
		Game.warehouse[wid] = 1
		Game.install_implant(selected.id, wid)
	inspect.refresh()
	await main.get_tree().process_frame
	var labels := _texts(inspect)
	_expect("神经" in labels and "躯体" in labels and "四肢" in labels, "three implant slots displayed")
	for retired in ["耐久", "维护义体", "精通", "训练", "强化剂", "声望 300"]:
		_expect(not retired in labels, "resident detail hides retired " + retired)
	var removed := false
	for line in inspect._body.get_children():
		if line is HBoxContainer and line.get_child_count() == 2 and _texts(line.get_child(0)).begins_with("神经"):
			line.get_child(1).pressed.emit()
			removed = true
			break
	_expect(removed and not selected.implants.has("neural") and Game.warehouse["memory_boost"] == 1, "neural unequip button returns correct item")
	Game.star = 2
	inspect.refresh()
	_expect(inspect._btn_job.disabled, "job button follows star gate")
	Game.star = 3
	inspect.refresh()
	_expect(not inspect._btn_job.disabled, "job button enabled at star three")
	inspect._open_job_picker()
	await main.get_tree().process_frame
	var picker: GridContainer
	for child in inspect._body.get_children():
		if child is GridContainer:
			picker = child
	_expect(picker != null and picker.get_child_count() == 6, "job picker contains six professions")
	if picker != null:
		for button in picker.get_children():
			if button.text.begins_with("中间人"):
				button.pressed.emit()
				break
	_expect(selected.job_id == "fixer" and not selected.has_passive("combat_gig"), "job picker activates selected current passive")
	hud._open_tab("research", false)
	hud._pages["research"].refresh()
	await main.get_tree().process_frame
	labels = _texts(hud._pages["research"])
	_expect("出售废品" in labels and not "知识点" in labels and not "强化剂" in labels, "workbench UI uses sale instead of knowledge exchange")
	var ui_suite = load("res://tests/ui_layout_test.gd").new()
	failures += await ui_suite.run(main)
	var ground_suite = load("res://tests/grounding_test.gd").new()
	failures += await ground_suite.run(main)
	print("ENGINEERING TOTAL: %d checks, %d failures" % [checks, failures])
	return failures

func _check_p2() -> void:
	Game.new_game()
	Game.set_speed(0)
	Game.build("neon_noodle", 2, 2)
	var paid := Game.payout(Game.residents[0], 0)
	var bid := int(Game.buildings[0].bid)
	Game.remove_bid(bid)
	var book: Dictionary = Game.ledger.back()
	_expect(Game.lifetime_income == paid and book.flows["拆除退款"] == 200, "refund excluded from earnings")
	_expect(book.shops[str(bid)].amount == paid, "demolition retains history")
	Game.star = 3
	Game.build("corp_office", 4, 2)
	Game._office_income()
	_expect(book.flows["办公室"] == 18 and Game.consumer_income == paid, "fixed income separate from sales")
	Game.expand_land("x")
	Game.clear_ruin(Vector2i(20,0))
	_expect(book.flows["征地"] == -1600 and book.flows["废墟清理"] == -25, "expansion and clearing separate")
	var net := 0
	for value in book.flows.values():
		net += int(value)
	_expect(net == Game.money - Game.opening_cash, "cash reconciles")
	for i in 8:
		Game.tick = (i + 1) * Game.TICKS_PER_DAY - 1
		Game._tick()
	_expect(Game.ledger.size() == 7 and Game.ledger.front().day == 3, "seven day retention")
	var saved := Game.to_state()
	_expect(Game.from_state(JSON.parse_string(JSON.stringify(saved))) and Game.ledger.size() == 7, "ledger JSON roundtrip")
	saved.ledger.back().flows["建造"] = "broken"
	_expect(not Game.from_state(saved), "reject malformed flow")
	Game.new_game()
	Game.residents[0].injured_until = 60
	_expect(not Game.dispatch_errand(Game.residents[0].id), "injured cannot run errand")
	var rid: int = Game.residents[1].id
	_expect(Game.dispatch_errand(rid) and not Game.can_send(rid), "errand occupies one resident")
	for i in 239:
		Game._tick_missions()
	_expect(Game.money == 5000 and not Game.errand_available(), "no early payment")
	Game._tick_missions()
	_expect(Game.money == 5150 and Game.can_send(rid) and Game.ledger.back().flows["基础跑腿"] == 150, "errand settles once after 12 hours")

	var offer: Dictionary = Game.gig_board[0]
	var crew := [Game.residents[1].id, Game.residents[2].id, Game.residents[3].id, Game.residents[4].id]
	var preview := Game.MissionService.gig_preview(Game, crew, offer)
	var before := Game.money
	Game.dispatch_gig(offer.uid, crew)
	for person in Game.residents:
		for stat in person.stats:
			person.stats[stat] = 1
	_expect(Game.from_state(JSON.parse_string(JSON.stringify(Game.to_state()))), "locked payout survives disk format")
	for i in preview.ticks:
		Game._tick_missions()
	_expect(Game.money == before + preview.pay and Game.ledger.back().flows["委托"] == preview.pay, "dispatch forecast paid and recorded despite power change")

func _check_p1(hud) -> void:
	_fresh()
	Game.star = 1
	Game.gigs_done = 5
	Game.add_rep(50000)
	Game.add_money(200000)
	Game.build("neon_noodle", 0, 0)
	Game.build("neon_bar", 2, 0)
	_expect(Game.star == 1 and Game.consumer_income == 0, "no promotion from reputation or unrelated cash")
	Game.payout(Game.residents[0], 0)
	_expect(Game.star == 2 and Game.building_lock("secret_server") != "", "first purchase promotes and research gate remains")
	Game.threats_handled = 1
	Game.build("used_cyber_stall", 4, 0)
	_expect(Game.star == 3 and Game.bosses_killed == 0, "small region and handled threat suffice")
	Game.build("weapon_shop", 0, 4)
	Game.build("black_market", 2, 4)
	Game.build("underground_clinic", 4, 4)
	Game.residents[0].level = 5
	Game.residents[1].level = 5
	Game.consumer_income = 14999
	Game._recalc_star()
	_expect(Game.star == 3 and Game.star_progress().remaining.size() == 1, "consumer threshold exclusive of other earnings")
	Game.payout(Game.residents[0], 0)
	_expect(Game.star == 4 and Game.gig_board.any(func(g): return g.star == 4), "full board makes room for elite")
	for i in 3:
		Game.build("neon_noodle", 6 + 2*i, 0)
	for i in 6:
		Game.build("neon_bar", i*2, 8)
	Game.build("neon_mushroom", 19, 14)
	_expect(Game._goal_values().large == 1 and Game._goal_values().shops == 15, "same theme counted once and plants excluded")
	for i in 4:
		Game.build("underground_clinic", 6 + 2*i, 4)
	Game.build("trauma_team_hq", 14, 4)
	Game.elite_gigs_done = 2
	for r in Game.residents:
		for k in r.needs:
			r.needs[k] = 75.0
	Game._recalc_star()
	_expect(Game.star == 4 and Game.star_progress().remaining.size() == 1, "two elites cannot finish")
	while hud._news.visible:
		hud._dismiss_news()
	Game.elite_gigs_done = 3
	Game._recalc_star()
	_expect(Game.star == 5 and hud._news_title.text == "传奇街区落成", "finale with exact targets")
	hud._dismiss_news()
	var completed := Game.to_state()
	_expect(Game.from_state(completed), "five star save reload")
	Game._recalc_star()
	_expect(Game.star == 5 and not hud._news.visible and Game.star_progress().ratio == 1.0, "celebration only once")

func _check_p0(hud) -> void:
	_fresh()
	Game.star = 1
	Game.build("neon_noodle", 2, 2)
	Game.tick = 5 * Game.TICKS_PER_DAY
	for i in 32:
		Game._try_random_boss()
	Game._try_intro_boss()
	_expect(Game.boss.is_empty(), "no threat before first successful gig")
	Game.build("neon_bar", 4, 2)
	Game.build("graffiti_wall", 6, 2)
	Game.payout(Game.residents[0], 0)
	Game.gigs_done = 5
	Game._recalc_star()
	hud._dismiss_news()
	Game._try_intro_boss()
	_expect(Game.boss.get("intro", false) and Game.has_modal_pause(), "first threat pauses for tutorial")
	hud._dismiss_intro()
	var active := Game.to_state()
	_expect(Game.from_state(active) and Game.to_state() == active, "warning survives save/load")
	var cash := Game.money
	for i in Game.BOSS_INTRO_GRACE_HOURS * Game.TICKS_PER_HOUR:
		Game._tick_boss()
	_expect(Game.boss.is_empty() and Game.buildings.any(func(b): return Game.is_hacked(b)), "intro causes one temporary closure")
	_expect(Game.money == cash and Game.bosses_killed == 0 and Game.threats_handled == 1 and Game.star == 3, "loss advances progress without victory rewards")
	_expect(Game.from_state(Game.to_state()) and Game.threats_handled == 1, "handled count persists")
	Game.tick += Game.BOSS_INTERVAL - 1
	for i in 32:
		Game._try_random_boss()
	_expect(Game.boss.is_empty(), "three-day cooldown survives reload")
	active.erase("last_threat_tick")
	active.erase("threats_handled")
	active["boss"]["intro_hits"] = 1
	_expect(Game.from_state(active) and Game.boss.is_empty() and Game.threats_handled == 1, "legacy intro cannot hit twice")
	_fresh()
	Game.build("neon_mushroom", 0, 0)
	_expect(Game.maxed_building_count() == 0, "decorations do not count as upgrades")
	Game.build("neon_noodle", 2, 2)
	Game.build("neon_bar", 4, 2)
	Game._spawn_boss(ConfigDB.bosses[3])
	Game.boss["target_bid"] = Game.buildings[1]["bid"]
	Game.boss["attack_in"] = 1
	_expect(not Game.dispatch_boss([Game.residents[0].id]), "reject team arriving after attack")
	Game._tick_boss()
	_expect(Game.boss.is_empty() and Game.buildings[1]["damaged"] and not Game.buildings[2]["damaged"], "swarm hits only once")
	Game._spawn_boss(ConfigDB.bosses[0])
	Game.boss["target_bid"] = Game.buildings[1]["bid"]
	Game.boss["attack_in"] = 1
	Game._tick_boss()
	_expect(Game.buildings.size() == 3 and Game.ruins.is_empty(), "repeated damage never demolishes")
	_fresh()
	Game.build("weapon_shop", 0, 0)
	Game.build("black_market", 2, 0)
	Game.build("underground_clinic", 4, 0)
	Game._spawn_boss(ConfigDB.bosses[0])
	var team := [Game.residents[0].id]
	var boosted := roundi(Game.team_power(team, "combat") * 1.15)
	Game.boss["power"] = boosted
	Game.boss["attack_in"] = Game.TICKS_PER_HOUR
	hud.boss_picked.assign(team)
	hud._pages["threat"].refresh()
	var labels := _texts(hud._pages["threat"])
	_expect(("%d / %d" % [boosted, boosted]) in labels and "距袭击 1 小时" in labels, "outlaw bonus and attack deadline shown")
	_expect(Game.dispatch_boss(team), "allow arrival on last tick")
	for i in Game.TICKS_PER_HOUR:
		Game._tick_missions()
		Game._tick_boss()
	_expect(Game.bosses_killed == 1 and Game.threats_handled == 1 and not Game.residents[0].injured(Game.tick), "preview matches full victory on deadline")
	_fresh()
	Game.residents.clear()
	Game.rep = 0
	Game.tick = 6 * Game.TICKS_PER_DAY
	Game._natural_immigration()
	_expect(Game.residents.size() == 1, "empty district recovers without reputation")
	_expect(Game.expand_area("x") == 30 and Game.expand_area("y") == 40 and not Game.expand_land("z"), "expansion axes and invalid input")
	Game.expand_land("x")
	hud._pages["expand"].refresh()
	_expect("新增 44 格" in _texts(hud._pages["expand"]), "south preview uses expanded width")
	var before := Game.ruins.size()
	Game.expand_land("y")
	_expect(Game.ruins.size() - before == 44, "actual south expansion matches preview")

func _texts(node: Node) -> String:
	if node.is_queued_for_deletion():
		return ""
	var value := ""
	if node is Label or node is Button:
		value = node.text + "\n"
	for child in node.get_children():
		value += _texts(child)
	return value
