extends RefCounted
## 单存档位：先写临时文件再替换；损坏时自动读取有效备份。

const PATH := "user://saves/slot1.json"
const CURRENT_VERSION := 4
const RULES := "five-star-v1"
static var last_error := ""


static func slot_path() -> String:
	var args := OS.get_cmdline_user_args()
	for mode in ["--selftest", "--integration-test", "--test-session", "--engineering-test", "--benchmark", "--export-smoke"]:
		if mode in args:
			return "user://tests/%s/slot1.json" % mode.trim_prefix("--")
	return PATH

static func exists() -> bool:
	return not read_state().is_empty()

static func write_state(state: Dictionary, path: String = "") -> bool:
	last_error = ""
	if path.is_empty():
		path = slot_path()
	var payload := migrate(state)
	if payload.is_empty():
		last_error = "存档数据校验失败"
		return false
	var absolute := ProjectSettings.globalize_path(path)
	if DirAccess.make_dir_recursive_absolute(absolute.get_base_dir()) != OK:
		last_error = "无法创建存档目录"
		return false
	if not _backup_legacy(path):
		return false
	if not _write_json(path + ".tmp", payload) or _read_file(path + ".tmp").is_empty():
		last_error = "无法写入或校验临时存档"
		return false
	# 不让坏主档覆盖仍可恢复的备份。
	var previous := _read_file(path)
	if not previous.is_empty():
		if not _write_json(path + ".bak.tmp", previous):
			last_error = "无法写入备份"
			return false
		if DirAccess.rename_absolute(absolute + ".bak.tmp", absolute + ".bak") != OK:
			last_error = "无法替换备份"
			return false
	if DirAccess.rename_absolute(absolute + ".tmp", absolute) != OK:
		last_error = "无法替换主存档"
		return false
	return true

static func read_state(path: String = "") -> Dictionary:
	if path.is_empty():
		path = slot_path()
	var state := _read_file(path)
	if not state.is_empty():
		return state
	return _read_file(path + ".bak")

static func _write_json(path: String, state: Dictionary) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(state, "\t"))
	file.flush()
	var ok := file.get_error() == OK
	file.close()
	return ok

static func _read_file(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parser := JSON.new()
	if parser.parse(FileAccess.get_file_as_string(path)) != OK or not parser.data is Dictionary:
		return {}
	return migrate(parser.data)

static func _number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value))

static func _integer(value: Variant, low: int = 0, high: int = 2147483647) -> bool:
	return _number(value) and float(value) == floor(float(value)) and float(value) >= low and float(value) <= high

static func _pair(value: Variant) -> bool:
	return value is Array and value.size() == 2 and _number(value[0]) and _number(value[1])

## 精简规则使用新格式；旧规则不自动迁移，避免悄悄损失资产。
static func migrate(raw: Dictionary) -> Dictionary:
	if not _integer(raw.get("v")):
		return {}
	var version := int(raw["v"])
	if version != CURRENT_VERSION or raw.get("rules") != RULES:
		return {}
	for retired in ["stims", "knowledge", "cycle_done"]:
		if raw.has(retired):
			return {}
	for key in ["money", "tick"]:
		if not _number(raw.get(key)):
			return {}
	if int(raw["tick"]) < 0:
		return {}
	for key in ["buildings", "residents"]:
		if not raw.get(key) is Array:
			return {}
	for key in ["combos_found", "warehouse", "research", "tutorial", "achievements", "boss_kinds", "boss"]:
		if raw.has(key) and not raw[key] is Dictionary:
			return {}
	for key in ["ruins", "roads", "gig_board", "missions", "research_done"]:
		if raw.has(key) and not raw[key] is Array:
			return {}
	var occupied := {}
	var building_ids := {}
	for b in raw["buildings"]:
		if not b is Dictionary:
			return {}
		for key in ["bid", "gx", "gy", "size", "level", "base_income"]:
			if not _number(b.get(key)):
				return {}
		if not ConfigDB.facilities.has(b.get("fid", "")) or not b.get("satisfy", {}) is Dictionary:
			return {}
		for key in ["name", "theme", "tag"]:
			if not b.get(key) is String:
				return {}
		var size := int(b["size"])
		var gx := int(b["gx"])
		var gy := int(b["gy"])
		if size < 1 or size > 4 or gx < 0 or gy < 0 or gx + size > int(raw.get("unlocked_w", 20)) or gy + size > int(raw.get("unlocked_h", 15)):
			return {}
		if building_ids.has(int(b["bid"])):
			return {}
		building_ids[int(b["bid"])] = true
		for y in range(gy, gy + size):
			for x in range(gx, gx + size):
				var cell := Vector2i(x, y)
				if occupied.has(cell):
					return {}
				occupied[cell] = true
	var resident_ids := {}
	for r in raw["residents"]:
		if not r is Dictionary or not _number(r.get("id")) or not ConfigDB.jobs.has(r.get("job_id", "")):
			return {}
		if resident_ids.has(int(r["id"])):
			return {}
		resident_ids[int(r["id"])] = true
		if not _pair(r.get("pos")) or not _pair(r.get("cell")) or not r.get("path", []) is Array:
			return {}
		for cell in r.get("path", []):
			if not _pair(cell):
				return {}
		for key in ["needs", "stats", "implants"]:
			if not r.get(key, {}) is Dictionary:
				return {}
		for rec in r.get("implants", {}).values():
			if not rec is Dictionary:
				return {}
	for key in ["ruins", "roads"]:
		for cell in raw.get(key, []):
			if not _pair(cell):
				return {}
	for m in raw.get("missions", []):
		if not m is Dictionary or not m.get("rids") is Array or not _number(m.get("left")):
			return {}
		if not ["gig", "boss", "errand"].has(m.get("kind")):
			return {}
		if m["kind"] == "gig" and not _valid_gig(m.get("gig")):
			return {}
	for gig in raw.get("gig_board", []):
		if not _valid_gig(gig) or gig.has("quote"):
			return {}
	if not _valid_ledger(raw) or not _valid_nested(raw, building_ids, resident_ids):
		return {}
	var state := raw.duplicate(true)
	state["v"] = CURRENT_VERSION
	return state

## 所有加载路径先验证嵌套数据和引用，验证失败时不碰当前 Game。
static func _valid_ledger(raw: Dictionary) -> bool:
	var books = raw.get("ledger", [])
	if not books is Array or books.size() > 7:
		return false
	var previous := 0
	for book in books:
		if not book is Dictionary or not _integer(book.get("day"), previous + 1) or not book.get("partial") is bool:
			return false
		previous = int(book.day)
		if not book.get("flows") is Dictionary or not book.get("shops") is Dictionary:
			return false
		for key in book.flows:
			if not key is String or not _integer(book.flows[key], -2147483647):
				return false
		for id in book.shops:
			var row = book.shops[id]
			if not id is String or not id.is_valid_int() or not row is Dictionary:
				return false
			if not ConfigDB.facilities.has(row.get("fid")) or not _integer(row.get("amount")):
				return false
	return true

static func _valid_nested(raw: Dictionary, bids: Dictionary, rids: Dictionary) -> bool:
	for key in ["history_start_day", "opening_cash", "rep", "tick", "gigs_done", "bosses_killed", "next_rid", "next_bid", "next_gig_uid", "junk", "lifetime_income", "buildings_moved", "expansions", "event_until", "broke_days", "low_sat_day", "ruins_cleared", "implants_installed", "elite_gigs_done", "consumer_income"]:
		if raw.has(key) and not _integer(raw[key]):
			return false
	for key in ["event_kind", "event_name", "rng_seed", "rng_state"]:
		if raw.has(key) and not raw[key] is String:
			return false
	if not _integer(raw.get("last_threat_tick", 0), 0, int(raw.get("tick", 0))) or not _integer(raw.get("threats_handled", 0)):
		return false
	for key in ["intro_boss"]:
		if raw.has(key) and not raw[key] is bool:
			return false
	for spec in [["star", 1, 5], ["speed", 0, 3], ["unlocked_w", 20, 32], ["unlocked_h", 15, 24]]:
		if raw.has(spec[0]) and not _integer(raw[spec[0]], spec[1], spec[2]):
			return false
	for key in ["warehouse"]:
		for id in raw.get(key, {}):
			if not _integer(raw[key][id]):
				return false
	for b in raw["buildings"]:
		var facility: Dictionary = ConfigDB.facilities[b["fid"]]
		if not _integer(b["bid"], 1) or not _integer(b["gx"]) or not _integer(b["gy"]) or not _integer(b["size"], 1, 4):
			return false
		if int(b["size"]) != int(facility["size"]) or not _integer(b["level"], 1, int(facility["max_level"])):
			return false
		for key in ["base_income", "cost", "visits", "income_acc", "today_income", "today_visits", "yesterday_income", "yesterday_visits", "disabled_until"]:
			if b.has(key) and not _integer(b[key]):
				return false
		if not _integer(b.get("rot", 0), 0, 3) or not b.get("damaged", false) is bool:
			return false
		if not _numeric_map(b.get("satisfy", {}), 0.0, 100.0):
			return false
		if raw.has("next_bid") and int(raw["next_bid"]) <= int(b["bid"]):
			return false
	for r in raw["residents"]:
		if not _integer(r["id"]) or not _integer(r.get("state", 0), 0, 3) or not _integer(r.get("level", 1), 1, 10):
			return false
		for retired in ["mastered", "reward_mult", "rep_mult", "injury_mult"]:
			if r.has(retired):
				return false
		if r.get("needs", {}).size() != 3 or not r.get("needs", {}).has_all(["hunger", "fun", "health"]):
			return false
		if r.get("stats", {}).size() != 5 or not r.get("stats", {}).has_all(["body", "reflex", "tech", "intelligence", "cool"]):
			return false
		for key in ["rname", "job_name", "power_key", "color", "weapon_id"]:
			if r.has(key) and not r[key] is String:
				return false
		if not _numeric_map(r.get("needs", {}), 0.0, 100.0) or not _numeric_map(r.get("stats", {}), 1.0, 100.0):
			return false
		for key in ["timer", "xp", "injured_until", "boss_acc", "unhappy_days"]:
			if r.has(key) and not _integer(r[key]):
				return false
		if not _integer(r.get("target_bid", -1), -1):
			return false
		var target := int(r.get("target_bid", -1))
		# 已拆除的目标由加载时清理，允许旧版在拆楼到下一 tick 间写出的存档。
		if target < -1:
			return false
		for slot in r.get("implants", {}):
			var rec: Dictionary = r["implants"][slot]
			var cw: Dictionary = ConfigDB.cyberware.get(rec.get("id", ""), {})
			if cw.is_empty() or slot != cw["slot"] or rec.size() != 1:
				return false
		if r.get("weapon_id", "") != "" and not ConfigDB.weapons.has(r["weapon_id"]):
			return false
		if raw.has("next_rid") and int(raw["next_rid"]) <= int(r["id"]):
			return false
	var assigned := {}
	var has_errand := false
	for m in raw.get("missions", []):
		if not _integer(m["left"]) or not _valid_team(m["rids"], rids, assigned, 4):
			return false
		if m.kind == "errand":
			if has_errand or m.rids.size() != 1:
				return false
			has_errand = true
		if m["kind"] == "boss" and not _boss_id(m.get("boss_id", "")):
			return false
	for id in raw.get("research", {}):
		var rec = raw["research"][id]
		if not ConfigDB.research_lines.has(id) or not rec is Dictionary:
			return false
		if not _integer(rec.get("left")) or not _integer(rec.get("total"), 1) or int(rec["left"]) > int(rec["total"]):
			return false
		if rec.get("rids") != []:
			return false
	for id in raw.get("research_done", []):
		if not ConfigDB.research_lines.has(id) or raw.get("research", {}).has(id):
			return false
	var active_boss: Dictionary = raw.get("boss", {})
	if not active_boss.is_empty():
		if not active_boss.get("intro", false) is bool or not _integer(active_boss.get("intro_hits", 0)):
			return false
		if not _boss_id(active_boss.get("id", "")):
			return false
		for key in ["name", "kind"]:
			if not active_boss.get(key) is String:
				return false
		for key in ["power", "pay", "rep", "left", "stay", "attack_in"]:
			if not _integer(active_boss.get(key)):
				return false
		if not _integer(active_boss.get("target_bid", -1), -1):
			return false
	for key in ["roads", "ruins"]:
		for cell in raw.get(key, []):
			if not _integer(cell[0], 0, int(raw.get("unlocked_w", 20)) - 1) or not _integer(cell[1], 0, int(raw.get("unlocked_h", 15)) - 1):
				return false
	return true

static func _valid_team(team: Variant, rids: Dictionary, assigned: Dictionary, limit: int) -> bool:
	if not team is Array or team.is_empty() or team.size() > limit:
		return false
	for id in team:
		if not _integer(id) or not rids.has(int(id)) or assigned.has(int(id)):
			return false
		assigned[int(id)] = true
	return true

static func _numeric_map(value: Dictionary, low: float, high: float) -> bool:
	for v in value.values():
		if not _number(v) or float(v) < low or float(v) > high:
			return false
	return true

static func _boss_id(id: Variant) -> bool:
	for b in ConfigDB.bosses:
		if b["id"] == id:
			return true
	return false

static func _valid_gig(gig: Variant) -> bool:
	if not gig is Dictionary:
		return false
	for key in ["uid", "need", "pay", "rep", "hours"]:
		if not _number(gig.get(key)):
			return false
	if gig.has("quote"):
		var quote = gig.quote
		if not quote is Dictionary or not _integer(quote.get("pay")) or not _integer(quote.get("rep"), -8):
			return false
		if not _number(quote.get("ratio")) or not quote.get("grade") is String or not _integer(quote.get("ticks"), 1):
			return false
	if not _integer(gig.get("star"), 1, 4) or int(gig.star) not in [1, 3, 4]:
		return false
	for key in ["id", "name", "type", "power"]:
		if not gig.get(key) is String:
			return false
	return true

## 独立保留旧规则主档和旧备份；只生成固定名称，不随每次保存派生文件。
static func _legacy_version(path: String) -> int:
	if not FileAccess.file_exists(path):
		return 0
	var parser := JSON.new()
	if parser.parse(FileAccess.get_file_as_string(path)) != OK or not parser.data is Dictionary:
		return 0
	var version = parser.data.get("v", 1)
	return int(version) if _integer(version, 1, CURRENT_VERSION - 1) else 0

static func legacy_message(path: String = "") -> String:
	if path.is_empty():
		path = slot_path()
	if not read_state(path).is_empty():
		return ""
	for candidate in [path, path + ".bak"]:
		if _legacy_version(candidate) > 0:
			return "检测到旧规则存档，请开始新游戏。覆盖前会自动保留旧档备份。"
	return ""

static func _backup_legacy(path: String) -> bool:
	for candidate in [path, path + ".bak"]:
		var version := _legacy_version(candidate)
		if version == 0:
			continue
		var destination: String = candidate + ".legacy-v%d.json" % version
		if FileAccess.file_exists(destination):
			continue
		if DirAccess.copy_absolute(ProjectSettings.globalize_path(candidate), ProjectSettings.globalize_path(destination)) != OK:
			last_error = "无法备份旧规则存档，已停止覆盖"
			return false
	return true
