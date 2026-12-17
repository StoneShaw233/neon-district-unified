extends RefCounted
const Geometry = preload("res://scripts/view/sprite_geometry.gd")
const Validator = preload("res://scripts/core/config_validator.gd")
var checks := 0
var failures := 0

func _expect(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		print("GROUNDING FAIL: " + message)

func run(main) -> int:
	Game.new_game()
	Game.at_menu = false
	Game.set_speed(0)
	Game.money = 100000
	Game.star = Game.MAX_STAR
	var view = main.world
	var enabled: bool = view.grounding_enabled
	view.set_grounding_enabled(true)
	for fid in ["neon_noodle", "neon_bar", "underground_clinic"]:
		for rotation in 4:
			var row := {"fid": fid, "gx": 3, "gy": 3, "size": 2, "rot": rotation}
			var texture: Texture2D = view._bank.building_tex(fid, rotation)
			var result := Geometry.placement(row, texture, view.TW, view.TH)
			_expect(result["calibrated"] == (rotation == 0), "calibrate only verified front: " + fid + str(rotation))
			_expect(view._building_bounds(row).encloses(result["rect"]), "culling encloses full sprite: " + fid + str(rotation))
			if rotation == 0:
				var metadata: Dictionary = ConfigDB.facilities[fid]["grounding"]["0"]
				var scale_value: float = result["rect"].size.x / float(texture.get_width())
				var actual: Vector2 = result["rect"].position + Vector2(metadata["contact"][0], metadata["contact"][1]) * scale_value
				_expect(actual.distance_to(view.corner(5, 5)) < 0.001, "image contact lands on grid corner: " + fid)
				_expect(absf(result["edge"][2].x - result["edge"][0].x - 192.0) < 0.001, "physical contact width matches two tiles: " + fid)
			var old := Geometry.placement(row, texture, view.TW, view.TH, false)
			_expect(not old["calibrated"] and is_equal_approx(old["rect"].size.x, 201.6), "legacy geometry preserved: " + fid + str(rotation))
	var texture: Texture2D = view._bank.building_tex("neon_noodle", 0)
	var row := {"fid": "neon_noodle", "gx": 3, "gy": 3, "size": 2, "rot": 0}
	var ghost := Geometry.placement(row, texture, view.TW, view.TH)
	Game.build("neon_noodle", 3, 3)
	var built := Geometry.placement(Game.buildings[0], texture, view.TW, view.TH)
	_expect(ghost["rect"].is_equal_approx(built["rect"]), "placement preview and actual sprite agree")
	Game.move_building(Game.buildings[0]["bid"], 8, 3)
	var moved := Geometry.placement(Game.buildings[0], texture, view.TW, view.TH)
	_expect((moved["rect"].position - built["rect"].position).is_equal_approx(view.corner(5, 0)), "moving only translates calibrated sprite")
	var synthetic := Image.create(32, 32, false, Image.FORMAT_RGBA8)
	var mismatch := Geometry.placement(row, ImageTexture.create_from_image(synthetic), view.TW, view.TH)
	_expect(not mismatch["calibrated"], "changed source dimensions safely fall back")
	var surface = view._surface
	surface.sync()
	var rebuilds: int = surface.rebuilds
	var city = surface._city
	var revisions: int = city.revisions
	for i in 5:
		surface.sync()
	_expect(surface.rebuilds == rebuilds, "stable floor does not rebuild every frame")
	var state := Game.to_state()
	view.set_grounding_enabled(false)
	_expect(not surface.visible and Game.to_state() == state, "legacy appearance leaves save and gameplay unchanged")
	view.set_grounding_enabled(true)
	_expect(surface.visible and Game.to_state() == state, "restoring continuous floor does not change gameplay")
	Game.build_road(Vector2i(1, 1))
	surface.sync()
	_expect(surface.rebuilds == rebuilds + 1, "laying road refreshes floor")
	Game.roads.erase(Vector2i(1, 1))
	Game.roads[Vector2i(2, 1)] = true
	surface.sync()
	_expect(surface.rebuilds == rebuilds + 2, "same-size road replacement invalidates cache")
	Game.ruins[Vector2i(1, 2)] = true
	surface.sync()
	Game.clear_ruin(Vector2i(1, 2))
	surface.sync()
	_expect(surface.rebuilds == rebuilds + 4, "adding and clearing rubble refreshes floor")
	_expect(city.revisions == revisions, "roads and ruins reuse the city backdrop")
	_expect(surface.road_mask(Vector2i(0,0)) == 12, "perimeter streets connect to outside lanes")
	var center := Vector2i(5, 8)
	for mask in 16:
		for i in 4:
			var p: Vector2i = center + surface.DIRECTIONS[i]
			if mask & (1 << i):
				Game.roads[p] = true
			else:
				Game.roads.erase(p)
		_expect(surface.road_mask(center) == mask, "road topology %d" % mask)
	for direction in surface.DIRECTIONS:
		Game.roads.erase(center+direction)
	_expect(not Game.can_build_road(Vector2i(-1,1)) and not Game.can_build("neon_bar",Game.unlocked_w,3), "decorative streets unavailable for construction")
	var perimeter := 2.0*(Game.unlocked_w+Game.unlocked_h+4*1.22)
	_expect(city._route(0,1.22).is_equal_approx(city._route(perimeter,1.22)), "traffic loop closes")
	Game.star = 2
	var old_width := Game.unlocked_w
	Game.expand_land("x")
	surface.sync()
	_expect(Game.unlocked_w > old_width and surface.tile_count == Game.unlocked_w * Game.unlocked_h, "purchased land enters continuous floor")
	_expect(city.revisions == revisions+1 and city.extent == Vector2i(Game.unlocked_w,Game.unlocked_h), "city follows expansion")
	_expect(Game.expand_land("y"), "south expansion")
	surface.sync()
	_expect(city.extent.y == Game.unlocked_h, "waterfront follows new southern edge")
	state = Game.to_state()
	Game.from_state(state)
	surface.sync()
	_expect(Game.to_state() == state, "visual update survives save/load without new save fields")
	var tables := Validator.read_tables()
	for bad in ["bad", {"4": {}}, {"0": {"image_size": [380, 420], "contact": [-1, 200], "west": [10, 200], "east": [300, 200]}}]:
		var broken := tables.duplicate(true)
		broken["facilities"][0]["grounding"] = bad
		var errors := Validator.validate(broken, false)
		_expect(not errors.is_empty() and "grounding" in errors[0], "invalid contact metadata has diagnostics")
	var menu = load("res://scripts/ui/main_menu.gd").new()
	menu.hud = main.hud
	main.get_node("UI").add_child(menu)
	await main.get_tree().process_frame
	menu._grounding = true
	menu._apply_settings()
	menu._toggle_ground()
	_expect(not view.grounding_enabled and "原版" in menu._ground_button.text, "settings button selects legacy appearance")
	var settings := ConfigFile.new()
	settings.load(menu.settings_path())
	_expect(settings.get_value("video", "grounding", true) == false and menu.settings_path().begins_with("user://tests/"), "appearance preference persists in isolated test settings")
	menu._toggle_ground()
	_expect(view.grounding_enabled and "连续铺装" in menu._ground_button.text, "settings can restore continuous floor")
	menu.queue_free()
	view.set_grounding_enabled(enabled)
	print("GROUNDING TOTAL: %d checks, %d failures" % [checks, failures])
	return failures
