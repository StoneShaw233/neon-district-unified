extends Node2D
## 场景装配：把 World / Camera / HUD 接起来

var world
var camera: Camera2D
var hud

func _ready() -> void:
	world = get_node("World")
	camera = get_node("Camera2D")
	hud = get_node("UI/HUD")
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
		for method in ["selftest_stage2", "selftest_stage11", "selftest_stage4", "selftest_stage5", "selftest_stage6", "selftest_stage7", "selftest_stage8", "selftest_stage9", "selftest_stage10", "selftest_stage12", "selftest_buildings", "selftest_adverse", "selftest_tutorial", "selftest_achievements", "selftest_expand"]:
			failures += int(Game.call(method))
		print("SELFTEST TOTAL: %d failures" % failures)
		get_tree().quit(1 if failures > 0 else 0)
		return
	if "--integration-test" in args:
		await get_tree().process_frame
		var suite = preload("res://tests/integration_test.gd").new()
		var failures: int = await suite.run(self)
		get_tree().quit(1 if failures > 0 else 0)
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
