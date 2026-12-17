extends Node2D
## 街区以外的布景。只有土地尺寸变化时才重新录制绘制命令。
var extent := Vector2i.ZERO
var revisions := 0
var _traffic: Node2D
var _time := 0.0

func _ready() -> void:
	_traffic = Node2D.new()
	add_child(_traffic)
	_traffic.draw.connect(_draw_traffic)

func _process(delta: float) -> void:
	if Game.at_menu or not is_visible_in_tree() or Game.speed == 0:
		return
	_time += delta
	_traffic.queue_redraw()

const CYAN := Color("59cbd3")
const GOLD := Color("e6a75d")
const RED := Color("df5760")
const NIGHT := Color("0b1421")

func resize_district(w: int, h: int) -> void:
	if extent == Vector2i(w,h):
		return
	extent = Vector2i(w,h)
	revisions += 1
	if _traffic:
		_traffic.queue_redraw()
	queue_redraw()

func _iso(p: Vector2) -> Vector2:
	return Vector2(48*(p.x-p.y),17*(p.x+p.y))

func _face(a: Vector2, b: Vector2, delta: Vector2, color: Color) -> void:
	draw_colored_polygon(PackedVector2Array([a,b,b+delta,a+delta]),color)

func _pad(at: Vector2, size: Vector2, color: Color) -> void:
	_face(_iso(at), _iso(at+Vector2(size.x,0)), _iso(Vector2(0,size.y)),color)

func _glow(p: Vector2, light: Color, radius: float) -> void:
	for i in range(5,0,-1):
		draw_circle(p, radius*i/5.0, Color(light,0.035))
	draw_circle(p, 2.1, light)

func _draw() -> void:
	if extent == Vector2i.ZERO:
		return
	var w := float(extent.x)
	var h := float(extent.y)
	var rng := RandomNumberGenerator.new()
	rng.seed = 815
	# 两岸之间的航道及碎光。
	_pad(Vector2(-40,-40), Vector2(w+110,h+110),Color("0c1c2b"))
	for i in 1500:
		var point := _iso(Vector2(rng.randf_range(-3,w+30),rng.randf_range(-3,h+30)))
		draw_line(point,point+Vector2(rng.randf_range(3,42),0),Color("173144",0.56),rng.randf_range(1,2.4))
	for side in 2:
		var start := Vector2(w+9,-24) if side == 0 else Vector2(-24,h+9)
		var axis := Vector2.DOWN if side == 0 else Vector2.RIGHT
		var across := Vector2.RIGHT if side == 0 else Vector2.DOWN
		_pad(start,axis*95+across*55,Color("142333"))
		for i in range(0,78,3):
			var limit := h if side == 0 else w
			var along := float(i-24)
			if absf(along+1.25-floorf(limit*0.5)) < 2.3 or absf(along+1.25-limit-1.65) < 2.5 or absf(along+1.25+1.65) < 2.5:
				continue
			var at := start+axis*i
			var p := _iso(at)
			draw_line(p,p+_iso(axis*3),Color("506077"),4)
			for j in 3:
				var location := at + across*(0.35+j*1.55)
				var color: Color = [Color("293e50"),Color("40343c"),Color("1e3f49")][rng.randi_range(0,2)]
				_box(location,axis*2.48+across*1.08,20,color)
				for rib in 9:
					var a := _iso(location+axis*(0.14+rib*0.27))+Vector2.UP*20
					draw_line(a,a+_iso(across*1.08),color.lightened(0.06),1.8)
				if j == 0:
					_glow(p,CYAN if i%2 else GOLD,14)
	# 沿两条后街分层排布不同高度的厂房与公寓。
	_pad(Vector2(-40,-40),Vector2(w+40,h+40),Color("152333"))
	for row: int in [2,1,0]:
		var depth := -6.1-row*3.2
		for side in 2:
			var length := extent.x if side == 0 else extent.y
			for i in range(-3-row*3,length,3):
				rng.seed = 713 + row*700 + side*103 + i
				var at := Vector2(i,depth) if side == 0 else Vector2(depth,i)
				var height := rng.randi_range(46,127) + row*32
				if row == 0 and i%4 == 0:
					height = 32
				_tower(at,height,row,rng)
	_bridge(Vector2(w+1.65, floorf(h*0.5)),Vector2.RIGHT,34)
	_bridge(Vector2(floorf(w*0.5),h+1.65),Vector2.DOWN,34)
	# 道路穿过街区外的路口，前景过桥，避免形成一圈封闭底座。
	for side in 2:
		var axis := Vector2.RIGHT if side == 0 else Vector2.DOWN
		var across := Vector2.DOWN if side == 0 else Vector2.RIGHT
		var span := w if side == 0 else h
		var other := h if side == 0 else w
		for offset: float in [-1.65,other+1.65]:
			_avenue(across*offset,axis,span)
			if offset > 0:
				_junction(across*offset+axis*floorf(span*0.5))
	for x: float in [-1.65,w+1.65]:
		for y in [-1.65,h+1.65]:
			_junction(Vector2(x,y))
	_pad(Vector2(-0.60,-0.60),Vector2(w+1.2,h+1.2),Color("394757"))
	for side in 2:
		var axis := Vector2.RIGHT if side == 0 else Vector2.DOWN
		var across := Vector2.DOWN if side == 0 else Vector2.RIGHT
		var span := w if side == 0 else h
		var other := h if side == 0 else w
		for offset: float in [-0.34,other+0.34]:
			var origin := across*offset
			draw_line(_iso(origin),_iso(origin+axis*span),Color("142333"),4)
			for i in int(span):
				var p := _iso(origin+axis*(i+0.03))
				draw_line(p,p+_iso(axis*0.94),Color("536273"),1.6)
				if i%5 == 2:
					draw_line(p,p+_iso(axis*0.48),GOLD,2)
			for i in range(1,int(span),5):
				var p := _iso(origin+axis*(i+0.3))
				if offset < 0:
					_lamp(p,signf(_iso(axis).x),CYAN if side == 0 else GOLD)
				else:
					_bollard(p)
					_bollard(p+_iso(axis*0.38))
		var edge := across*(other+2.82)
		for i in int(span):
			if i in [int(span)/2-1,int(span)/2]:
				continue
			var p := _iso(edge+axis*i)
			var q := p+_iso(axis)
			_face(p,q,Vector2(0,21),Color("101825"))
			draw_line(p,q,Color("526271"),3)
			draw_line(p+Vector2.UP*12,q+Vector2.UP*12,Color("445867"),2)
			draw_line(p,p+Vector2.UP*15,NIGHT,4)
			if i%4 == 1:
				_lamp(p,signf(_iso(axis).x),GOLD)
				_reflection(p+Vector2.DOWN*24,GOLD,rng)

func _box(at: Vector2, size: Vector2, height: float, roof: Color) -> void:
	var top := Vector2.UP*height
	var a := _iso(at)
	var b := _iso(at + Vector2(size.x,0))
	var c := _iso(at+size)
	var d := _iso(at + Vector2(0,size.y))
	_face(b,c,top,roof.darkened(0.35))
	_face(d,c,top,roof.darkened(0.55))
	_face(a+top,b+top,d-a,roof)
	draw_line(d+top,c+top,roof.lightened(0.06),1.5)
	draw_line(c+top,b+top,roof.lightened(0.12),1.5)
	draw_line(c,c+top,NIGHT,2)

func _tower(at: Vector2, height: int, row: int, rng: RandomNumberGenerator) -> void:
	var sz := Vector2(rng.randf_range(1.7,2.85),rng.randf_range(1.9,2.8))
	var roof := Color("182c40").lerp(Color("374052"),rng.randf()*0.8)
	_box(at,sz,height,roof)
	var front := _iso(at+sz)
	var top := front+Vector2.UP*height
	var light: Color = [CYAN,GOLD,Color("749cd9"),RED][rng.randi_range(0,3)]
	for side: int in [-1,1]:
		var dir := Vector2(side, -17.0/48)
		var length := (sz.x if side < 0 else sz.y)*48
		for floor_index in range(13,height-8,17):
			var p := top+Vector2.DOWN*floor_index
			draw_line(p,p+dir*length,Color("0e1b2c"),8)
			for x in range(7,int(length)-10,14):
				if rng.randf() < 0.48:
					continue
				var tint := light if rng.randf() < 0.4 else Color("6f92a3")
				draw_line(p+dir*x,p+dir*(x+8),tint.darkened(rng.randf_range(0.12,0.57)),4)
		for x: float in [3,length-5]:
			var a := top+dir*x
			draw_line(a,a+Vector2.DOWN*height,Color("293b4a"),4)
	if rng.randf() < 0.58:
		draw_line(top+Vector2(8,3),top+Vector2(8,minf(51,height-5)),NIGHT,12)
		for i in range(7,mini(height-5,47),8):
			draw_line(top+Vector2(5,i),top+Vector2(11,i),light,4)
	var up := Vector2.ONE*height/34.0
	_box(at+Vector2.ONE*0.55-up,Vector2(0.73,0.63),14,roof.darkened(0.18))
	if rng.randf() < 0.4:
		var mast := _iso(at+Vector2(0.45,0.45)-up)
		draw_line(mast,mast+Vector2.UP*36,Color("132335"),3)
		_glow(mast+Vector2.UP*36, RED,10)
	else:
		_box(at+Vector2(0.27,1.32)-up,Vector2(0.92,0.28),8,roof.darkened(0.35))
		for k in 3:
			var p := _iso(at+Vector2(0.36+k*0.24,1.4)-up)
			draw_line(p,p+Vector2.UP*16,Color("0c1929"),6)
			draw_line(p+Vector2.UP*14,p+Vector2.UP*16,Color("586576"),6)
	if row == 0 and height > 64:
		var base := top+Vector2(14,19)
		_face(base,base+Vector2(49,-17),Vector2.DOWN*22,NIGHT)
		for j in 6:
			var a := base + Vector2(5+j*7,-j*2.48+3)
			draw_line(a,a+Vector2.DOWN*(13 if j%3 else 7),light.darkened(0.32),4)
		for k in 2:
			var p := front+Vector2(-21-k*8, -10-k*3)
			draw_line(p,p+Vector2.UP*(height-20),Color("3c5064"),3)

func _bridge(origin: Vector2, axis: Vector2, length: float) -> void:
	var a := _iso(origin)
	var b := _iso(origin+axis*length)
	draw_line(a,b,NIGHT,79)
	draw_line(a,b,Color("253345"),68)
	for side: int in [-1,1]:
		var delta := Vector2.DOWN*side*31
		draw_line(a+delta,b+delta,Color("667685"),2)
	for i in int(length):
		var p := a+_iso(axis*i)
		if i in [2,4,6]:
			for dir: int in [-1,1]:
				var post := p+Vector2.DOWN*dir*32
				draw_line(post,post+Vector2.UP*19,NIGHT,5)
				_glow(post+Vector2.UP*19,CYAN,13)
		draw_line(p,p+_iso(axis*0.45),Color("947752"),2)

func _avenue(origin: Vector2, axis: Vector2, length: float) -> void:
	var a := _iso(origin-axis*2.65)
	var b := _iso(origin+axis*(length+26))
	draw_line(a,b,Color("0d1623"),82)
	draw_line(a,b,Color("273547"),72)
	draw_line(a,b,Color("172331"),60)
	for side: int in [-1,1]:
		var edge := Vector2.DOWN*side*28
		draw_line(a+edge,b+edge,Color("536170"),1.4)
		draw_line(a+edge*0.14,b+edge*0.14,Color("977850"),1.35)
	for i in range(-2,int(length)+24):
		var p := _iso(origin+axis*i)
		for sign_value: int in [-1,1]:
			var lane := p+Vector2.DOWN*sign_value*16
			draw_line(lane,lane+_iso(axis*0.36),Color("839192"),1.5)

# 两车道按同一圈道路的弧长采样，前后轮分别采样，拐弯时车身自然转向。
func _route(distance: float, inset: float) -> Vector2:
	var w := extent.x + 2*inset
	var h := extent.y + 2*inset
	var t := fposmod(distance, 2*(w+h))
	var p := Vector2(-inset,-inset)
	if t < w:
		p.x += t
	elif t < w+h:
		p += Vector2(w,t-w)
	elif t < 2*w+h:
		p += Vector2(2*w+h-t,h)
	else:
		p.y += 2*(w+h)-t
	return _iso(p)

func _draw_traffic() -> void:
	for lane in 2:
		var direction := 1 if lane == 0 else -1
		var inset := 1.65 + direction*0.43
		var perimeter := 2.0*(extent.x+extent.y+4*inset)
		var count := floori(perimeter/9)
		for i in count:
			var distance := (i+lane*0.32)*perimeter/count + _time*direction*(1.75+lane*0.25)
			var p := _route(distance, inset)
			var d := _route(distance+direction*0.85, inset) - p
			var paint: Color = [Color("385062"),Color("6a4041"),Color("59626a")][(i+lane)%3]
			_traffic.draw_line(p,p+d,NIGHT,13)
			_traffic.draw_line(p+Vector2.UP*5,p+d+Vector2.UP*5,paint,10)
			_traffic.draw_line(p+d*0.21+Vector2.UP*8,p+d*0.76+Vector2.UP*8,Color("162636"),9)
			_traffic.draw_line(p,p+d*0.09,RED,4)
			_traffic.draw_line(p+d*0.92,p+d,CYAN,4)
			_traffic.draw_line(p+d*1.06,p+d*1.6,Color(CYAN,0.08),9)

func _junction(at: Vector2) -> void:
	_pad(at-Vector2.ONE,Vector2.ONE*2,Color("1a2838"))
	for dir: Vector2 in [Vector2.LEFT,Vector2.RIGHT,Vector2.UP,Vector2.DOWN]:
		for i in range(-4,5):
			var p := at+dir*1.14+dir.orthogonal()*i*0.17
			draw_line(_iso(p),_iso(p+dir*0.32),Color("899ba4"),3.1)

func _lamp(at: Vector2, side: float, light: Color) -> void:
	var top := at+Vector2.UP*50
	draw_line(at,top,NIGHT,5)
	draw_line(at+Vector2.RIGHT,top+Vector2.RIGHT,Color("5b707f"),1.5)
	draw_line(top,top+Vector2(side*19,-6),NIGHT,4)
	var bulb := top+Vector2(side*19,-4)
	draw_line(bulb,bulb-Vector2(side*10,0),light,3)
	_glow(bulb,light,24)
	for i in range(4,0,-1):
		_pad(_unproject(at)-Vector2.ONE*i*0.13,Vector2.ONE*i*0.26,Color(light,0.04))

func _unproject(at: Vector2) -> Vector2:
	return Vector2(at.y/34+at.x/96,at.y/34-at.x/96)

func _bollard(p: Vector2) -> void:
	draw_line(p,p+Vector2.UP*10,NIGHT,5)
	draw_line(p+Vector2.UP*7,p+Vector2.UP*10,GOLD,4)

func _reflection(p: Vector2, light: Color, rng: RandomNumberGenerator) -> void:
	for j in 26:
		var point := p + Vector2(rng.randf_range(-12,12),j*3)
		draw_line(point,point+Vector2(rng.randf_range(3,22),0),Color(light,0.28-j*0.01),2)
