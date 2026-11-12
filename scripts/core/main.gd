extends Node2D
## 场景装配：把 World / Camera / HUD 接起来

var world
var camera: Camera2D
var hud

func _ready() -> void:
	get_tree().auto_accept_quit = false
	if not ConfigDB.validation_errors.is_empty():
		get_tree().quit(1)
		return
	world = get_node("World")
	camera = get_node("Camera2D")
	hud = get_node("UI/HUD")
	var backdrop := CanvasLayer.new()
	backdrop.name = "Environment"
	backdrop.layer = -10
	var environment = preload("res://scripts/view/environment_background.gd").new()
	environment.world = world
	backdrop.add_child(environment)
	add_child(backdrop)
	world.camera = camera
	hud.view = world
	hud.visible = false
	var center: Vector2 = world.iso(Vector2(Game.unlocked_w * 0.5, Game.unlocked_h * 0.5))
	camera.position = Vector2(center.x - 24.0, center.y + 46.0)
	camera.zoom = Vector2(0.88, 0.88)
	camera.position_smoothing_enabled = true
	camera.position_smoothing_speed = 8.0
	# 自动化入口：--autostart 跳过主菜单直接开局（配合 --quit-after 空跑）；
	# --selftest 开局后跑断言并退出。正式游玩不受影响。
	var args := OS.get_cmdline_user_args()
	if "--selftest" in args:
		Game.new_game()
		var failures := 0
		var suite = load(_test_path("system_test")).new()
		for method in ["selftest_stage2", "selftest_stage11", "selftest_stage4", "selftest_stage5", "selftest_stage6", "selftest_stage7", "selftest_stage8", "selftest_stage9", "selftest_stage10", "selftest_stage12", "selftest_buildings", "selftest_adverse", "selftest_tutorial", "selftest_achievements", "selftest_expand", "selftest_simplified"]:
			failures += int(suite.call(method))
		print("SELFTEST TOTAL: %d failures" % failures)
		get_tree().quit(1 if failures > 0 else 0)
		return
	if "--integration-test" in args:
		await get_tree().process_frame
		var suite = load(_test_path("integration_test")).new()
		var failures: int = await suite.run(self)
		get_tree().quit(1 if failures > 0 else 0)
		return
	if "--engineering-test" in args or "--benchmark" in args:
		await get_tree().process_frame
		var path := _test_path("benchmark") if "--benchmark" in args else _test_path("engineering_test")
		var suite = load(path).new()
		var failures: int = await suite.run(self)
		get_tree().quit(1 if failures > 0 else 0)
		return
	if "--export-smoke" in args:
		await _export_smoke()
		return
	var music = preload("res://scripts/core/music.gd").new()
	music.name = "Music"
	add_child(music)
	if "--autostart" in args:
		Game.new_game()
		Game.at_menu = false
		hud.visible = true
		Game.set_speed(1)
		return
	var menu = preload("res://scripts/ui/main_menu.gd").new()
	menu.hud = hud
	get_node("UI").add_child(menu)

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		if Game.session_started and not Game.save_slot(true):
			# 保持窗口打开，让玩家重试保存或从菜单退出。
			return
		get_tree().quit()

func _export_smoke() -> void:
	var failures := 0
	if ProjectSettings.has_setting("autoload/_mcp_game_helper"):
		print("EXPORT SMOKE FAIL: debug helper included")
		failures += 1
	if ResourceLoader.exists(_test_path("system_test")):
		print("EXPORT SMOKE FAIL: test suite included")
		failures += 1
	for f in ConfigDB.facility_list:
		if f.get("implemented", false) and world._bank.building_tex(String(f["id"]), 0) == null:
			failures += 1
	var score = preload("res://scripts/core/music.gd").new()
	for id in score.TRACKS:
		var stream: AudioStream = score._stream(String(score.TRACKS[id]))
		if not stream is AudioStreamOggVorbis or stream.get_length() < 80.0:
			failures += 1
	score.free()
	if not UIFont.get_font().has_char(0x9713) or not UIFont.get_font().has_char(0x8857):
		print("EXPORT SMOKE FAIL: Chinese glyphs unavailable")
		failures += 1
	world.set_grounding_enabled(true)
	world._surface.sync()
	for fid in ["neon_noodle", "neon_bar", "underground_clinic"]:
		var row := {"fid": fid, "gx": 1, "gy": 1, "size": 2, "rot": 0}
		var geometry: Dictionary = world.SpriteGeometry.placement(row, world._bank.building_tex(fid, 0), world.TW, world.TH)
		if not geometry["calibrated"]:
			print("EXPORT SMOKE FAIL: grounding metadata unavailable: " + fid)
			failures += 1
	if world._surface._mesh == null:
		print("EXPORT SMOKE FAIL: continuous ground mesh unavailable")
		failures += 1
	Game.new_game()
	if not Game.save_slot(true) or not Game.load_slot(true):
		failures += 1
	Game.at_menu = false
	hud.visible = true
	Game.set_speed(1)
	for i in 60:
		await get_tree().process_frame
	print("EXPORT SMOKE: PASS" if failures == 0 else "EXPORT SMOKE FAIL: %d" % failures)
	get_tree().quit(1 if failures > 0 else 0)

static func _test_path(suite: String) -> String:
	# 不把完整测试资源路径写成常量，否则导出依赖扫描会把测试打入成品。
	return "res://tests/%s.gd" % suite
