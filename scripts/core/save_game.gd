extends RefCounted
## 单存档位：先写临时文件再替换；损坏时自动读取有效备份。

const PATH := "user://saves/slot1.json"
const CURRENT_VERSION := 2


static func slot_path() -> String:
	var args := OS.get_cmdline_user_args()
	for mode in ["--selftest", "--integration-test", "--test-session"]:
		if mode in args:
			return "user://tests/%s/slot1.json" % mode.trim_prefix("--")
	return PATH

static func exists() -> bool:
	return not read_state().is_empty()

static func write_state(state: Dictionary, path: String = "") -> bool:
	if path.is_empty():
		path = slot_path()
	var payload := migrate(state)
	if payload.is_empty():
		return false
	var absolute := ProjectSettings.globalize_path(path)
	if DirAccess.make_dir_recursive_absolute(absolute.get_base_dir()) != OK:
		return false
	if not _write_json(path + ".tmp", payload) or _read_file(path + ".tmp").is_empty():
		return false
	# 不让坏主档覆盖仍可恢复的备份。
	var previous := _read_file(path)
	if not previous.is_empty():
		if not _write_json(path + ".bak.tmp", previous):
			return false
		if DirAccess.rename_absolute(absolute + ".bak.tmp", absolute + ".bak") != OK:
			return false
	return DirAccess.rename_absolute(absolute + ".tmp", absolute) == OK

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

static func _pair(value: Variant) -> bool:
	return value is Array and value.size() == 2 and _number(value[0]) and _number(value[1])

## v1 保留原状态并升级标识；拒绝未来格式、残缺数据与重复占格。
static func migrate(raw: Dictionary) -> Dictionary:
	if not _number(raw.get("v", 1)):
		return {}
	var version := int(raw.get("v", 1))
	if version < 1 or version > CURRENT_VERSION:
		return {}
	for key in ["money", "tick"]:
		if not _number(raw.get(key)):
			return {}
	if int(raw["tick"]) < 0:
		return {}
	for key in ["buildings", "residents"]:
		if not raw.get(key) is Array:
			return {}
	for key in ["combos_found", "warehouse", "stims", "research", "tutorial", "achievements", "boss_kinds", "boss"]:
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
		if not ["gig", "boss", "train"].has(m.get("kind")):
			return {}
		if m["kind"] == "gig" and not _valid_gig(m.get("gig")):
			return {}
		if m["kind"] == "train" and (not ["body", "reflex", "tech", "intelligence", "cool"].has(m.get("stat")) or not _number(m.get("gain"))):
			return {}
	for gig in raw.get("gig_board", []):
		if not _valid_gig(gig):
			return {}
	var state := raw.duplicate(true)
	state["v"] = CURRENT_VERSION
	return state

static func _valid_gig(gig: Variant) -> bool:
	if not gig is Dictionary:
		return false
	for key in ["uid", "need", "pay", "rep", "hours"]:
		if not _number(gig.get(key)):
			return false
	for key in ["name", "type", "power"]:
		if not gig.get(key) is String:
			return false
	return true
