extends RefCounted
## 足迹边缘建立邻接表；区域、相性与假想布局共用。只读，不持有 Game。

var buildings: Array
var neighbors: Array[Dictionary] = []

func _init(layout: Array) -> void:
	buildings = layout
	var cells := {}
	for i in layout.size():
		neighbors.append({})
		var b: Dictionary = layout[i]
		for y in range(int(b["gy"]), int(b["gy"]) + int(b["size"])):
			for x in range(int(b["gx"]), int(b["gx"]) + int(b["size"])):
				cells[Vector2i(x, y)] = i
	for cell: Vector2i in cells:
		var owner: int = cells[cell]
		for offset in [Vector2i.RIGHT, Vector2i.DOWN]:
			var other: int = cells.get(cell + offset, -1)
			if other >= 0 and other != owner:
				neighbors[owner][other] = true
				neighbors[other][owner] = true

func component(start: int, fids: Array = [], theme: String = "") -> Dictionary:
	if start < 0 or start >= buildings.size():
		return {}
	var seen := {start: true}
	var pending := [start]
	while not pending.is_empty():
		var current: int = pending.pop_back()
		for i: int in neighbors[current]:
			if seen.has(i) or (not fids.is_empty() and not fids.has(buildings[i]["fid"])):
				continue
			if theme != "" and buildings[i]["theme"] != theme:
				continue
			seen[i] = true
			pending.append(i)
	return seen

func combo_members(combo: Dictionary) -> Dictionary:
	var need: Array = combo.get("fids", [])
	var visited := {}
	var active := {}
	for start in buildings.size():
		if visited.has(start) or not need.has(buildings[start]["fid"]):
			continue
		var group := component(start, need)
		visited.merge(group)
		var covered := {}
		for i: int in group:
			covered[buildings[i]["fid"]] = true
		if covered.size() == need.size():
			active.merge(group)
	return active
