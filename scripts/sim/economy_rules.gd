extends RefCounted
## 由 Game 调度，规则集中维护；状态通过参数传入。

static func period_mult(game: Node, theme: String, tag: String) -> float:
	match game.period():
		0:
			return 1.3 if theme == "neon" else 0.7
		1:
			return 1.3 if tag == "food" else 1.0
		2:
			return 1.2 if (tag == "train" or theme == "gang") else 1.0
		3:
			return 1.1
	return 1.0

## 事件收入倍率。themes / tags 为空表示不按该维度过滤；
## 两者都给时需同时命中才受影响。
static func event_mult(game: Node, theme: String, tag: String = "") -> float:
	var e = game.current_event()
	if e.is_empty():
		return 1.0
	var themes: Array = e.get("themes", [])
	var tags: Array = e.get("tags", [])
	if not themes.is_empty() and not themes.has(theme):
		return 1.0
	if not tags.is_empty() and not tags.has(tag):
		return 1.0
	return float(e.get("mult", 1.0))

static func level_mult(_game: Node, level: int) -> float:
	return 1.0 + 0.5 * float(level - 1)

static func _income_details(game: Node, b: Dictionary, region: float, combo: float, layout: Array) -> Dictionary:
	var factors: Array = [
		{"label": "建筑等级", "mult": game.level_mult(int(b["level"]))},
		{"label": "同主题区域", "mult": region},
		{"label": "时段·" + game.PERIOD_NAMES[game.period()], "mult": game.period_mult(String(b["theme"]), String(b["tag"]))},
		{"label": "事件" + ("·" + game.event_name if game.event_name != "" else ""), "mult": game.event_mult(String(b["theme"]), String(b["tag"]))},
		{"label": "相性（取最高）", "mult": combo},
	]
	if String(b["theme"]) != "deco" and game._near_fid(b, "biolum_tree", 2, layout):
		factors.insert(4, {"label": "生物光树", "mult": 1.05})
	if String(b["tag"]) == "tech" and game._near_fid(b, "data_flower", 2, layout):
		factors.append({"label": "数据花丛", "mult": 1.05})
	if String(b["theme"]) == "corporate":
		for other in layout:
			if String(other["fid"]) == "arasaka_branch":
				factors.append({"label": "荒坂分部", "mult": 1.3})
				break
	if bool(b.get("damaged", false)):
		factors.append({"label": "建筑受损", "mult": 0.55})
	var raw = float(b["base_income"])
	for factor in factors:
		raw *= float(factor["mult"])
	var stopped = game.is_hacked(b)
	var amount = 0 if stopped else int(round(raw))
	var office = int(round(float(b["base_income"]) * game.level_mult(int(b["level"])) * region)) if String(b["fid"]) == "corp_office" and not stopped else 0
	return {"base": int(b["base_income"]), "factors": factors, "amount": amount, "stopped": stopped, "office_income": office, "casino": String(b["fid"]) == "underground_casino"}

static func _near_fid(game: Node, b: Dictionary, fid: String, radius: int, layout: Variant = null) -> bool:
	var source: Array = game.buildings if layout == null else layout
	for other in source:
		if String(other["fid"]) != fid:
			continue
		if game._chebyshev(b, other) <= radius:
			return true
	return false

static func _chebyshev(_game: Node, a: Dictionary, b: Dictionary) -> int:
	var ax0 = int(a["gx"])
	var ay0 = int(a["gy"])
	var ax1 = ax0 + int(a["size"]) - 1
	var ay1 = ay0 + int(a["size"]) - 1
	var bx0 = int(b["gx"])
	var by0 = int(b["gy"])
	var bx1 = bx0 + int(b["size"]) - 1
	var by1 = by0 + int(b["size"]) - 1
	var dx = 0
	if ax1 < bx0:
		dx = bx0 - ax1
	elif bx1 < ax0:
		dx = ax0 - bx1
	var dy = 0
	if ay1 < by0:
		dy = by0 - ay1
	elif by1 < ay0:
		dy = ay0 - by1
	return maxi(dx, dy)
