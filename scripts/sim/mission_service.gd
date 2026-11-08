extends RefCounted
## 委托、训练和讨伐队伍的调度与结算。
const MissionRecord = preload("res://scripts/sim/mission_record.gd")

static func _fill_gigs(game: Node, target: int) -> void:
	var pool: Array = []
	for g in ConfigDB.gig_templates:
		if game.star >= int(g.get("star", 1)):
			pool.append(g)
	# guard 要随目标容量放大：5 星时板子有 7 格，随机撞重复的次数也更多。
	var guard = 0
	var guard_max = 24 + target * 8
	while game.gig_board.size() < target and guard < guard_max:
		guard += 1
		if pool.is_empty():
			return
		var src: Dictionary = pool[game.rng.randi_range(0, pool.size() - 1)]
		var dup = false
		for g in game.gig_board:
			if String(g["id"]) == String(src["id"]):
				dup = true
				break
		if dup and pool.size() > game.gig_board.size():
			continue
		var copy: Dictionary = src.duplicate(true)
		copy["uid"] = game._next_gig_uid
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
	return int(round(float(game.team_power(rids, key)) * game.intel_power_mult()))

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
			best = maxf(best, float(r.reward_mult))
	return best

static func team_rep_mult(game: Node, rids: Array) -> float:
	var best = 1.0
	for rid in rids:
		var r = game.resident_by_id(int(rid))
		if r != null:
			best = maxf(best, float(r.rep_mult))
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
	# 技术专家：破坏类委托耗时 -30%。
	var left_ticks = int(gig["hours"]) * game.TICKS_PER_HOUR
	if String(gig["type"]) == "破坏" and game._team_has_passive(team, "fast_sabotage"):
		left_ticks = int(round(float(left_ticks) * 0.7))
	# 黑客帝国激活时科技（hack 路）委托耗时 -30%。
	if String(gig["power"]) == "hack":
		left_ticks = int(round(float(left_ticks) * game.tech_gig_time_mult()))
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
	if String(m["kind"]) == "boss":
		game._resolve_boss(team, m)
	elif String(m["kind"]) == "train":
		game._resolve_train(team, m)
	else:
		game._resolve_gig(team, m["gig"])
	# 义体医生：结算时治好全队伤员。
	if game._team_has_passive(team, "field_medic"):
		for rid in team:
			var rr = game.resident_by_id(int(rid))
			if rr != null and rr.injured(game.tick):
				rr.injured_until = 0
				EventBus.notice.emit("义体医生给 %s 处理了伤势" % String(rr.rname))
	EventBus.board_changed.emit()

static func _resolve_gig(game: Node, rids: Array, gig: Dictionary) -> void:
	var key = String(gig["power"])
	var pwr = game.gig_team_power(rids, key)
	# 网络黑客：劫持类委托战力 +10%。
	if String(gig["type"]) == "劫持" and game._team_has_passive(rids, "heist_bonus"):
		pwr = int(round(float(pwr) * 1.1))
	var need = maxi(1, int(gig["need"]))
	var ratio = float(pwr) / float(need)
	var pay = int(round(float(int(gig["pay"])) * game.team_reward_mult(rids)))
	# 赏金猎人：提取类报酬 +20%。赛博忍者：破坏类报酬 +25%。
	var gtype = String(gig["type"])
	if gtype == "提取" and game._team_has_passive(rids, "extract_bonus"):
		pay = int(round(float(pay) * 1.2))
	elif gtype == "破坏" and game._team_has_passive(rids, "ninja"):
		pay = int(round(float(pay) * 1.25))
	var rep_gain = game.apply_rep_mult(int(gig["rep"]), game.team_rep_mult(rids))
	var outcome = game.grade_text(ratio)
	if ratio >= 1.5:
		pay = int(round(float(pay) * 1.5))
		rep_gain = int(round(float(rep_gain) * 1.5))
		game._grant_team_xp(rids, 30)
		game.gigs_done += 1
		if int(gig.get("star", 0)) >= 5:
			game.t5_gigs_done += 1
		game._award_junk(1)
	elif ratio >= 1.0:
		game._grant_team_xp(rids, 20)
		game.gigs_done += 1
		if int(gig.get("star", 0)) >= 5:
			game.t5_gigs_done += 1
		game._award_junk(1)
	elif ratio >= 0.5:
		pay = int(round(float(pay) * ratio))
		rep_gain = int(round(float(rep_gain) * 0.5))
		game._hurt_team(rids, 0.25, 140)
		game._grant_team_xp(rids, 10)
	else:
		pay = 0
		rep_gain = -8
		game._hurt_team(rids, 0.5, 180)
		game._grant_team_xp(rids, 5)
	if pay > 0:
		game.add_money(pay)
	game.add_rep(rep_gain)
	EventBus.notice.emit("%s「%s」%s · €%d · 声望 %+d" % [game.team_names(rids), String(gig["name"]), outcome, pay, rep_gain])
	game._recalc_star()

static func _hurt_team(game: Node, rids: Array, chance: float, ticks: int) -> void:
	for rid in rids:
		var r = game.resident_by_id(int(rid))
		if r != null and game.rng.randf() < chance * float(r.injury_mult):
			r.injured_until = game.tick + ticks

# ---------------------------------------------------------------- 训练（阶段 7）

## 某项五维的场地要求。
static func train_sites(game: Node, stat: String) -> Array:
	return game.TRAIN_SITES.get(stat, [])

## 单次训练收益：格斗笼练体质 +3，其余 +2。
static func train_gain(game: Node, stat: String) -> int:
	if stat == "body" and game._has_fid("fight_cage"):
		return 3
	return 2

static func can_train(game: Node, rid: int, stat: String) -> bool:
	var r = game.resident_by_id(rid)
	if r == null or r.state == Resident.State.AWAY or r.injured(game.tick):
		return false
	if game.money < game.TRAIN_COST or int(r.stats[stat]) >= 100:
		return false
	for fid in game.train_sites(stat):
		if game._has_fid(fid):
			return true
	return false

## 花 €200 离城 2 小时练一项五维。训练期间不能派委托/讨伐（AWAY 状态）。
static func train_stat(game: Node, rid: int, stat: String) -> bool:
	if not game.can_train(rid, stat):
		return false
	var r = game.resident_by_id(rid)
	game.add_money(-game.TRAIN_COST)
	r.pull_off_street()
	game.missions.append(MissionRecord.new({
		"rids": [int(r.id)],
		"kind": "train",
		"left": game.TRAIN_HOURS * game.TICKS_PER_HOUR,
		"stat": stat,
		"gain": game.train_gain(stat),
	}))
	EventBus.notice.emit("%s 去训练「%s」了，%d 小时后回来" % [
		String(r.rname), String(game.STAT_NAMES.get(stat, stat)), game.TRAIN_HOURS])
	EventBus.board_changed.emit()
	return true

static func _resolve_train(game: Node, rids: Array, m: MissionRecord) -> void:
	var stat = String(m["stat"])
	var gain = int(m.gain)
	for rid in rids:
		var r = game.resident_by_id(int(rid))
		if r != null:
			r.stats[stat] = mini(100, int(r.stats[stat]) + gain)
	EventBus.notice.emit("%s 训练归来：%s +%d" % [
		game.team_names(rids), String(game.STAT_NAMES.get(stat, stat)), gain])

# ---------------------------------------------------------------- 研究 + 黑客工作台（阶段 6）

## 设施星级门槛 = 基础门槛 - 已完成研究的提前解锁（保底 1 星）。
static func dispatch_boss(game: Node, rids: Array) -> bool:
	if game.boss.is_empty() or game.boss_busy():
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
	var key = game.boss_power_key()
	# 缉查队员对 Boss 的 ×1.5 在这里生效（vs_boss 开关），不进委托结算。
	var pwr = game.team_power(rids, key, true)
	# 法外狂徒激活时 Boss 战战力 +15%。
	if game._combo_flags.has("outlaw"):
		pwr = int(round(float(pwr) * float(game._combo_by_id("outlaw").get("boss_power_mult", 1.0))))
	var need = maxi(1, int(game.boss["power"]))
	var ratio = float(pwr) / float(need)
	if ratio >= 0.82:
		var pay = int(round(float(int(game.boss["pay"])) * game.team_reward_mult(rids)))
		var rp = game.apply_rep_mult(int(game.boss["rep"]), game.team_rep_mult(rids))
		if ratio < 1.0:
			pay = int(round(float(pay) * 0.7))
		# 赛博忍者：讨伐结算 +25%。
		if game._team_has_passive(rids, "ninja"):
			pay = int(round(float(pay) * 1.25))
		# 故障体掉落翻倍，补偿它战力不可预测的风险。
		if String(game.boss.get("kind", "")) == "glitch":
			pay *= 2
		game.add_money(pay)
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
			game._hurt_team(rids, 1.0, 140)
		var nm = String(game.boss["name"])
		game.boss = {}
		EventBus.boss_changed.emit()
		EventBus.notice.emit("%s 解决了「%s」· €%d · 声望 +%d" % [game.team_names(rids), nm, pay, rp])
		game._recalc_star()
	else:
		game._hurt_team(rids, 1.0, 180)
		EventBus.notice.emit("%s 被「%s」打了回来，得去诊所或者等一会儿" % [game.team_names(rids), String(game.boss["name"])])

# ---------------------------------------------------------------- 事件与星级
