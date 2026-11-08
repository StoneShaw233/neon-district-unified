extends RefCounted
## 由 Game 调度，规则集中维护；状态通过参数传入。

static func research_slots(game: Node) -> int:
	return game.count_open_fid("research_lab") * 2 + game.count_open_fid("secret_server")

## 秘密服务器加速：每栋 -20%，封顶 -40%。
static func research_speed_mult(game: Node) -> float:
	return 1.0 - minf(0.4, game.RESEARCH_SERVER_SPEED * float(game.count_open_fid("secret_server")))

static func active_research_count(game: Node) -> int:
	return game.research.size()

## 找出可用的技术系（hack 路）居民，最多 max 名。
static func _free_tech_residents(game: Node, max: int) -> Array:
	var out: Array = []
	for r in game.residents:
		if String(r.power_key) != "hack":
			continue
		if r.state == Resident.State.AWAY or r.injured(game.tick):
			continue
		out.append(int(r.id))
		if out.size() >= max:
			break
	return out

static func can_start_research(game: Node, line_id: String) -> bool:
	var line: Dictionary = ConfigDB.research_lines.get(line_id, {})
	if line.is_empty():
		return false
	if game.research.has(line_id) or game.research_done.has(line_id):
		return false
	if game.active_research_count() >= game.research_slots():
		return false
	if game.money < int(line["cost"]) or not game._has_fid(String(line["prereq"])):
		return false
	return not game._free_tech_residents(1).is_empty()

## 开研究：扣费，自动派 1–2 名技术系居民（离城加速），耗时受服务器与人员影响。
static func start_research(game: Node, line_id: String) -> bool:
	if not game.can_start_research(line_id):
		return false
	var line: Dictionary = ConfigDB.research_lines[line_id]
	var team = game._free_tech_residents(2)
	game.add_money(-int(line["cost"]))
	var mult = game.research_speed_mult()
	for _i in team.size():
		mult *= 1.0 - game.RESEARCH_RESIDENT_SPEED
	var total = maxi(1, int(round(float(int(line["hours"]) * game.TICKS_PER_HOUR) * mult)))
	game.research[line_id] = {"left": total, "total": total, "rids": team}
	for rid in team:
		var r = game.resident_by_id(int(rid))
		if r != null:
			r.pull_off_street()
	EventBus.notice.emit("开始研究「%s」· €%d · 预计 %d 小时" % [
		String(line["name"]), int(line["cost"]), ceili(float(total) / float(game.TICKS_PER_HOUR))])
	return true

static func _tick_research(game: Node) -> void:
	if game.research.is_empty():
		return
	for line_id in game.research.keys():
		var rec: Dictionary = game.research[line_id]
		rec["left"] = int(rec["left"]) - 1
		if int(rec["left"]) > 0:
			continue
		game.research.erase(line_id)
		game.research_done.append(String(line_id))
		for rid in rec.get("rids", []):
			var r = game.resident_by_id(int(rid))
			if r != null:
				r.state = Resident.State.IDLE
		var line: Dictionary = ConfigDB.research_lines.get(String(line_id), {})
		var unlock_name = String(ConfigDB.get_facility(String(line.get("unlocks", ""))).get("name", ""))
		EventBus.notice.emit("研究完成「%s」· %s提前 1 星解锁" % [String(line.get("name", line_id)), unlock_name])

# ---------------------------------------------------------------- 黑客工作台（阶段 6）
