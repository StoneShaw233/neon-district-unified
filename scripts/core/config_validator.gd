extends RefCounted
## 校验原始配置；错误定位到文件、记录和字段，先校验后装载。
const TABLES := ["themes", "facilities", "jobs", "gigs", "bosses", "weapons", "cyberware", "research", "combos", "start_town", "tutorial", "achievements"]
const WRAPPED := {"combos": "combos", "start_town": "buildings", "tutorial": "steps", "achievements": "achievements"}
const NUMBERS := {
	"facilities": {"size": [1, 4], "cost": [0, 1e8], "income": [0, 1e8], "star": [1, 10], "max_level": [1, 100]},
	"gigs": {"need": [1, 1e8], "pay": [0, 1e8], "rep": [0, 1e8], "hours": [1, 1000], "star": [1, 10]},
	"bosses": {"power": [1, 1e8], "pay": [0, 1e8], "rep": [0, 1e8]},
	"weapons": {"price": [0, 1e8], "star": [1, 10], "rarity": [1, 5]},
	"cyberware": {"price": [0, 1e8], "star": [1, 10], "rarity": [1, 5]},
	"research": {"cost": [0, 1e8], "hours": [1, 1000]},
	"tutorial": {"n": [1, 1e9]}, "achievements": {"n": [1, 1e9], "money": [0, 1e8], "rep": [0, 1e8]},
}

static func read_tables() -> Dictionary:
	var tables := {}
	for name in TABLES:
		var path := "res://data/%s.json" % name
		var parser := JSON.new()
		if not FileAccess.file_exists(path) or parser.parse(FileAccess.get_file_as_string(path)) != OK:
			tables[name] = null
		else:
			tables[name] = parser.data
	return tables

static func validate(tables: Dictionary, check_assets: bool = true) -> PackedStringArray:
	var errors := PackedStringArray()
	var ids := {}
	for table in TABLES:
		var data = tables.get(table)
		if table == "themes":
			if not data is Dictionary:
				errors.append("themes.json: 根节点必须是对象")
				continue
			ids[table] = data
			for id in data:
				if not data[id] is Dictionary or not data[id].get("name") is String:
					errors.append("themes.json[%s].name: 缺少主题名称" % id)
			continue
		if WRAPPED.has(table):
			data = data.get(WRAPPED[table]) if data is Dictionary else null
		if not data is Array:
			errors.append("%s.json: 缺失、JSON 无效或根结构错误" % table)
			continue
		ids[table] = {}
		for i in data.size():
			var row = data[i]
			var where := "%s.json[%d]" % [table, i]
			if not row is Dictionary:
				errors.append(where + ": 必须是对象")
				continue
			if table != "start_town":
				if not row.get("id") is String or row["id"].is_empty():
					errors.append(where + ".id: 必须是非空字符串")
					continue
				where += ":" + row["id"]
				if ids[table].has(row["id"]):
					errors.append(where + ".id: 重复 ID")
				ids[table][row["id"]] = row
				var title := "text" if table == "tutorial" else "name"
				if not row.get(title) is String:
					errors.append(where + "." + title + ": 必须是字符串")
			for field in NUMBERS.get(table, {}):
				var bounds: Array = NUMBERS[table][field]
				if not _integer(row.get(field), bounds[0], bounds[1]):
					errors.append(where + "." + field + ": 缺失或超出整数范围")
	if not errors.is_empty():
		return errors
	for f in ids["facilities"].values():
		var where := "facilities.json:" + String(f["id"])
		_validate_grounding(errors, where, f)
		_ref(errors, where, "theme", f.get("theme"), ids["themes"])
		if not f.get("implemented", false) is bool:
			errors.append(where + ".implemented: 必须是布尔值")
		_map(errors, where, "satisfy", f.get("satisfy", {}), ["hunger", "fun", "health", "cyberware"])
		if check_assets and f.get("implemented", false):
			var base := "res://assets/buildings/%s" % f["id"]
			if not ResourceLoader.exists(base + ".png"):
				for rot in 4:
					if not ResourceLoader.exists(base + "_%d.png" % rot):
						errors.append(where + ": 缺少建筑贴图或朝向回退图")
	for j in ids["jobs"].values():
		var where := "jobs.json:" + String(j["id"])
		if not ["combat", "hack", "social"].has(j.get("power")):
			errors.append(where + ".power: 未知战力类型")
		_map(errors, where, "growth", j.get("growth", {}), ["body", "reflex", "tech", "intelligence", "cool"])
		_map(errors, where, "bias", j.get("bias", {}), ["body", "reflex", "tech", "intelligence", "cool"])
		if check_assets:
			var folder := "res://assets/characters/%s/" % j.get("sprite", j["id"])
			for image in ["idle.png", "walk_0.png", "walk_1.png", "walk_2.png", "walk_3.png"]:
				if not ResourceLoader.exists(folder + image):
					errors.append(where + ": 缺少人物素材 " + image)
	for c in ids["combos"].values():
		var where := "combos.json:" + String(c["id"])
		if not c.get("fids") is Array or c["fids"].is_empty():
			errors.append(where + ".fids: 必须是非空数组")
			continue
		var seen := {}
		for fid in c["fids"]:
			_ref(errors, where, "fids", fid, ids["facilities"])
			if seen.has(fid):
				errors.append(where + ".fids: 重复设施")
			seen[fid] = true
	for r in ids["research"].values():
		for field in ["prereq", "unlocks"]:
			_ref(errors, "research.json:" + r["id"], field, r.get(field), ids["facilities"])
	for table in ["weapons", "cyberware"]:
		for item in ids[table].values():
			_map(errors, table + ".json:" + item["id"], "bonus", item.get("bonus", {}), ["combat", "hack", "social"] if table == "weapons" else ["body", "reflex", "tech", "intelligence", "cool"])
	for goal in ids["tutorial"].values():
		if goal.has("facility"):
			_ref(errors, "tutorial.json:" + goal["id"], "facility", goal["facility"], ids["facilities"])
	for row in tables["start_town"]["buildings"]:
		_ref(errors, "start_town.json", "fid", row.get("fid"), ids["facilities"])
		for axis in ["gx", "gy"]:
			if not _integer(row.get(axis), 0, 49 if axis == "gx" else 39):
				errors.append("start_town.json." + axis + ": 坐标非法")
	for boss in ids["bosses"].values():
		if check_assets and not ResourceLoader.exists("res://assets/bosses/%s.png" % ("hacker" if boss.get("kind") == "hack" else "berserk")):
			errors.append("bosses.json:" + boss["id"] + ": 缺少 Boss 素材")

	for table in ["facilities", "jobs", "gigs", "bosses", "cyberware", "tutorial", "achievements"]:
		for row in ids[table].values():
			var where: String = table + ".json:" + String(row["id"])
			for field in {"facilities": ["tag"], "jobs": ["power", "color", "sprite", "passive"], "gigs": ["power", "type"], "bosses": ["kind"], "cyberware": ["slot"], "tutorial": ["check", "hint", "tab", "action"], "achievements": ["check", "desc"]}[table]:
				if row.has(field) and not row[field] is String:
					errors.append(where + "." + field + ": 必须是字符串")
			if table == "gigs" and not ["combat", "hack", "social", "any"].has(row.get("power")):
				errors.append(where + ".power: 未知战力类型")
			if table == "bosses" and not ["smash", "hack", "stealth", "swarm", "glitch"].has(row.get("kind")):
				errors.append(where + ".kind: 未知 Boss 类型")
			if table == "cyberware" and not ["neural", "body", "limbs"].has(row.get("slot")):
				errors.append(where + ".slot: 未知义体槽")
			if table == "jobs":
				if not ["combat_gig", "resilient", "heist_bonus", "fast_sabotage", "fixer_reward", "media_rep"].has(row.get("passive")):
					errors.append(where + ".passive: 未知职业被动")
				var growth = row.get("growth")
				if not growth is Dictionary or growth.size() != 2:
					errors.append(where + ".growth: 必须指定两项成长属性")
				elif growth.values().any(func(value: Variant) -> bool: return not _integer(value, 1, 10)):
					errors.append(where + ".growth: 成长必须为 1–10 的整数")
	for theme in ids["themes"]:
		for field in ["neon", "base", "dark"]:
			if not ids["themes"][theme].get(field) is String:
				errors.append("themes.json:" + theme + "." + field + ": 缺少颜色字符串")
	var theme_jobs = tables["combos"].get("theme_jobs", {})
	if not theme_jobs is Dictionary:
		errors.append("combos.json.theme_jobs: 必须是对象")
	else:
		for theme in theme_jobs:
			_ref(errors, "combos.json.theme_jobs", "theme", theme, ids["themes"])
			if not theme_jobs[theme] is Dictionary:
				errors.append("combos.json.theme_jobs: 职业映射必须是对象")
				continue
			for job in theme_jobs[theme]:
				_ref(errors, "combos.json.theme_jobs", "job", job, ids["jobs"])
				if not theme_jobs[theme][job] is Array:
					errors.append("combos.json.theme_jobs: 属性必须是数组")
	return errors

static func _integer(v: Variant, low: float, high: float) -> bool:
	return (v is float or v is int) and is_finite(float(v)) and float(v) == floor(float(v)) and v >= low and v <= high

static func _ref(errors: PackedStringArray, where: String, field: String, id: Variant, known: Dictionary) -> void:
	if not id is String or not known.has(id):
		errors.append(where + "." + field + ": 引用不存在的 ID " + str(id))

static func _map(errors: PackedStringArray, where: String, field: String, value: Variant, keys: Array) -> void:
	if not value is Dictionary:
		errors.append(where + "." + field + ": 必须是数值对象")
		return
	for k in value:
		var v = value[k]
		if not keys.has(k) or not (v is int or v is float) or not is_finite(float(v)) or float(v) < 0.0:
			errors.append(where + "." + field + "." + str(k) + ": 未知属性或非法数值")

static func _validate_grounding(errors: PackedStringArray, where: String, facility: Dictionary) -> void:
	if not facility.has("grounding"):
		return
	var data = facility["grounding"]
	if not data is Dictionary:
		errors.append(where + ".grounding: 必须是按朝向定义的对象")
		return
	for rotation in data:
		var entry = data[rotation]
		var at := where + ".grounding." + str(rotation)
		if not ["0", "1", "2", "3"].has(rotation) or not entry is Dictionary:
			errors.append(at + ": 朝向或记录类型错误")
			continue
		var dimensions = entry.get("image_size")
		if not dimensions is Array or dimensions.size() != 2 or not _integer(dimensions[0], 1, 8192) or not _integer(dimensions[1], 1, 8192):
			errors.append(at + ".image_size: 缺少有效原图尺寸")
			continue
		var valid := true
		for key in ["contact", "west", "east"]:
			var point = entry.get(key)
			if not point is Array or point.size() != 2 or not _integer(point[0], 0, dimensions[0]) or not _integer(point[1], 0, dimensions[1]):
				errors.append(at + "." + key + ": 接地点必须位于原图内")
				valid = false
		if valid and (entry["west"][0] >= entry["east"][0] or entry["contact"][0] <= entry["west"][0] or entry["contact"][0] >= entry["east"][0]):
			errors.append(at + ": 左右接地点次序错误")
