extends Node2D
## 连续地面批量网格；只在道路、废墟、土地或布局变化时重建，不逐帧录制数千块砖。
const TW := 96.0
const TH := 34.0
const DIRECTIONS := [Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT, Vector2i.UP]
var _city := preload("res://scripts/view/city_edge.gd").new()
var _key: Array = []

func _ready() -> void:
	_city.show_behind_parent = true
	add_child(_city)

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
	_city.resize_district(Game.unlocked_w, Game.unlocked_h)
	for y in Game.unlocked_h:
		for x in Game.unlocked_w:
			var cell := Vector2i(x, y)
			var variation := float(posmod(x * 41 + y * 71, 13) - 6) * 0.002
			var at := Vector2(cell)
			if Game.ruins.has(cell):
				_quad(at, Vector2.ONE, Color("46373a").lightened(variation))
				for i in 5:
					var p := at + Vector2(0.1 + posmod(x*17+y*13+i*23,68)*0.01, 0.1 + posmod(y*19+i*37,71)*0.01)
					var size := Vector2(0.21, 0.13) if i < 2 else Vector2(0.1, 0.07)
					_quad(p, size, Color("211f29"))
					_quad(p - Vector2.ONE*0.05, size, Color("79594a") if i == 1 else Color("5d5555"))
				for d: Vector2i in [Vector2i.RIGHT, Vector2i.DOWN, Vector2i.UP, Vector2i.LEFT]:
					if not Game.ruins.has(cell + d):
						var mid := at + Vector2.ONE * 0.5 + Vector2(d)*0.46
						var half := Vector2(d).orthogonal()*0.32
						_line(_iso(mid-half), _iso(mid+half), 2.2, Color("cf8747"))
			elif Game.roads.has(cell):
				_road(cell, variation)
			else:
				_pavement(cell, variation)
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
		_line(rim[i], rim[i + 1], 1.0, Color("728598"))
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

# 位掩码依次代表东、南、西、北。外围大道是布景，不接入寻路。
func road_mask(cell: Vector2i) -> int:
	var mask := 0
	for i in 4:
		var neighbor: Vector2i = cell + DIRECTIONS[i]
		if Game.roads.has(neighbor) or not Game.in_bounds(neighbor.x, neighbor.y):
			mask |= 1 << i
	return mask

func _road(cell: Vector2i, variance: float) -> void:
	var at := Vector2(cell)
	var center := at + Vector2.ONE * 0.5
	_quad(at, Vector2.ONE, Color("17212e").lightened(variance))
	var mask := road_mask(cell)
	if mask == 0:
		_quad(at + Vector2.ONE * 0.35, Vector2.ONE * 0.30, Color("626358"))
		_quad(at + Vector2.ONE * 0.41, Vector2.ONE * 0.18, Color("17212e"))
		return
	for i in 4:
		if not (mask & (1 << i)):
			continue
		var d := Vector2(DIRECTIONS[i])
		var side := d.orthogonal()
		var next: Vector2i = cell + DIRECTIONS[i]
		if not Game.in_bounds(next.x, next.y):
			var edge := center+d*0.5
			var delta := d*0.62
			_polygon(PackedVector2Array([_iso(edge-side*0.5),_iso(edge+side*0.5),_iso(edge+side*0.5+delta),_iso(edge-side*0.5+delta)]),Color("192331"))
			for stripe in range(-2,3):
				var p := edge+side*stripe*0.15+d*0.13
				_line(_iso(p),_iso(p+d*0.32),2.6,Color("97a7ac"))
		if mask in [7,11,13,14,15]:
			for j in range(-2, 3):
				var stripe := center + d * 0.38 + side * j * 0.13
				_line(_iso(stripe), _iso(stripe + d * 0.11), 2.1, Color("98abb0"))
		else:
			_line(_iso(center + d * 0.28), _iso(center + d * 0.5), 1.6, Color("d9ad65"))
			for sign_value: int in [-1,1]:
				var kerb := center + side * 0.421 * sign_value
				_line(_iso(kerb), _iso(kerb + d * 0.5), 0.85, Color("526375"))
	if mask in [1,2,4,8]:
		var stop: Vector2 = {1:Vector2.LEFT,2:Vector2.UP,4:Vector2.RIGHT,8:Vector2.DOWN}[mask]
		var end := center + stop * 0.28
		_line(_iso(end-stop.orthogonal()*0.28), _iso(end+stop.orthogonal()*0.28), 2.4, Color("a6b8bf"))

func _pavement(cell: Vector2i, variance: float) -> void:
	var at := Vector2(cell)
	var seed_value := posmod(cell.x * 17 + cell.y * 43 + cell.x * cell.y * 11, 97)
	var shade := Color("333e50").lightened(variance)
	if (cell.x / 4 + cell.y / 3) % 2 == 0:
		shade = shade.lerp(Color("263849"), 0.34)
	_quad(at, Vector2.ONE, shade)
	for d: Vector2 in [Vector2.RIGHT, Vector2.DOWN]:
		var major := cell.y % 4 == 0 if d.x > 0 else cell.x % 4 == 0
		_line(_iso(at), _iso(at+d), 1.4 if major else 0.8, Color("1f2b3a") if major else Color("293545"))
		if major:
			_line(_iso(at)+Vector2.DOWN, _iso(at+d)+Vector2.DOWN, 0.7, Color("485566"))
			if seed_value % 3 == 0:
				_line(_iso(at+d*0.1), _iso(at+d*0.25), 1.6, Color("778084"))
	if seed_value % 13 == 4:
		_quad(at+Vector2.ONE*0.21, Vector2.ONE*0.58, Color("485667"))
		_quad(at+Vector2.ONE*0.24, Vector2.ONE*0.52, Color("1d2934"))
		for slit in 6:
			var a := at + Vector2(0.31+slit*0.075, 0.29)
			_line(_iso(a), _iso(a+Vector2.DOWN*0.42), 1.5, Color("455567"))
	elif seed_value % 9 == 3:
		_quad(at+Vector2(0.13,0.17), Vector2(0.68,0.51), Color("293646"))
		_quad(at+Vector2(0.16,0.20), Vector2(0.62,0.45), Color("3d4857"))
		for bolt: Vector2 in [Vector2(0.21,0.25), Vector2(0.66,0.54)]:
			_quad(at+bolt, Vector2.ONE*0.055, Color("182432"))
	elif seed_value % 5 == 0:
		for i in 4:
			var p := _iso(at + Vector2(0.4,0.5)) + Vector2(posmod(seed_value*i,16)-8,i*2)
			_line(p,p+Vector2(4+seed_value%12,0),1.2,Color("405366"))
	# 沿街门前的灯光只落在空地上，随店铺搬迁更新。
	for d: Vector2i in [Vector2i.LEFT,Vector2i.UP]:
		var bid := Game.bid_at(cell+d)
		if bid < 0:
			continue
		var b: Dictionary = Game.buildings[Game.index_of_bid(bid)]
		if b.theme == "deco":
			continue
		var tint := ConfigDB.theme_color(b.theme, "neon")
		var near := at + Vector2.ONE*0.5 + Vector2(d)*0.5
		var tangent := Vector2(d).orthogonal()
		for i in 5:
			var p := near - Vector2(d)*(0.055+i*0.115)
			var span := tangent*(0.48-i*0.05)
			_line(_iso(p-span), _iso(p+span), 3.9, Color(tint, 0.17-i*0.03))
