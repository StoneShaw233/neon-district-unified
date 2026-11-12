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
	_build_border()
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
				# 小型检修盖嵌在铺装里，建筑绘制在它上方。
				if x % 6 == 2 and y % 6 == 2:
					_quad(Vector2(cell) + Vector2(0.26, 0.26), Vector2(0.48, 0.48), Color("222c36"))
					for slit in 4:
						var at := Vector2(cell) + Vector2(0.31 + slit * 0.1, 0.32)
						_line(_iso(at), _iso(at + Vector2(0, 0.34)), 1.0, Color("53606b"))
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

func _build_border() -> void:
	var w := float(Game.unlocked_w)
	var h := float(Game.unlocked_h)
	# 周边的低对比度路面属于世界坐标，不与屏幕背景产生不同的移动速度。
	for band in range(6, 0, -1):
		var margin := 0.65 + float(band) * 0.20
		_quad(Vector2(-margin, -margin), Vector2(w + margin * 2, h + margin * 2), Color(0.025, 0.038, 0.05, 0.055))
	var apron := 0.62
	var top := PackedVector2Array([_iso(Vector2(-apron, -apron)), _iso(Vector2(w + apron, -apron)), _iso(Vector2(w + apron, h + apron)), _iso(Vector2(-apron, h + apron))])
	# 14 像素低矮混凝土边缘，没有悬空支柱。
	var down := Vector2(0, 14)
	for i in [1, 2]:
		var a := top[i]
		var b := top[i + 1]
		_polygon(PackedVector2Array([a, b, b + down, a + down]), Color("202a34") if i == 1 else Color("18232d"))
		_line(a + down, b + down, 3.0, Color("101a24"))
		_line(a + Vector2(0, 6), b + Vector2(0, 6), 1.0, Color("3b4854"))
		var sections := maxi(1, int(a.distance_to(b) / 100))
		for j in range(1, sections):
			var at := a.lerp(b, float(j) / sections)
			_line(at, at + down, 1.0, Color("111c27"))
	_polygon(top, Color("303a44"))
	# 整块街区共用一圈排水槽，位于可建造范围之外。
	var drain := [_iso(Vector2(-0.20, -0.20)), _iso(Vector2(w + 0.20, -0.20)), _iso(Vector2(w + 0.20, h + 0.20)), _iso(Vector2(-0.20, h + 0.20))]
	for i in 4:
		var a: Vector2 = drain[i]
		var b: Vector2 = drain[(i + 1) % 4]
		_line(a, b, 4.0, Color("17232e"))
		_line(a + Vector2(0, -2), b + Vector2(0, -2), 0.7, Color("647079"))
		var count := maxi(1, int(a.distance_to(b) / 12))
		var normal := (b - a).normalized().orthogonal() * 1.5
		for j in count:
			var at := a.lerp(b, (float(j) + 0.5) / count)
			_line(at - normal, at + normal, 1.1, Color("445361"))
	# 少量安全标记与嵌入式边灯，避免整圈霓虹光框。
	for x in range(2, int(w), 4):
		var at := Vector2(float(x), h + 0.30)
		_quad(at, Vector2(0.32, 0.16), Color("18242e"))
		_quad(at + Vector2(0.025, 0.03), Vector2(0.25, 0.045), Color("78a5a1"))
	for y in range(2, int(h), 4):
		var at := Vector2(w + 0.3, float(y))
		_quad(at, Vector2(0.16, 0.32), Color("17232d"))
		for stripe in 3:
			_quad(at + Vector2(0.025, float(stripe) * 0.10), Vector2(0.11, 0.045), Color("ad8d50"))
