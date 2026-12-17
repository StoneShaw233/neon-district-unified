extends RefCounted
## 委托和讨伐队伍的调度与结算。
const MissionRecord = preload("res://scripts/sim/mission_record.gd")

static func _fill_gigs(game: Node, target: int) -> void:
	var pool := []
	var present := {}
	var tiers := {}
	for gig in game.gig_board:
		present[gig.id] = true
		tiers[int(gig.star)] = true
	for g in ConfigDB.gig_templates:
		if game.star >= int(g.star) and not present.has(g.id):
			pool.append(g)
	while game.gig_board.size() < target and not pool.is_empty():
		var preferred := 0
		if game.star >= 4 and not tiers.has(4):
			preferred = 4
		elif not present.has("courier_chip"):
			preferred = 1
		elif game.star >= 3 and not tiers.has(3):
			preferred = 3
		var choices := []
		for g in pool:
			if preferred == 1 and g.id == "courier_chip":
				choices = [g]
				break
			if preferred == 0 or int(g.star) == preferred:
				choices.append(g)
		if preferred == 4:
			var accessible := []
			for candidate in choices:
				var power := 0
				var strengths := []
				for resident in game.residents:
					strengths.append(game.battle_power(resident, candidate.power))
				strengths.sort()
				for i in mini(strengths.size(), game.MAX_SQUAD):
					power += strengths[-1-i]
				if power >= candidate.need:
					accessible.append(candidate)
			if not accessible.is_empty():
				choices = accessible
		if choices.is_empty():
			choices = pool
		var src: Dictionary = choices[game.rng.randi_range(0, choices.size() - 1)]
		pool.erase(src)
		present[src.id] = true
		tiers[int(src.star)] = true
		var copy := src.duplicate(true)
		copy.uid = game._next_gig_uid
		game._next_gig_uid += 1
		game.gig_board.append(copy)

static func can_send(game: Node, rid: int) -> bool:
	var r = game.resident_by_id(rid)
	return r != null and r.state != Resident.State.AWAY and not r.injured(game.tick)

static func _clean_team(game: Node, rids: Array) -> Array:
	var team: Array = []
	for rid in rids:
		var id = int(rid)
		if team.has(id):
			continue
		if not game.can_send(id):
			return []
		team.append(id)
		if team.size() >= game.MAX_SQUAD:
			break
	return team

static func team_power(game: Node, rids: Array, key: String, vs_boss: bool = false) -> int:
	var total = 0
	for rid in rids:
		var r = game.resident_by_id(int(rid))
		if r != null:
			total += game.battle_power(r, key, vs_boss)
	return total

## 委托战力。数据交易所的情报加成只加在这里，不进 Boss 战。
static func gig_team_power(game: Node, rids: Array, key: String) -> int:
	var power: float = float(game.team_power(rids, key)) * game.intel_power_mult()
	if key == "combat" and game._team_has_passive(rids, "combat_gig"):
		power *= 1.15
	if key == "hack" and game._team_has_passive(rids, "heist_bonus"):
		power *= 1.15
	return int(round(power))

static func team_names(game: Node, rids: Array) -> String:
	var names = PackedStringArray()
	for rid in rids:
		var r = game.resident_by_id(int(rid))
		if r != null:
			names.append(String(r.rname))
	return "、".join(names)

static func team_reward_mult(game: Node, rids: Array) -> float:
	var best = 1.0
	for rid in rids:
		var r = game.resident_by_id(int(rid))
		if r != null:
			best = maxf(best, 1.15 if r.has_passive("fixer_reward") else 1.0)
	return best

static func team_rep_mult(game: Node, rids: Array) -> float:
	var best = 1.0
	for rid in rids:
		var r = game.resident_by_id(int(rid))
		if r != null:
			best = maxf(best, 1.2 if r.has_passive("media_rep") else 1.0)
	return best * game.graffiti_rep_mult()

static func _grant_team_xp(game: Node, rids: Array, amount: int) -> void:
	for rid in rids:
		var r = game.resident_by_id(int(rid))
		if r != null:
			game._grant_xp(r, amount)

static func grade_text(game: Node, ratio: float) -> String:
	if ratio >= 1.5:
		return "大成功"
	if ratio >= 1.0:
		return "成功"
	if ratio >= 0.5:
		return "部分成功"
	return "失败"

static func gig_duration(game: Node, team: Array, gig: Dictionary) -> int:
	# 技术专家：技术委托耗时 -20%。
	var left_ticks = int(gig["hours"]) * game.TICKS_PER_HOUR
	if String(gig["power"]) == "hack" and game._team_has_passive(team, "fast_sabotage"):
		left_ticks = int(round(float(left_ticks) * 0.8))
	# 黑客帝国激活时科技（hack 路）委托耗时 -30%。
	if String(gig["power"]) == "hack":
		left_ticks = int(round(float(left_ticks) * game.tech_gig_time_mult()))
	return left_ticks

static func dispatch_gig(game: Node, uid: int, rids: Array) -> bool:
	var found = -1
	for i in game.gig_board.size():
		if int(game.gig_board[i]["uid"]) == uid:
			found = i
			break
	if found < 0:
		return false
	var team: Array = game._clean_team(rids)
	if team.is_empty():
		return false
	var gig: Dictionary = game.gig_board[found]
	game.gig_board.remove_at(found)
	for rid in team:
		game.resident_by_id(int(rid)).pull_off_street()
	var quote := gig_preview(game, team, gig)
	var left_ticks := int(quote.ticks)
	gig["quote"] = quote
	game.missions.append(MissionRecord.new({
		"rids": team,
		"kind": "gig",
		"left": left_ticks,
		"gig": gig.duplicate(true),
	}))
	EventBus.board_changed.emit()
	EventBus.notice.emit("%s 出发：%s" % [game.team_names(team), String(gig["name"])])
	return true

static func _tick_missions(game: Node) -> void:
	for i in range(game.missions.size() - 1, -1, -1):
		game.missions[i]["left"] = int(game.missions[i]["left"]) - 1
		if int(game.missions[i]["left"]) <= 0:
			var m: MissionRecord = game.missions[i]
			game.missions.remove_at(i)
			game._resolve_mission(m)

static func _resolve_mission(game: Node, m: MissionRecord) -> void:
	var team: Array = m["rids"]
	for rid in team:
		var r = game.resident_by_id(int(rid))
		if r != null:
			r.state = Resident.State.IDLE
	if m.kind == "errand":
		game.add_money(game.ERRAND_PAY, "基础跑腿")
		EventBus.notice.emit("跑腿完成 · €%d" % game.ERRAND_PAY)
	elif String(m["kind"]) == "boss":
		game._resolve_boss(team, m)
	else:
		game._resolve_gig(team, m["gig"])
	EventBus.board_changed.emit()

static func gig_preview(game: Node, rids: Array, gig: Dictionary) -> Dictionary:
	var key = String(gig["power"])
	var pwr = game.gig_team_power(rids, key)
	var need = maxi(1, int(gig["need"]))
	var ratio = float(pwr) / float(need)
	var pay = int(round(float(int(gig["pay"])) * game.team_reward_mult(rids)))
	var rep_gain = game.apply_rep_mult(int(gig["rep"]), game.team_rep_mult(rids) if ratio >= 1.0 else game.graffiti_rep_mult())
	var outcome = game.grade_text(ratio)
	if ratio >= 1.5:
		pay = int(round(float(pay) * 1.5))
		rep_gain = int(round(float(rep_gain) * 1.5))
	elif ratio < 0.5:
		pay = 0
		rep_gain = -8
	elif ratio < 1.0:
		pay = int(round(float(pay) * ratio))
		rep_gain = int(round(float(rep_gain) * 0.5))
	return {"pay": pay, "rep": rep_gain, "ratio": ratio, "grade": outcome, "ticks": gig_duration(game, rids, gig)}

static func _resolve_gig(game: Node, rids: Array, gig: Dictionary) -> void:
	var result: Dictionary = gig.quote if gig.has("quote") else gig_preview(game, rids, gig)
	var pay: int = result.pay
	var rep_gain: int = result.rep
	var ratio: float = result.ratio
	var outcome: String = result.grade
	if ratio >= 1.5:
		game._grant_team_xp(rids, 75)
		game.gigs_done += 1
		if int(gig.get("star", 0)) == 4:
			game.elite_gigs_done += 1
		game._award_junk(1)
	elif ratio >= 1.0:
		game._grant_team_xp(rids, 60)
		game.gigs_done += 1
		if int(gig.get("star", 0)) == 4:
			game.elite_gigs_done += 1
		game._award_junk(1)
	elif ratio >= 0.5:
		game._hurt_team(rids, 0.2, 140)
		game._grant_team_xp(rids, 10)
	else:
		game._hurt_team(rids, 0.5, 180)
		game._grant_team_xp(rids, 5)
	if pay > 0:
		game.add_money(pay, "委托")
	game.add_rep(rep_gain)
	EventBus.notice.emit("%s「%s」%s · €%d · 声望 %+d" % [game.team_names(rids), String(gig["name"]), outcome, pay, rep_gain])
	game._recalc_star()

static func _hurt_team(game: Node, rids: Array, chance: float, ticks: int, with_job_passive: bool = true) -> void:
	for rid in rids:
		var r = game.resident_by_id(int(rid))
		if r != null and game.rng.randf() < chance * (0.7 if with_job_passive and r.has_passive("resilient") else 1.0):
			r.injured_until = game.tick + (ceili(ticks * 0.5) if game._has_fid("trauma_team_hq") else ticks)

# ---------------------------------------------------------------- 讨伐派遣
static func dispatch_boss(game: Node, rids: Array) -> bool:
	if not game.can_intercept():
		return false
	var team: Array = game._clean_team(rids)
	if team.is_empty():
		return false
	for rid in team:
		game.resident_by_id(int(rid)).pull_off_street()
	game.missions.append(MissionRecord.new({
		"rids": team,
		"kind": "boss",
		"left": game.TICKS_PER_HOUR,
		"boss_id": String(game.boss["id"]),
	}))
	EventBus.board_changed.emit()
	EventBus.notice.emit("%s 去拦「%s」" % [game.team_names(team), String(game.boss["name"])])
	return true

static func _resolve_boss(game: Node, rids: Array, m: MissionRecord) -> void:
	if game.boss.is_empty() or String(game.boss.get("id", "")) != String(m.boss_id):
		EventBus.notice.emit("%s 赶到的时候人已经跑了" % game.team_names(rids))
		return
	var pwr = game.boss_team_power(rids)
	var need = maxi(1, int(game.boss["power"]))
	var ratio = float(pwr) / float(need)
	if ratio >= 0.82:
		var pay = int(game.boss["pay"])
		var rp = game.apply_rep_mult(int(game.boss["rep"]), game.graffiti_rep_mult())
		if ratio < 1.0:
			pay = int(round(float(pay) * 0.7))
		# 故障体掉落翻倍，补偿它战力不可预测的风险。
		if String(game.boss.get("kind", "")) == "glitch":
			pay *= 2
		game.add_money(pay, "威胁奖励")
		game.add_rep(rp)
		game.bosses_killed += 1
		for rid in rids:
			var rr = game.resident_by_id(int(rid))
			if rr != null:
				rr.boss_acc = int(rr.boss_acc) + 1
		# 首次讨伐某类 Boss：报纸（阶段 12）。
		var bkind = String(game.boss.get("kind", ""))
		if bkind != "" and not game.boss_kinds_killed.has(bkind):
			game.boss_kinds_killed[bkind] = true
			EventBus.news_paper.emit("讨伐「%s」" % String(game.boss["name"]),
				"首次击败这类赛博精神病 · 街区声望大涨")
		game._grant_team_xp(rids, 36)
		game._award_junk(3)
		game._award_implant_drop()
		if ratio < 1.0:
			game._hurt_team(rids, 1.0, 140, false)
		var nm = String(game.boss["name"])
		game.finish_threat()
		EventBus.notice.emit("%s 解决了「%s」· €%d · 声望 +%d" % [game.team_names(rids), nm, pay, rp])
	else:
		game._hurt_team(rids, 1.0, 180, false)
		EventBus.notice.emit("%s 被「%s」打了回来，得去诊所或者等一会儿" % [game.team_names(rids), String(game.boss["name"])])

# ---------------------------------------------------------------- 事件与星级
