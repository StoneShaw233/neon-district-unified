extends RefCounted
## 同一出发格共用 BFS；整数网格避免每次搜索创建大量 Vector2i 字典。
const CACHE_LIMIT := 32
var _trees := {}
var _walkable := PackedByteArray()
var _width := 0
var _height := 0
var searches := 0
var cache_hits := 0
var _tick_searches := 0

func begin_tick() -> void:
	_tick_searches = 0

func can_decide(origin: Vector2i) -> bool:
	return _trees.has(origin.y * _width + origin.x) or _tick_searches < 4

func invalidate() -> void:
	_trees.clear()
	_walkable.clear()

func _ensure_grid(game: Node) -> void:
	if not _walkable.is_empty():
		return
	_width = game.unlocked_w
	_height = game.unlocked_h
	_walkable.resize(_width * _height)
	for y in _height:
		for x in _width:
			_walkable[y * _width + x] = 1 if game.is_walkable(Vector2i(x, y)) else 0

func _lookup(game: Node, building: Dictionary, origin: Vector2i) -> Dictionary:
	if not game.is_walkable(origin):
		return {}
	_ensure_grid(game)
	var start := origin.y * _width + origin.x
	if not _trees.has(start):
		if _trees.size() >= CACHE_LIMIT:
			_trees.erase(_trees.keys()[0])
		_trees[start] = _tree(start)
	else:
		cache_hits += 1
	var tree: Dictionary = _trees[start]
	var size := int(building["size"])
	var x := int(building["gx"])
	var y := int(building["gy"])
	var candidates: Array[Vector2i] = []
	for offset in size:
		candidates.append(Vector2i(x - 1, y + offset))
		candidates.append(Vector2i(x + size, y + offset))
	for offset in size:
		candidates.append(Vector2i(x + offset, y - 1))
		candidates.append(Vector2i(x + offset, y + size))
	var best := -1
	var distance := 2147483647
	var distances: PackedInt32Array = tree["dist"]
	for cell in candidates:
		if cell.x < 0 or cell.y < 0 or cell.x >= _width or cell.y >= _height:
			continue
		var index := cell.y * _width + cell.x
		var d := distances[index]
		if d >= 0 and d < distance:
			distance = d
			best = index
	return {} if best < 0 else {"tree": tree, "best": best, "start": start, "distance": distance + 1}

func distance(game: Node, building: Dictionary, origin: Vector2i) -> int:
	return int(_lookup(game, building, origin).get("distance", 0))

func approach(game: Node, building: Dictionary, origin: Vector2i) -> Array:
	var result := _lookup(game, building, origin)
	if result.is_empty():
		return []
	var best: int = result["best"]
	var route: Array = []
	var parent: PackedInt32Array = result["tree"]["parent"]
	while true:
		route.append(Vector2i(best % _width, best / _width))
		if best == result["start"]:
			break
		best = parent[best]
	route.reverse()
	return route

func _tree(origin: int) -> Dictionary:
	searches += 1
	_tick_searches += 1
	var count := _width * _height
	var queue := PackedInt32Array()
	var dist := PackedInt32Array()
	var parent := PackedInt32Array()
	queue.resize(count)
	dist.resize(count)
	dist.fill(-1)
	parent.resize(count)
	queue[0] = origin
	dist[origin] = 0
	var cursor := 0
	var end := 1
	while cursor < end:
		var current := queue[cursor]
		cursor += 1
		var x := current % _width
		for next in [current - 1 if x > 0 else -1, current + 1 if x < _width - 1 else -1, current - _width, current + _width]:
			if next < 0 or next >= count or dist[next] >= 0 or _walkable[next] == 0:
				continue
			dist[next] = dist[current] + 1
			parent[next] = current
			queue[end] = next
			end += 1
	return {"dist": dist, "parent": parent}
