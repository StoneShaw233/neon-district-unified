extends RefCounted
## 由 Game 调度，规则集中维护；状态通过参数传入。

static func research_slots(game: Node) -> int:
	return int(game.count_open_fid("hack_bench") > 0)

static func research_speed_mult(game: Node) -> float:
	return 1.0 + game.RESEARCH_SERVER_SPEED if game.count_open_fid("secret_server") > 0 else 1.0

static func active_research_count(game: Node) -> int:
	return game.research.size()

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
	return game.star >= game.building_star_req(line.unlocks)

static func start_research(game: Node, line_id: String) -> bool:
	if not game.can_start_research(line_id):
		return false
	var line: Dictionary = ConfigDB.research_lines[line_id]
	game.add_money(-int(line["cost"]), "研究")
	var total := ceili(float(int(line.hours) * game.TICKS_PER_HOUR) / game.research_speed_mult())
	game.research[line_id] = {"left": total, "total": total, "rids": []}
	EventBus.notice.emit("开始研究「%s」· €%d · 预计 %d 小时" % [
		String(line["name"]), int(line["cost"]), ceili(float(total) / float(game.TICKS_PER_HOUR))])
	return true

static func _tick_research(game: Node) -> void:
	if game.research.is_empty() or game.research_slots() == 0:
		return
	for line_id in game.research.keys():
		var rec: Dictionary = game.research[line_id]
		rec["left"] = int(rec["left"]) - 1
		if int(rec["left"]) > 0:
			continue
		game.research.erase(line_id)
		game.research_done.append(String(line_id))
		var line: Dictionary = ConfigDB.research_lines.get(String(line_id), {})
		var unlock_name = String(ConfigDB.get_facility(String(line.get("unlocks", ""))).get("name", ""))
		EventBus.notice.emit("研究完成「%s」· 已解锁%s" % [String(line.get("name", line_id)), unlock_name])

# ---------------------------------------------------------------- 黑客工作台（阶段 6）
