extends Control
## 与 Godot UI 一起缩放的线条图标，不依赖系统符号字体。
var kind := "build"
var ink := Color("b3bfd5"):
	set(value):
		ink = value
		queue_redraw()

func _ready() -> void:
	custom_minimum_size = Vector2(26, 26)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func _line(points: Array) -> void:
	var path := PackedVector2Array()
	for point: Vector2 in points:
		path.append(point * size / 28.0)
	draw_polyline(path, ink, 1.8, true)

func _draw() -> void:
	match kind:
		"brand":
			_line([Vector2(2, 25), Vector2(2, 18), Vector2(7, 18), Vector2(7, 10), Vector2(12, 10), Vector2(12, 3), Vector2(17, 3), Vector2(17, 25)])
			_line([Vector2(20, 25), Vector2(20, 14), Vector2(25, 14), Vector2(25, 25)])
		"build":
			_line([Vector2(5, 25), Vector2(17, 10), Vector2(22, 14)])
			_line([Vector2(8, 6), Vector2(13, 2), Vector2(25, 12), Vector2(21, 17), Vector2(8, 6)])
		"people":
			draw_circle(size * Vector2(0.37, 0.25), size.x * 0.13, ink, false, 1.8, true)
			draw_circle(size * Vector2(0.76, 0.35), size.x * 0.10, ink, false, 1.8, true)
			_line([Vector2(2, 25), Vector2(2, 19), Vector2(6, 15), Vector2(15, 15), Vector2(19, 19), Vector2(19, 25), Vector2(2, 25)])
			_line([Vector2(21, 17), Vector2(26, 20), Vector2(26, 25), Vector2(22, 25)])
		"gig":
			_line([Vector2(8, 5), Vector2(4, 5), Vector2(4, 26), Vector2(24, 26), Vector2(24, 5), Vector2(20, 5)])
			_line([Vector2(9, 2), Vector2(19, 2), Vector2(19, 8), Vector2(9, 8), Vector2(9, 2)])
			_line([Vector2(9, 13), Vector2(19, 13)])
			_line([Vector2(9, 18), Vector2(19, 18)])
		"research":
			_line([Vector2(9, 2), Vector2(19, 2)])
			_line([Vector2(11, 2), Vector2(11, 11), Vector2(3, 24), Vector2(4, 26), Vector2(24, 26), Vector2(25, 24), Vector2(17, 11), Vector2(17, 2)])
			_line([Vector2(8, 19), Vector2(20, 19)])
		"business":
			_line([Vector2(3, 13), Vector2(5, 3), Vector2(23, 3), Vector2(25, 13), Vector2(3, 13)])
			_line([Vector2(5, 15), Vector2(5, 26), Vector2(23, 26), Vector2(23, 15)])
			_line([Vector2(10, 26), Vector2(10, 19), Vector2(18, 19), Vector2(18, 26)])
		"more":
			for x in [0.2, 0.5, 0.8]:
				draw_circle(size * Vector2(x, 0.5), 2.1, ink, true, -1, true)
		"settings":
			draw_circle(size * 0.5, size.x * 0.29, ink, false, 2.0, true)
			draw_circle(size * 0.5, size.x * 0.10, ink, false, 1.5, true)
			for i in 8:
				var direction := Vector2.from_angle(float(i) * TAU / 8.0)
				draw_line(size * 0.5 + direction * size.x * 0.30, size * 0.5 + direction * size.x * 0.43, ink, 2.5, true)
