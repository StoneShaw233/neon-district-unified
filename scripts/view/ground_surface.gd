extends Node2D
## 连续地面批量网格；只在道路、废墟、土地或布局变化时重建，不逐帧录制数千块砖。
const TW := 96.0
const TH := 34.0
var _key: Array = []
var _mesh: ArrayMesh
var _vertices := PackedVector3Array()
var _colors := PackedColorArray()
var rebuilds := 0
var tile_count := 0

func sync() -> void:
	var key := [Game.unlocked_w, Game.unlocked_h, Game.roads.hash(), Game.ruins.hash(), Game.layout_revision]
	if key == _key:
		return
	_key = key
	rebuilds += 1
	_rebuild()
	queue_redraw()

func _iso(cell: Vector2) -> Vector2:
	return Vector2((cell.x - cell.y) * TW * 0.5, (cell.x + cell.y) * TH * 0.5)

func _quad(cell: Vector2, size: Vector2, color: Color) -> void:
	_polygon(PackedVector2Array([_iso(cell), _iso(cell + Vector2(size.x, 0)), _iso(cell + size), _iso(cell + Vector2(0, size.y))]), color)

func _polygon(points: PackedVector2Array, color: Color) -> void:
	for i in range(1, points.size() - 1):
		for p in [points[0], points[i], points[i + 1]]:
			_vertices.append(Vector3(p.x, p.y, 0))
			_colors.append(color)

func _line(a: Vector2, b: Vector2, width: float, color: Color) -> void:
	var offset := (b - a).normalized().orthogonal() * width * 0.5
	_polygon(PackedVector2Array([a - offset, a + offset, b + offset, b - offset]), color)

func _rebuild() -> void:
	_vertices.clear()
	_colors.clear()
	tile_count = Game.unlocked_w * Game.unlocked_h
	for y in Game.unlocked_h:
		for x in Game.unlocked_w:
			var cell := Vector2i(x, y)
			var variation := float(posmod(x * 41 + y * 71, 13) - 6) * 0.002
			if Game.ruins.has(cell):
				_quad(Vector2(cell), Vector2.ONE, Color("30303b").lightened(variation))
				for i in 3:
					var local := Vector2(float(posmod(x * 13 + i * 17, 70)) / 100.0 + 0.1, float(posmod(y * 23 + i * 19, 65)) / 100.0 + 0.1)
					_quad(Vector2(cell) + local, Vector2(0.12, 0.09), Color("50515a"))
			elif Game.roads.has(cell):
				_quad(Vector2(cell), Vector2.ONE, Color("202733").lightened(variation))
				for i in 2:
					var local := Vector2(float(posmod(x * 13 + i * 31, 80)) / 100.0 + 0.1, float(posmod(y * 23 + i * 29, 80)) / 100.0 + 0.1)
					_quad(Vector2(cell) + local, Vector2(0.035, 0.025), Color("343d4b"))
			else:
				for sy in 2:
					for sx in 2:
						var at := Vector2(cell) + Vector2(sx, sy) * 0.5
						var shade := float(posmod(x * 19 + y * 31 + sx * 5 + sy * 3, 7) - 3) * 0.005
						_quad(at, Vector2.ONE * 0.5, Color("353d4b").lightened(shade))
						_line(_iso(at), _iso(at + Vector2(0.5, 0)), 0.55, Color("2d3440"))
						_line(_iso(at), _iso(at + Vector2(0, 0.5)), 0.55, Color("2d3440"))
	# 只沿真实道路与铺装交界描窄路沿；相邻道路不产生内部分割线。
	for key in Game.roads:
		var cell: Vector2i = key
		for direction in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			var neighbor: Vector2i = cell + direction
			if Game.roads.has(neighbor) or Game.ruins.has(neighbor) or not Game.in_bounds(neighbor.x, neighbor.y):
				continue
			var a := Vector2(cell)
			var b := a
			if direction == Vector2i.LEFT:
				b += Vector2(0, 1)
			elif direction == Vector2i.RIGHT:
				a += Vector2(1, 0)
				b += Vector2(1, 1)
			elif direction == Vector2i.UP:
				b += Vector2(1, 0)
			else:
				a += Vector2(0, 1)
				b += Vector2(1, 1)
			_line(_iso(a) + Vector2(0, 1), _iso(b) + Vector2(0, 1), 2.0, Color("1c2430"))
			_line(_iso(a), _iso(b), 1.0, Color("626d7b"))
	var w := float(Game.unlocked_w)
	var h := float(Game.unlocked_h)
	var rim := [_iso(Vector2.ZERO), _iso(Vector2(w, 0)), _iso(Vector2(w, h)), _iso(Vector2(0, h)), _iso(Vector2.ZERO)]
	for i in 4:
		_line(rim[i], rim[i + 1], 1.0, Color("465263"))
	_mesh = ArrayMesh.new()
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _vertices
	arrays[Mesh.ARRAY_COLOR] = _colors
	_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_vertices.clear()
	_colors.clear()

func _draw() -> void:
	if _mesh != null:
		draw_mesh(_mesh, null)
