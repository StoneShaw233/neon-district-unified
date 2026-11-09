extends RefCounted
## 系统行为回归；只在 --selftest 入口加载，不随常规游戏执行。

func selftest_simplified() -> int:
	var result := [0, 0]
	var expect := func(ok: bool, label: String) -> void:
		result[0] += 1
		if not ok:
			result[1] += 1
			print("SIMPLIFIED FAIL: " + label)
	Game.new_game()
	Game.at_menu = false
	Game.set_speed(0)
	expect.call(ConfigDB.job_list.size() == 6, "six professions available")
	var routes := {}
	for r in Game.residents:
		routes[r.power_key] = true
	expect.call(routes.has_all(["combat", "hack", "social"]), "starting team covers all routes")
	var r = Game.residents[0]
	for job in ConfigDB.job_list:
		r.job_id = job["id"]
		r.level = 1
		r.xp = 0
		for stat in r.stats:
			r.stats[stat] = 20
		Game._grant_xp(r, 30)
		expect.call(r.level == 2, "level up " + r.job_id)
		for stat in r.stats:
			expect.call(r.stats[stat] == 20 + int(job["growth"].get(stat, 0)), "profession growth " + r.job_id + ":" + stat)
	Game._grant_xp(r, 1000000)
	expect.call(r.level == 10 and r.xp == 0, "large XP capped at level 10")
	var max_stats: Dictionary = r.stats.duplicate()
	Game._grant_xp(r, 1000000)
	expect.call(r.stats == max_stats and r.xp == 0, "max level cannot keep growing")
	Game.star = 3
	Game.money = 100000
	Game.rep = 0
	r.state = Resident.State.AWAY
	expect.call(not Game.can_change_job(r.id), "no job change while away")
	r.state = Resident.State.IDLE
	r.injured_until = Game.tick + 20
	expect.call(not Game.can_change_job(r.id), "no job change while injured")
	r.injured_until = 0
	Game.money = Game.JOB_CHANGE_COST - 1
	expect.call(not Game.change_job(r.id, "fixer"), "job change requires funds")
	Game.money = 100000
	for jid in ["solo", "fixer", "netrunner", "street_samurai", "techie", "media"]:
		var before_money := Game.money
		var old_stats: Dictionary = r.stats.duplicate()
		expect.call(Game.change_job(r.id, jid), "switch profession " + jid)
		expect.call(Game.money == before_money - Game.JOB_CHANGE_COST and Game.rep == 0, "only money charged")
		expect.call(r.stats == old_stats and r.level == 10, "base growth kept")
		expect.call(r.passive_ids() == [ConfigDB.jobs[jid]["passive"]], "only current passive survives")
	var duplicate = Game.residents[1]
	duplicate.job_id = "media"
	expect.call(is_equal_approx(Game.team_rep_mult([r.id, duplicate.id]), 1.2), "media team effect does not stack")
	duplicate.job_id = "fixer"
	r.job_id = "fixer"
	expect.call(is_equal_approx(Game.team_reward_mult([r.id, duplicate.id]), 1.15), "fixer reward does not stack")
	r.job_id = "street_samurai"
	duplicate.job_id = "street_samurai"
	var base := Game.team_power([r.id, duplicate.id], "combat")
	expect.call(Game.gig_team_power([r.id, duplicate.id], "combat") == int(round(base * 1.15)), "samurai preview applies once")
	r.job_id = "netrunner"
	duplicate.job_id = "netrunner"
	base = Game.team_power([r.id, duplicate.id], "hack")
	expect.call(Game.gig_team_power([r.id, duplicate.id], "hack") == int(round(base * 1.15)), "netrunner preview applies once")
	Game.warehouse.clear()
	for wid in ["memory_boost", "synth_lungs", "fortified_ankles", "reflex_tuner"]:
		Game.warehouse[wid] = 1
		var money_before := Game.money
		expect.call(Game.install_implant(r.id, wid), "install or replace " + wid)
		expect.call(Game.money == money_before, "free installation")
	expect.call(r.implants.size() == 3 and r.implants.has_all(["neural", "body", "limbs"]), "three slots")
	expect.call(Game.warehouse["memory_boost"] == 1 and r.implant_bonus("intelligence") == 0, "replaced implant returned and inactive")
	var state := Game.to_state()
	expect.call(Game.from_state(state), "three slots load correctly")
	r = Game.resident_by_id(r.id)
	expect.call(r.implants.size() == 3 and r.implant_bonus("body") == 8, "equipped bonuses survive load")
	r.state = Resident.State.AWAY
	expect.call(not Game.unequip_implant(r.id, "body"), "cannot alter away resident implants")
	r.state = Resident.State.IDLE
	expect.call(Game.unequip_implant(r.id, "body") and Game.warehouse["synth_lungs"] == 1, "unequip returns inventory")
	var Save := preload("res://scripts/core/save_game.gd")
	var bad := Game.to_state()
	bad["residents"][0]["implants"]["body"] = {"id": "memory_boost"}
	expect.call(Save.migrate(bad).is_empty(), "reject implant in wrong slot")
	bad = Game.to_state()
	bad["residents"][0]["implants"]["neural"]["dur"] = 0
	expect.call(Save.migrate(bad).is_empty(), "reject obsolete durability field")
	for version in [1, 2]:
		bad = Game.to_state()
		bad["v"] = version
		expect.call(Save.migrate(bad).is_empty(), "old rule version cannot silently load")
	r.job_id = "fixer"
	Game.boss = {"id": "berserk", "kind": "smash", "name": "test", "power": 1, "pay": 100, "rep": 10}
	var money_before_boss := Game.money
	var rep_before_boss := Game.rep
	var Mission := preload("res://scripts/sim/mission_record.gd")
	Game._resolve_boss([r.id], Mission.new({"kind": "boss", "boss_id": "berserk", "rids": [r.id], "left": 0}))
	expect.call(Game.money == money_before_boss + 100 and Game.rep == rep_before_boss + 10, "gig profession rewards do not modify boss rewards")
	r.job_id = "solo"
	Game._hurt_team([r.id], 1.0, 10, false)
	expect.call(r.injured_until == Game.tick + 10, "gig injury passive does not modify boss injuries")
	r.injured_until = 0
	var path := "user://tests/simplified-legacy/slot.json"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	for suffix in ["", ".bak", ".legacy-v2.json", ".bak.legacy-v1.json"]:
		if FileAccess.file_exists(path + suffix):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path + suffix))
	var legacy := "{\"v\":2,\"money\":123,\"old_data\":\"preserve\"}"
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(legacy)
	file.close()
	file = FileAccess.open(path + ".bak", FileAccess.WRITE)
	file.store_string("{\"v\":1,\"money\":99}")
	file.close()
	expect.call(not Save.legacy_message(path).is_empty() and Save.read_state(path).is_empty(), "old save has explicit restart notice")
	expect.call(Save.write_state(Game.to_state(), path), "new save succeeds after legacy backup")
	expect.call(FileAccess.get_file_as_string(path + ".legacy-v2.json") == legacy, "legacy main preserved byte for byte")
	expect.call(FileAccess.file_exists(path + ".bak.legacy-v1.json"), "legacy backup also preserved")
	expect.call(Save.legacy_message(path).is_empty(), "valid new save removes restart notice")
	expect.call(Save.write_state(Game.to_state(), path), "repeated save succeeds without new backup names")
	expect.call(FileAccess.get_file_as_string(path + ".legacy-v2.json") == legacy, "repeated save keeps original legacy snapshot")
	Game.new_game()
	Game.at_menu = false
	Game.set_speed(1)
	Game._process(0.25)
	expect.call(Game.tick == 1, "one tick per quarter second at 1x")
	Game.set_speed(0)
	Game.tick = 20
	expect.call(Game.hour_of_day() == 1, "20 ticks per hour")
	Game.tick = 120
	expect.call(Game.hour_of_day() == 6 and Game.period() == 1, "six hour periods")
	Game.tick = 480
	expect.call(Game.day() == 2 and Game.hour_of_day() == 0, "24 hour day wraps correctly")
	print("SIMPLIFIED TOTAL: %d checks, %d failures" % result)
	return result[1]

func _test_legend_building(fid: String, gx: int, gy: int) -> void:
	var f: Dictionary = ConfigDB.get_facility(fid)
	Game.buildings.append({
		"bid": Game._next_bid, "fid": fid, "name": f["name"], "theme": f["theme"],
		"tag": f.get("tag", ""), "satisfy": {}, "base_income": int(f["income"]),
		"cost": int(f["cost"]), "level": 1, "gx": gx, "gy": gy, "size": int(f["size"]),
		"rot": 0, "visits": 0, "damaged": false, "disabled_until": 0,
	})
	Game._next_bid += 1
	Game._reindex_occupancy()
	Game._region_dirty = true
	Game._scan_combos()

## 交换（年度大赏与周目结算，阶段 12）

## 年度大赏：收入最高的建筑 + 讨伐贡献最高的居民，各发一笔奖金。
func selftest_stage2() -> int:
	var fails := 0
	Game.new_game()
	if ConfigDB.job_list.size() != 6:
		print("STAGE2 FAIL: expected six professions")
		fails += 1
	var r = Game.residents[0]
	Game._grant_xp(r, 99999)
	if r.level != 10 or r.xp != 0:
		print("STAGE2 FAIL: level cap / excess XP")
		fails += 1
	Game.star = 2
	if Game.can_change_job(r.id):
		print("STAGE2 FAIL: job change before star 3")
		fails += 1
	Game.star = 3
	var before := Game.money
	var reputation := Game.rep
	var stats: Dictionary = r.stats.duplicate()
	if not Game.change_job(r.id, "fixer") or Game.money != before - Game.JOB_CHANGE_COST or Game.rep != reputation:
		print("STAGE2 FAIL: job change conditions or cost")
		fails += 1
	if r.level != 10 or r.stats != stats or r.has_passive("combat_gig") or not r.has_passive("fixer_reward"):
		print("STAGE2 FAIL: job change keeps old passive or changes base stats")
		fails += 1
	var state := Game.to_state()
	if not Game.from_state(state) or Game.to_state() != state:
		print("STAGE2 FAIL: save/load roundtrip")
		fails += 1
	if fails == 0:
		print("STAGE2 PASS: six jobs / level 10 / current passive / paid job change")
	return fails

func selftest_stage11() -> int:
	var fails := 0
	if ConfigDB.gig_templates.size() != 25:
		print("STAGE11 FAIL: gigs=%d (want 25)" % ConfigDB.gig_templates.size())
		fails += 1
	var seen := {}
	for g in ConfigDB.gig_templates:
		var gid := String(g["id"])
		if seen.has(gid):
			print("STAGE11 FAIL: duplicate id %s" % gid)
			fails += 1
		seen[gid] = true
	for t in ["劫持", "清剿", "提取", "快递", "破坏"]:
		var has_t1 := false
		for g in ConfigDB.gig_templates:
			if String(g["type"]) == t and int(g["star"]) == 1:
				has_t1 = true
		if not has_t1:
			print("STAGE11 FAIL: %s 缺少 1 星入门委托" % t)
			fails += 1
	if fails == 0:
		print("STAGE11 PASS: gigs=%d 五大类 1 星齐全" % ConfigDB.gig_templates.size())
	else:
		print("STAGE11 FAIL: %d 项失败" % fails)
	return fails

## 自动化自检（阶段 4）：武器购买、装备/卸下、战力加成、存档往返。
func selftest_stage4() -> int:
	var fails := 0
	if ConfigDB.weapon_list.size() != 11:
		print("STAGE4 FAIL: weapons=%d (want 11)" % ConfigDB.weapon_list.size())
		fails += 1
	if not Game.buy_weapon("knife"):
		print("STAGE4 FAIL: buy knife refused")
		fails += 1
	if int(Game.warehouse.get("knife", 0)) != 1:
		print("STAGE4 FAIL: warehouse=%s" % str(Game.warehouse))
		fails += 1
	var r = Game.residents[0]
	var before: int = Game.battle_power(r, "combat")
	if not Game.equip_weapon(int(r.id), "knife"):
		print("STAGE4 FAIL: equip refused")
		fails += 1
	var after: int = Game.battle_power(r, "combat")
	if r.weapon_power("combat") != 5 or after < before + 5:
		print("STAGE4 FAIL: combat power %d -> %d (want >= +5)" % [before, after])
		fails += 1
	if not Game.unequip_weapon(int(r.id)):
		print("STAGE4 FAIL: unequip refused")
		fails += 1
	if int(Game.warehouse.get("knife", 0)) != 1 or String(r.weapon_id) != "":
		print("STAGE4 FAIL: after unequip wh=%s wid=%s" % [str(Game.warehouse), String(r.weapon_id)])
		fails += 1
	Game.equip_weapon(int(r.id), "knife")
	var state := Game.to_state()
	Game.from_state(state)
	var r2 = Game.resident_by_id(int(r.id))
	if r2 == null or String(r2.weapon_id) != "knife" or int(Game.warehouse.get("knife", 0)) != 0:
		print("STAGE4 FAIL: save/load roundtrip")
		fails += 1
	if fails == 0:
		print("STAGE4 PASS: weapons=%d 装备/卸下/存档往返正常" % ConfigDB.weapon_list.size())
	else:
		print("STAGE4 FAIL: %d 项失败" % fails)
	return fails

## 自动化自检（阶段 5）：义体购买/安装/耐久/维护、垃圾赠礼、强化剂、掉落、存档。
func selftest_stage5() -> int:
	var fails := 0
	Game.new_game()
	Game.star = 5
	Game.money = 10000
	Game.build("underground_clinic", 18, 0)
	Game.build("cyberware_shop", 18, 2)
	var r = Game.residents[0]
	if ConfigDB.cyberware_list.size() != 6 or not Game.buy_implant("memory_boost") or not Game.install_implant(r.id, "memory_boost"):
		print("STAGE5 FAIL: implant purchase / install")
		fails += 1
	Game.warehouse["reflex_tuner"] = 1
	if not Game.install_implant(r.id, "reflex_tuner") or r.implant_bonus("intelligence") != 0 or r.implant_bonus("reflex") != 10 or Game.warehouse["memory_boost"] != 1:
		print("STAGE5 FAIL: replacing implant returns old item and replaces bonus")
		fails += 1
	if not Game.unequip_implant(r.id, "neural") or not r.implants.is_empty() or Game.warehouse["reflex_tuner"] != 1:
		print("STAGE5 FAIL: unequip")
		fails += 1
	Game.install_implant(r.id, "memory_boost")
	Game.junk = 2
	r.needs["hunger"] = 10.0
	if not Game.gift(r.id) or Game.junk != 1 or r.needs["hunger"] != 35.0:
		print("STAGE5 FAIL: gift")
		fails += 1
	var state := Game.to_state()
	if not Game.from_state(state) or Game.residents[0].implants != {"neural": {"id": "memory_boost"}}:
		print("STAGE5 FAIL: implant save/load")
		fails += 1
	if fails == 0:
		print("STAGE5 PASS: six implants / replace / unequip / gifts / save")
	return fails

func selftest_stage7() -> int:
	var fails := 0
	if Game.TICKS_PER_DAY != Game.TICKS_PER_HOUR * 24 or Game.TICKS_PER_PERIOD != Game.TICKS_PER_HOUR * 6 or not is_equal_approx(float(Game.TICKS_PER_DAY) / Game.TPS, 120.0):
		print("STAGE7 FAIL: clock conversion")
		fails += 1
	if Game.has_method("train_stat") or Game.has_method("repair_implants") or Game.has_method("exchange_stim"):
		print("STAGE7 FAIL: retired APIs still active")
		fails += 1
	# Stage 8 relies on stage 6's existing layout. Do not reset that fixture.
	if fails == 0:
		print("STAGE7 PASS: 120 seconds/day, 24 hours/day, retired systems removed")
	return fails

func selftest_stage8() -> int:
	var fails := 0
	if ConfigDB.combos.size() != 5:
		print("STAGE8 FAIL: combos=%d (want 5)" % ConfigDB.combos.size())
		fails += 1
	Game.star = 3
	Game.add_money(10000)
	# 赛博秋叶原：面馆(10,12) + 二手义体摊(12,12) + 全息影院(14,12) 贴邻成链。
	if not Game.build("neon_noodle", 10, 12) or not Game.build("used_cyber_stall", 12, 12) or not Game.build("holo_theater", 14, 12):
		print("STAGE8 FAIL: build akihabara")
		fails += 1
	# 黑客帝国：黑客巢穴(2,12) + 数据交易所(4,12) + 秘密服务器(0,12，阶段 6 已建)。
	if not Game.build("netrunner_den", 2, 12) or not Game.build("data_broker", 4, 12):
		print("STAGE8 FAIL: build matrix")
		fails += 1
	Game._scan_combos()
	if not Game._combo_flags.has("akihabara") or not Game.combos_found.has("akihabara"):
		print("STAGE8 FAIL: akihabara not active/discovered")
		fails += 1
	if not Game._combo_flags.has("matrix"):
		print("STAGE8 FAIL: matrix not active")
		fails += 1
	var noodle_idx := -1
	for i in Game.buildings.size():
		if String(Game.buildings[i]["fid"]) == "neon_noodle" and Game._combo_members.get("akihabara", {}).has(i):
			noodle_idx = i
	if noodle_idx < 0 or absf(Game.combo_mult_for(noodle_idx) - 2.5) > 0.001:
		print("STAGE8 FAIL: noodle mult=%.2f" % Game.combo_mult_for(noodle_idx))
		fails += 1
	if absf(Game.tech_gig_time_mult() - 0.7) > 0.001:
		print("STAGE8 FAIL: matrix time mult=%.2f" % Game.tech_gig_time_mult())
		fails += 1
	if absf(Game.fun_decay_scale(Vector2i(13, 11)) - 0.5) > 0.001 or absf(Game.fun_decay_scale(Vector2i(0, 0)) - 1.0) > 0.001:
		print("STAGE8 FAIL: akihabara fun decay scale")
		fails += 1
	# 居民位置不改变战力：netrunner 站到地下主题建筑旁，tech/intelligence 各 +4（战力 +8）。
	var rnr = Game.residents[2]
	rnr.cell = Vector2i(12, 9)
	var far_power: int = Game.battle_power(rnr, "hack")
	rnr.cell = Vector2i(2, 11)
	var near_power: int = Game.battle_power(rnr, "hack")
	if near_power != far_power:
		print("STAGE8 FAIL: region job bonus %d -> %d" % [far_power, near_power])
		fails += 1
	var state := Game.to_state()
	Game.from_state(state)
	if not Game.combos_found.has("akihabara") or not Game._combo_flags.has("akihabara") or not Game._combo_flags.has("matrix"):
		print("STAGE8 FAIL: save/load roundtrip")
		fails += 1
	if fails == 0:
		print("STAGE8 PASS: 相性读表/贴邻激活/发现/倍率 + 居民位置不改变战力/全局效果/存档正常")
	else:
		print("STAGE8 FAIL: %d 项失败" % fails)
	return fails

## 自动化自检（阶段 9）：解锁矩形/扩张废墟/清理/道路与酸雨/拆楼成废墟/存档。
func selftest_stage9() -> int:
	var fails := 0
	if Game.unlocked_w != 20 or Game.unlocked_h != 15:
		print("STAGE9 FAIL: start unlock %dx%d" % [Game.unlocked_w, Game.unlocked_h])
		fails += 1
	if not Game.in_bounds(19, 14) or Game.in_bounds(20, 0) or Game.in_bounds(0, 15):
		print("STAGE9 FAIL: bounds")
		fails += 1
	Game.star = 2
	Game._update_unlock_rect()
	# 阶段 D 起：升星只提高土地上限，实际占地要花钱征地（expand_land）。
	if Game.unlocked_w != 20 or Game.pending_land().x != 4:
		print("STAGE9 FAIL: 上限/待征 w=%d pending=%d" % [Game.unlocked_w, Game.pending_land().x])
		fails += 1
	Game.add_money(5000)
	if not Game.expand_land("x") or Game.unlocked_w != 22:
		print("STAGE9 FAIL: 首次征地 w=%d" % Game.unlocked_w)
		fails += 1
	if not Game.expand_land("x") or Game.unlocked_w != 24:
		print("STAGE9 FAIL: 二次征地 w=%d" % Game.unlocked_w)
		fails += 1
	if not Game.ruins.has(Vector2i(20, 0)) or Game.is_walkable(Vector2i(20, 0)):
		print("STAGE9 FAIL: 新地块应为废墟")
		fails += 1
	if not Game.clear_ruin(Vector2i(20, 0)) or Game.ruins.has(Vector2i(20, 0)) or not Game.is_walkable(Vector2i(20, 0)):
		print("STAGE9 FAIL: clear ruin")
		fails += 1
	if not Game.build_road(Vector2i(0, 3)) or not Game.roads.has(Vector2i(0, 3)):
		print("STAGE9 FAIL: build road")
		fails += 1
	if absf(Game.road_speed_mult(Vector2i(0, 3)) - 1.4) > 0.001 or absf(Game.road_speed_mult(Vector2i(9, 9)) - 1.0) > 0.001:
		print("STAGE9 FAIL: road speed")
		fails += 1
	# 酸雨：道路加成失效并整体降速。
	Game.event_kind = "acid"
	Game.event_until = Game.tick + 100
	if absf(Game.road_speed_mult(Vector2i(0, 3)) - 0.7) > 0.001:
		print("STAGE9 FAIL: acid road speed")
		fails += 1
	Game.event_kind = ""
	Game.event_until = 0
	# 拆楼成废墟。
	if not Game.build("neon_noodle", 18, 10):
		print("STAGE9 FAIL: build for ruin test")
		fails += 1
	var bid := Game.bid_at(Vector2i(18, 10))
	Game.remove_bid(bid, false, true)
	if not Game.ruins.has(Vector2i(18, 10)) or Game.is_walkable(Vector2i(18, 10)) or Game.can_build("neon_noodle", 18, 10):
		print("STAGE9 FAIL: boss ruin")
		fails += 1
	# 道路被建筑覆盖移除。
	if not Game.build_road(Vector2i(16, 12)):
		print("STAGE9 FAIL: road prebuild")
		fails += 1
	if not Game.build("neon_bar", 16, 12) or Game.roads.has(Vector2i(16, 12)):
		print("STAGE9 FAIL: road under building")
		fails += 1
	var state := Game.to_state()
	Game.from_state(state)
	if Game.unlocked_w != 24 or not Game.ruins.has(Vector2i(18, 10)) or not Game.roads.has(Vector2i(0, 3)) or Game.roads.has(Vector2i(16, 12)):
		print("STAGE9 FAIL: save/load roundtrip")
		fails += 1
	if fails == 0:
		print("STAGE9 PASS: 解锁矩形/扩张/废墟清理/道路与酸雨/拆楼废墟/存档正常")
	else:
		print("STAGE9 FAIL: %d 项失败" % fails)
	return fails

## 自动化自检（阶段 10）：星级 6-10 门槛/人数上限/开局城镇/满级与精通/存档。
func selftest_stage10() -> int:
	var fails := 0
	if Game.STAR_REQS.size() != 9 or Game.MAX_STAR != 10 or Game.STAR_TITLES.size() != 11:
		print("STAGE10 FAIL: star table size")
		fails += 1
	Game.star = 1
	if Game.resident_cap() != 8:
		print("STAGE10 FAIL: cap star1=%d" % Game.resident_cap())
		fails += 1
	Game.star = 2
	if Game.resident_cap() != 18:
		print("STAGE10 FAIL: cap star2=%d" % Game.resident_cap())
		fails += 1
	Game.star = 10
	if Game.resident_cap() != 98:
		print("STAGE10 FAIL: cap star10=%d" % Game.resident_cap())
		fails += 1
	Game.star = 1
	var pop_before := Game.residents.size()
	Game._spawn_residents(5)
	if Game.residents.size() != pop_before:
		print("STAGE10 FAIL: spawn over cap")
		fails += 1
	Game.new_game()
	if Game.buildings.size() != 0 or Game.money != 5000 or Game.residents.size() != 8:
		print("STAGE10 FAIL: empty start b=%d money=%d pop=%d" % [Game.buildings.size(), Game.money, Game.residents.size()])
		fails += 1
	# 满级设施：盖一栋面馆并升到满级。
	if not Game.build("neon_noodle", 2, 2):
		print("STAGE10 FAIL: build noodle")
		fails += 1
	var bid0 := Game.bid_at(Vector2i(2, 2))
	if not Game.upgrade(bid0) or not Game.upgrade(bid0):
		print("STAGE10 FAIL: upgrade to max")
		fails += 1
	if Game.maxed_building_count() < 1:
		print("STAGE10 FAIL: maxed count")
		fails += 1
	var r = Game.residents[0]
	r.level = 10
	if Game.highest_resident_level() != 10 or not Game._meets_req({"resident_level": 10}) or Game._meets_req({"resident_level": 11}):
		print("STAGE10 FAIL: resident level condition")
		fails += 1
	# t5 与存档。
	Game.t5_gigs_done = 3
	var state := Game.to_state()
	Game.from_state(state)
	if Game.t5_gigs_done != 3:
		print("STAGE10 FAIL: t5 save/load")
		fails += 1
	if fails == 0:
		print("STAGE10 PASS: 星级6-10/人数上限/开局城镇/等级条件/存档正常")
	else:
		print("STAGE10 FAIL: %d 项失败" % fails)
	return fails

## 自动化自检（阶段 12）：意见气泡/年度大赏/周目保留/存档。
func selftest_stage12() -> int:
	var fails := 0
	var r = Game.residents[0]
	r.needs["hunger"] = 10.0
	Game._refresh_complaints()
	if Game.complaint_text(r.id) != "饿坏了":
		print("STAGE12 FAIL: complaint feedback")
		fails += 1
	if Game.has_method("start_new_cycle") or Game.has_method("_yearly_awards") or EventBus.has_signal("cycle_ready"):
		print("STAGE12 FAIL: retired cycles still reachable")
		fails += 1
	if fails == 0:
		print("STAGE12 PASS: complaints retained, annual awards and NG+ removed")
	return fails

func selftest_buildings() -> int:
	var fails := 0
	# 把 12 栋临时标成实装（仅测试进程内），否则 can_build 锁 99 星。
	var ids12 := ["smuggle_tunnel", "weapon_shop", "black_market", "underground_armory",
		"corp_office", "underground_casino", "data_flower", "mox_hideout",
		"trauma_team_hq", "afterlife_club", "arasaka_branch", "netwatch_hub"]
	for fid in ids12:
		ConfigDB.facilities[fid]["implemented"] = true
	Game.new_game()
	Game.star = 8
	Game.add_money(100000)
	# 武器店回退：三店都没建 → 纯星级解锁。
	if not Game.can_buy_weapon("knife"):
		print("BUILDINGS FAIL: weapon fallback")
		fails += 1
	# 街头主题大型区域（10 栋涂鸦墙连成一块），供传奇建筑解锁。
	var graffiti_pos := [Vector2i(0, 8), Vector2i(2, 8), Vector2i(4, 8), Vector2i(6, 8), Vector2i(8, 8),
		Vector2i(0, 10), Vector2i(2, 10), Vector2i(4, 10), Vector2i(6, 10), Vector2i(8, 10)]
	for p in graffiti_pos:
		if not Game.build("graffiti_wall", p.x, p.y):
			print("BUILDINGS FAIL: graffiti region")
			fails += 1
	# 传奇：企业主题还没有大型区域 → 荒坂点不下去。
	if Game.can_build("arasaka_branch", 14, 8):
		print("BUILDINGS FAIL: legendary without large region")
		fails += 1
	# 走私通道：移速 +5%。
	if not Game.build("smuggle_tunnel", 2, 2):
		print("BUILDINGS FAIL: tunnel build")
		fails += 1
	if absf(Game.resident_speed_bonus() - 0.05) > 0.001:
		print("BUILDINGS FAIL: tunnel speed=%.2f" % Game.resident_speed_bonus())
		fails += 1
	# 企业办公室：固定收入。
	if not Game.build("corp_office", 4, 2):
		print("BUILDINGS FAIL: office build")
		fails += 1
	var m_before := Game.money
	Game._office_income()
	if Game.money <= m_before:
		print("BUILDINGS FAIL: office income")
		fails += 1
	# 数据花丛：科技建筑 +5%。
	if not Game.build("netrunner_den", 6, 2):
		print("BUILDINGS FAIL: netrunner build")
		fails += 1
	var ni := Game.index_of_bid(Game.bid_at(Vector2i(6, 2)))
	var est_before := Game.estimate_income(ni)
	if not Game.build("data_flower", 8, 3):
		print("BUILDINGS FAIL: flower build")
		fails += 1
	var est_after := Game.estimate_income(ni)
	if absf(float(est_after) - float(est_before) * 1.05) > 1.0:
		print("BUILDINGS FAIL: flower %d -> %d" % [est_before, est_after])
		fails += 1
	# 地下赌场：0.3–3 倍随机。
	if not Game.build("underground_casino", 10, 2):
		print("BUILDINGS FAIL: casino build")
		fails += 1
	var ci := Game.index_of_bid(Game.bid_at(Vector2i(10, 2)))
	var est_c := Game.estimate_income(ci)
	var got := Game.payout(Game.residents[0], ci)
	if got < est_c * 0.3 - 1 or got > est_c * 3.0 + 1:
		print("BUILDINGS FAIL: casino pay=%d est=%d" % [got, est_c])
		fails += 1
	# 莫克斯：街头大型区域已有 → 可建；需求下限 60；全图限 1 座。
	if not Game.build("mox_hideout", 12, 8):
		print("BUILDINGS FAIL: mox build")
		fails += 1
	if Game.can_build("mox_hideout", 14, 8):
		print("BUILDINGS FAIL: legendary limit")
		fails += 1
	var r0 = Game.residents[0]
	r0.needs["hunger"] = 50.0
	r0._decay(Game)
	if float(r0.needs["hunger"]) < 60.0:
		print("BUILDINGS FAIL: mox floor")
		fails += 1
	# 创伤小队：每小时治伤。
	_test_legend_building("trauma_team_hq", 16, 8)
	r0.injured_until = Game.tick + 999
	Game._trauma_tick()
	if r0.injured(Game.tick):
		print("BUILDINGS FAIL: trauma heal")
		fails += 1
	# 来生：招高手。
	var pop_before := Game.residents.size()
	Game._recruit_elite()
	if Game.residents.size() != pop_before + 1:
		print("BUILDINGS FAIL: afterlife recruit")
		fails += 1
	# 荒坂：企业收入 ×2。
	var oi := Game.index_of_bid(Game.bid_at(Vector2i(4, 2)))
	var corp_before := Game.estimate_income(oi)
	_test_legend_building("arasaka_branch", 18, 8)
	var corp_after := Game.estimate_income(oi)
	if corp_after < corp_before * 2 - 1:
		print("BUILDINGS FAIL: arasaka x2 %d -> %d" % [corp_before, corp_after])
		fails += 1
	# 网监：Boss 首次动手推迟 4 小时。
	_test_legend_building("netwatch_hub", 18, 10)
	Game._spawn_boss({"id": "berserk", "name": "狂战士", "kind": "smash", "power": 300, "pay": 1000, "rep": 40})
	if int(Game.boss.get("attack_in", 0)) != Game.BOSS_GRACE_HOURS * Game.TICKS_PER_HOUR + 4 * Game.TICKS_PER_HOUR:
		print("BUILDINGS FAIL: netwatch delay=%d" % int(Game.boss.get("attack_in", 0)))
		fails += 1
	Game.boss = {}
	# 武器店三档门槛。
	if not Game.build("weapon_shop", 14, 2):
		print("BUILDINGS FAIL: weapon_shop build")
		fails += 1
	if not Game.can_buy_weapon("knife") or Game.can_buy_weapon("combat_shotgun"):
		print("BUILDINGS FAIL: shop tier 1")
		fails += 1
	if not Game.build("black_market", 16, 2):
		print("BUILDINGS FAIL: black_market build")
		fails += 1
	if not Game.can_buy_weapon("combat_shotgun") or Game.can_buy_weapon("smart_rifle"):
		print("BUILDINGS FAIL: shop tier 2")
		fails += 1
	if not Game.build("underground_armory", 18, 2):
		print("BUILDINGS FAIL: armory build")
		fails += 1
	if not Game.can_buy_weapon("smart_rifle"):
		print("BUILDINGS FAIL: shop tier 3")
		fails += 1
	if fails == 0:
		print("BUILDINGS PASS: 12 栋效果 + 武器店三档门槛正常")
	else:
		print("BUILDINGS FAIL: %d 项失败" % fails)
	return fails

## 自动化自检（压力与后果）：不满搬走 / 破产抵押 / 口碑迁入 / 存档。
func selftest_adverse() -> int:
	var fails := 0
	# 1) 长期不满 → 搬走（只让 0 号居民不满，其余保持满意）。
	Game.new_game()
	Game.tick = 6 * Game.TICKS_PER_DAY
	for i in Game.residents.size():
		var rr = Game.residents[i]
		for k in rr.needs.keys():
			rr.needs[k] = 10.0 if i == 0 else 90.0
	var rid0 := int(Game.residents[0].id)
	var pop0 := Game.residents.size()
	Game._morning_mood()
	if Game.residents.size() != pop0:
		print("STAGE_A FAIL: 第 1 天不应有人走 (pop=%d)" % Game.residents.size())
		fails += 1
	var target = Game.resident_by_id(rid0)
	if target == null or int(target.unhappy_days) != 1:
		print("STAGE_A FAIL: 不满计数 = %s" % ("null" if target == null else str(int(target.unhappy_days))))
		fails += 1
	Game._morning_mood()
	Game._morning_mood()
	if Game.resident_by_id(rid0) != null or Game.residents.size() != pop0 - 1:
		print("STAGE_A FAIL: 满 3 天应搬走 (pop=%d)" % Game.residents.size())
		fails += 1
	# 满意度回升要清零计数。
	var r1 = Game.residents[0]
	for k in r1.needs.keys():
		r1.needs[k] = 95.0
	Game._morning_mood()
	if int(r1.unhappy_days) != 0:
		print("STAGE_A FAIL: 满意后计数未清零")
		fails += 1
	# 2) 破产：第 1 天扣声望，第 3 天抵押最便宜的建筑。
	Game.new_game()
	if not Game.build("neon_noodle", 2, 2):
		print("STAGE_A FAIL: 建面馆失败")
		fails += 1
	Game.rep = 500
	Game.money = 0
	var b_before := Game.buildings.size()
	Game._check_bankruptcy()
	if Game.rep != 500 - Game.BROKE_REP_PENALTY or Game.buildings.size() != b_before or Game._broke_days != 1:
		print("STAGE_A FAIL: 破产第 1 天 rep=%d b=%d" % [Game.rep, Game.buildings.size()])
		fails += 1
	Game._check_bankruptcy()
	Game._check_bankruptcy()
	if Game.buildings.size() != b_before - 1 or Game.money <= 0 or Game._broke_days != 0:
		print("STAGE_A FAIL: 抵押未生效 b=%d money=%d" % [Game.buildings.size(), Game.money])
		fails += 1
	# 3) 口碑迁入：满意度 ≥60 且声望足够，每 4 天来人。
	# 注意 day() = tick / TICKS_PER_DAY + 1，所以第 4 天对应 tick = 3 × 480。
	Game.new_game()
	Game.star = 3
	Game.rep = 1000
	for rr in Game.residents:
		for k in rr.needs.keys():
			rr.needs[k] = 95.0
	Game.tick = 3 * Game.TICKS_PER_DAY
	if Game.day() % Game.IMMIGRATION_DAYS != 0:
		print("STAGE_A FAIL: 测试日设置错误 day=%d" % Game.day())
		fails += 1
	var pop_before := Game.residents.size()
	Game._natural_immigration()
	if Game.residents.size() != pop_before + 1:
		print("STAGE_A FAIL: 迁入 pop=%d day=%d" % [Game.residents.size(), Game.day()])
		fails += 1
	# 满意度太低就不来人。
	Game.new_game()
	Game.star = 3
	Game.rep = 1000
	for rr in Game.residents:
		for k in rr.needs.keys():
			rr.needs[k] = 20.0
	Game.tick = 3 * Game.TICKS_PER_DAY
	var pop_low := Game.residents.size()
	Game._natural_immigration()
	if Game.residents.size() != pop_low:
		print("STAGE_A FAIL: 低满意不该迁入")
		fails += 1
	# 4) 存档往返：不满天数与破产天数。
	Game.residents[0].unhappy_days = 2
	Game._broke_days = 1
	var state := Game.to_state()
	Game.from_state(state)
	if int(Game.residents[0].unhappy_days) != 2 or Game._broke_days != 1:
		print("STAGE_A FAIL: 存档往返 unhappy=%d broke=%d" % [int(Game.residents[0].unhappy_days), Game._broke_days])
		fails += 1
	if fails == 0:
		print("STAGE_A PASS: 不满搬走/清零/破产抵押/口碑迁入/存档正常")
	else:
		print("STAGE_A FAIL: %d 项失败" % fails)
	return fails

## 自动化自检（新手引导）：目标链顺序推进 / 连锁完成 / 存档。
func selftest_tutorial() -> int:
	var fails := 0
	Game.new_game()
	if ConfigDB.tutorial_steps.size() < 5:
		print("STAGE_B FAIL: 目标表只有 %d 条" % ConfigDB.tutorial_steps.size())
		fails += 1
	var first: Dictionary = Game.current_goal()
	if String(first.get("id", "")) != "build1":
		print("STAGE_B FAIL: 首个目标 = %s" % String(first.get("id", "")))
		fails += 1
	# 建 1 栋 → 第一个目标完成，指向下一个。
	if not Game.build("neon_noodle", 2, 2):
		print("STAGE_B FAIL: 建造失败")
		fails += 1
	Game._check_tutorial()
	if not Game._tutorial_done.has("build1"):
		print("STAGE_B FAIL: build1 未完成")
		fails += 1
	if String(Game.current_goal().get("id", "")) == "build1":
		print("STAGE_B FAIL: 目标未推进")
		fails += 1
	# 消费一次 → earn 完成。
	var bi := Game.index_of_bid(Game.bid_at(Vector2i(2, 2)))
	Game.payout(Game.residents[0], bi)
	Game._check_tutorial()
	if not Game._tutorial_done.has("earn"):
		print("STAGE_B FAIL: earn 未完成")
		fails += 1
	Game.build("neon_bar", 4, 2)
	Game._check_tutorial()
	if not Game._tutorial_done.has("combo") or String(Game.current_goal().get("id", "")) != "move1":
		print("STAGE_B FAIL: 相性后应进入搬迁教学")
		fails += 1
	Game.move_building(Game.bid_at(Vector2i(4, 2)), 2, 4)
	Game._check_tutorial()
	if not Game._tutorial_done.has("move1") or Game._tutorial_done.has("clinic"):
		print("STAGE_B FAIL: 搬迁后必须实际补齐医疗")
		fails += 1
	Game.build("underground_clinic", 6, 2)
	Game._check_tutorial()
	if not Game._tutorial_done.has("clinic") or String(Game.current_goal().get("id", "")) != "gig1":
		print("STAGE_B FAIL: 医疗后应学习委托")
		fails += 1
	# 进度统计与存档往返。
	var prog := Game.goal_progress()
	if prog.x != Game._tutorial_done.size() or prog.y != ConfigDB.tutorial_steps.size():
		print("STAGE_B FAIL: 进度 %s" % str(prog))
		fails += 1
	var state := Game.to_state()
	var done_n := Game._tutorial_done.size()
	Game.from_state(state)
	if Game._tutorial_done.size() != done_n or not Game._tutorial_done.has("combo"):
		print("STAGE_B FAIL: 存档往返 done=%d" % Game._tutorial_done.size())
		fails += 1
	if fails == 0:
		print("STAGE_B PASS: 目标链顺序推进/连锁/进度/存档正常（%d 步）" % ConfigDB.tutorial_steps.size())
	else:
		print("STAGE_B FAIL: %d 项失败" % fails)
	return fails

## 自动化自检（成就与统计）：解锁判定/奖励发放/进度/存档。
func selftest_achievements() -> int:
	var fails := 0
	Game.new_game()
	if ConfigDB.achievements.size() < 10:
		print("STAGE_C FAIL: 成就表只有 %d 条" % ConfigDB.achievements.size())
		fails += 1
	# 累计收入成就：给钱 → 检查解锁 + 奖励到账。
	var a_first := _find_ach("first_money")
	if a_first.is_empty():
		print("STAGE_C FAIL: 找不到 first_money")
		fails += 1
	else:
		var need := int(a_first["n"])
		Game.lifetime_income = need
		var m0 := Game.money
		var rep0 := Game.rep
		Game._check_achievements()
		if not Game.achievement_unlocked("first_money"):
			print("STAGE_C FAIL: 累计收入成就未解锁")
			fails += 1
		if Game.money != m0 + int(a_first["money"]) or Game.rep != rep0 + int(a_first["rep"]):
			print("STAGE_C FAIL: 成就奖励未发放 money=%d rep=%d" % [Game.money, Game.rep])
			fails += 1
	# 建筑成就与进度显示。
	if not Game.build("neon_noodle", 2, 2):
		print("STAGE_C FAIL: 建造失败")
		fails += 1
	var a_boom := _find_ach("boom_town")
	if not a_boom.is_empty():
		var pr: Vector2 = Game.achievement_progress(a_boom)
		if pr.x != 1.0 or pr.y != float(int(a_boom["n"])):
			print("STAGE_C FAIL: 进度 %s" % str(pr))
			fails += 1
	# 废墟清理计数：扩一块地清一格。
	var unf := Vector2i(Game.unlocked_w, 0)
	Game.tick = 0
	# 直接制造一格废墟来测计数（避免依赖升星）。
	Game.ruins[Vector2i(0, 0)] = true
	if Game.clear_ruin(Vector2i(0, 0)):
		if Game.ruins_cleared != 1:
			print("STAGE_C FAIL: 废墟计数 = %d" % Game.ruins_cleared)
			fails += 1
	else:
		print("STAGE_C FAIL: clear_ruin 失败")
		fails += 1
	# 义体安装计数。
	Game.warehouse["dermal_weave"] = 1
	if ConfigDB.cyberware.has("dermal_weave"):
		Game.install_implant(int(Game.residents[0].id), "dermal_weave")
		if Game.implants_installed != 1:
			print("STAGE_C FAIL: 义体计数 = %d" % Game.implants_installed)
			fails += 1
	# 存档往返：计数器与成就。
	Game.lifetime_income = 4200
	var done_n := Game.achievement_unlocked_count()
	var state := Game.to_state()
	Game.ruins_cleared = 0
	Game._ach_done.clear()
	Game.from_state(state)
	if Game.lifetime_income != 4200 or Game.ruins_cleared != 1 or Game.achievement_unlocked_count() != done_n:
		print("STAGE_C FAIL: 存档往返 income=%d ruins=%d ach=%d/%d" % [
			Game.lifetime_income, Game.ruins_cleared, Game.achievement_unlocked_count(), done_n])
		fails += 1
	if fails == 0:
		print("STAGE_C PASS: 成就解锁/奖励/进度/计数器/存档正常（%d 条成就）" % ConfigDB.achievements.size())
	else:
		print("STAGE_C FAIL: %d 项失败" % fails)
	return fails

## 自动化自检（城市扩张）：土地上限/征地/废墟产出/清理/价格递增/存档。
func selftest_expand() -> int:
	var fails := 0
	Game.new_game()
	# 开局 20×15、星级 1 → 上限就是 20×15，没有可征的地。
	if Game.unlocked_w != Game.GW or Game.unlocked_h != Game.GH:
		print("STAGE_D FAIL: 开局 %dx%d" % [Game.unlocked_w, Game.unlocked_h])
		fails += 1
	if Game.pending_land() != Vector2i.ZERO or Game.can_expand("x"):
		print("STAGE_D FAIL: 开局不该有可征土地 %s" % str(Game.pending_land()))
		fails += 1
	# 升星提高上限（偶数星 +4 列），但不自动占地。
	Game.star = 2
	Game._update_unlock_rect()
	if Game.unlocked_w != Game.GW or Game.pending_land().x != 4:
		print("STAGE_D FAIL: 升 2 星后 w=%d 待征=%d" % [Game.unlocked_w, Game.pending_land().x])
		fails += 1
	# 征地：花钱、格数变多、新格全是废墟。
	Game.add_money(20000)
	var st0: Dictionary = Game.land_stats()
	var cost := Game.expand_cost()
	var m0 := Game.money
	if not Game.expand_land("x"):
		print("STAGE_D FAIL: 征地失败")
		fails += 1
	var st1: Dictionary = Game.land_stats()
	if Game.unlocked_w != Game.GW + Game.EXPAND_STEP or Game.money != m0 - cost:
		print("STAGE_D FAIL: 征地结果 w=%d money=%d cost=%d" % [Game.unlocked_w, Game.money, cost])
		fails += 1
	if int(st1["unlocked"]) <= int(st0["unlocked"]):
		print("STAGE_D FAIL: 地块数没变多 %d -> %d" % [int(st0["unlocked"]), int(st1["unlocked"])])
		fails += 1
	if not Game.ruins.has(Vector2i(20, 0)) or not Game.ruins.has(Vector2i(21, 14)):
		print("STAGE_D FAIL: 新格子不是废墟")
		fails += 1
	if Game.expand_cost() <= cost:
		print("STAGE_D FAIL: 征地价格没递增 %d -> %d" % [cost, Game.expand_cost()])
		fails += 1
	# 清废墟 → 可建造格变多。
	var free_before := int(Game.land_stats()["free"])
	if not Game.clear_ruin(Vector2i(20, 0)):
		print("STAGE_D FAIL: 清理失败")
		fails += 1
	if int(Game.land_stats()["free"]) != free_before + 1:
		print("STAGE_D FAIL: 清理后可建造格没增加 %d -> %d" % [free_before, int(Game.land_stats()["free"])])
		fails += 1
	# 一键清废墟。
	Game.add_money(100000)
	var cleared := Game.clear_all_ruins()
	if cleared <= 0 or not Game.ruins.is_empty():
		print("STAGE_D FAIL: 一键清理 cleared=%d 剩余=%d" % [cleared, Game.ruins.size()])
		fails += 1
	# 征满上限后不能再征。
	while Game.can_expand("x"):
		Game.expand_land("x")
	if Game.expand_step_size("x") != 0 or Game.can_expand("x"):
		print("STAGE_D FAIL: 征满后还能征（step=%d）" % Game.expand_step_size("x"))
		fails += 1
	# 存档往返。
	var ex := Game.expansions
	var w_after := Game.unlocked_w
	var state := Game.to_state()
	Game.expansions = 0
	Game.unlocked_w = Game.GW
	Game.from_state(state)
	if Game.expansions != ex or Game.unlocked_w != w_after:
		print("STAGE_D FAIL: 存档往返 expansions=%d w=%d" % [Game.expansions, Game.unlocked_w])
		fails += 1
	if fails == 0:
		print("STAGE_D PASS: 土地上限/征地/废墟产出/清理/价格递增/存档正常")
	else:
		print("STAGE_D FAIL: %d 项失败" % fails)
	return fails

## 自检辅助：按 id 找成就定义。
func _find_ach(aid: String) -> Dictionary:
	for a in ConfigDB.achievements:
		if String(a["id"]) == aid:
			return a
	return {}

func selftest_stage6() -> int:
	var fails := 0
	if ConfigDB.research_list.size() != 4:
		print("STAGE6 FAIL: research lines=%d (want 4)" % ConfigDB.research_list.size())
		fails += 1
	if Game.research_slots() != 0 or Game.can_start_research("underground_engineering"):
		print("STAGE6 FAIL: research allowed without labs/servers")
		fails += 1
	Game.star = 3
	Game.add_money(5000)
	if not Game.build("secret_server", 0, 12):
		print("STAGE6 FAIL: build secret_server")
		fails += 1
	if not Game.build("hack_bench", 18, 6):
		print("STAGE6 FAIL: build hack_bench")
		fails += 1
	if Game.research_slots() != 1 or absf(Game.research_speed_mult() - 0.8) > 0.001:
		print("STAGE6 FAIL: slots=%d speed=%.2f" % [Game.research_slots(), Game.research_speed_mult()])
		fails += 1
	var junk_before := Game.junk
	Game._award_junk(2)
	var before_sale := Game.money
	Game.recycle_junk()
	if not Game.recycle_junk() or Game.money != before_sale + 2 * Game.JUNK_SELL_PRICE:
		print("STAGE6 FAIL: junk sale")
		fails += 1
	if not Game.can_start_research("underground_engineering"):
		print("STAGE6 FAIL: research prereq not met")
		fails += 1
	if not Game.start_research("underground_engineering"):
		print("STAGE6 FAIL: start_research refused")
		fails += 1
	if not Game.research.has("underground_engineering"):
		print("STAGE6 FAIL: research not active")
		fails += 1
	Game.research["underground_engineering"]["left"] = 1
	Game._tick_research()
	if not Game.research_done.has("underground_engineering") or Game.research.has("underground_engineering"):
		print("STAGE6 FAIL: research not completed")
		fails += 1
	if Game.building_star_req("holo_theater") != 2:
		print("STAGE6 FAIL: early unlock req=%d (want 2)" % Game.building_star_req("holo_theater"))
		fails += 1
	var state := Game.to_state()
	Game.from_state(state)
	if Game.junk != junk_before or not Game.research_done.has("underground_engineering"):
		print("STAGE6 FAIL: save/load roundtrip")
		fails += 1
	if fails == 0:
		print("STAGE6 PASS: 研究槽/前置/加速/提前解锁 + 工作台出售废品/存档正常")
	else:
		print("STAGE6 FAIL: %d 项失败" % fails)
	return fails
