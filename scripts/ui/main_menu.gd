extends Control
## 开局主界面。独立夜城背景，进入游戏后显示街区。

const UIStyle := preload("res://scripts/ui/ui_style.gd")
const SETTINGS_PATH := "user://settings.cfg"

var _new: Button
var hud
var _home: VBoxContainer
var _settings: VBoxContainer
var _ask: VBoxContainer
var _continue: Button
var _load: Button
var _full: Button
var _vsync: Button
var _ground_button: Button
var _grounding := true
var _volume: HSlider
var _legacy_hint: Label
var _volume_label: Label
var _fullscreen := false
var _vsync_on := true
var _volume_pct := 80


func _ready() -> void:
	EventBus.settings_requested.connect(_settings_from_game)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	if hud != null and hud.view != null:
		hud.view.visible = false
	var shade := GradientTexture2D.new()
	shade.gradient = Gradient.new()
	shade.gradient.offsets = PackedFloat32Array([0.0, 0.23, 0.58, 1.0])
	shade.gradient.colors = PackedColorArray([Color("050c1bf7"), Color("071327da"), Color("06132930"), Color("06132908")])
	shade.width = 512
	var dim := TextureRect.new()
	dim.texture = shade
	dim.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)
	var card := CenterContainer.new()
	card.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	card.offset_left = 80
	card.offset_right = 410
	add_child(card)
	var root := UIStyle.vbox(10)
	root.custom_minimum_size.x = 330
	card.add_child(root)
	var brand := UIStyle.hbox(12)
	root.add_child(brand)
	var mark = preload("res://scripts/ui/nav_icon.gd").new()
	mark.kind = "brand"
	mark.ink = UIStyle.CYAN
	mark.custom_minimum_size = Vector2(34, 34)
	brand.add_child(mark)
	var sub := UIStyle.label(15, UIStyle.CYAN)
	sub.text = "N E O N   D I S T R I C T"
	brand.add_child(sub)
	var title := UIStyle.label(64, Color("fff0ca"))
	title.text = "霓虹街区"
	title.add_theme_color_override("font_shadow_color", Color("b64454"))
	title.add_theme_constant_override("shadow_offset_x", 3)
	title.add_theme_constant_override("shadow_offset_y", 4)
	root.add_child(title)
	var line := ColorRect.new()
	line.custom_minimum_size = Vector2(0, 2)
	line.color = UIStyle.GOLD
	root.add_child(line)
	var gap := Control.new()
	gap.custom_minimum_size.y = 14
	root.add_child(gap)
	_home = UIStyle.vbox(10)
	root.add_child(_home)
	_continue = _btn("继续游戏", UIStyle.MONEY, _on_continue)
	_home.add_child(_continue)
	_new = _btn("新游戏", UIStyle.INK, _on_new)
	_home.add_child(_new)
	_load = _btn("读档", UIStyle.GOLD, _on_load)
	_home.add_child(_load)
	_home.add_child(_btn("设置", Color(0.78, 0.7, 1.0), _show_settings))
	_home.add_child(_btn("退出", UIStyle.DANGER, _on_quit))
	_settings = UIStyle.vbox(12)
	_settings.visible = false
	root.add_child(_settings)
	var st := UIStyle.label(18, UIStyle.INK)
	st.text = "设置"
	_settings.add_child(st)
	_full = _btn("显示：窗口", Color(0.7, 0.9, 1.0), _toggle_full)
	_settings.add_child(_full)
	_vsync = _btn("垂直同步：开", Color(0.7, 0.9, 1.0), _toggle_vsync)
	_settings.add_child(_vsync)
	_ground_button = _btn("地图：连续铺装", Color(0.7, 0.9, 1.0), _toggle_ground)
	_settings.add_child(_ground_button)
	_volume_label = UIStyle.label(13, UIStyle.MUTED)
	_settings.add_child(_volume_label)
	_volume = HSlider.new()
	_volume.min_value = 0
	_volume.max_value = 100
	_volume.step = 1
	_volume.custom_minimum_size = Vector2(280, 22)
	_volume.value_changed.connect(_on_volume)
	_settings.add_child(_volume)
	_settings.add_child(_btn("返回", UIStyle.INK, _show_home))
	_ask = UIStyle.vbox(10)
	_ask.visible = false
	root.add_child(_ask)
	var ask_title := UIStyle.label(16, UIStyle.GOLD)
	ask_title.text = "覆盖存档？"
	_ask.add_child(ask_title)
	var ask_body := UIStyle.label(13, UIStyle.INK)
	ask_body.text = "新游戏会覆盖当前存档。上一份会留在 slot1.json.bak。"
	ask_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ask_body.custom_minimum_size = Vector2(300, 0)
	_ask.add_child(ask_body)
	_ask.add_child(_btn("确认新游戏", UIStyle.DANGER, _do_new))
	_ask.add_child(_btn("取消", UIStyle.INK, _show_home))
	_load_settings()
	_apply_settings()
	_refresh()
	EventBus.return_to_menu.connect(_on_return)


func _btn(text: String, accent: Color, cb: Callable) -> Button:
	var b := UIStyle.make_button(text, accent, Vector2(300, 46))
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.add_theme_font_size_override("font_size", 17)
	_style_action(b, false)
	b.pressed.connect(cb)
	return b


func _style_action(button: Button, primary: bool) -> void:
	for state in ["normal", "hover", "pressed"]:
		var box := StyleBoxFlat.new()
		box.content_margin_left = 21
		box.bg_color = UIStyle.GOLD if primary else Color("101f32a8")
		box.border_width_left = 3
		box.border_color = Color("fff2c9") if primary else Color("54718b")
		if state != "normal":
			box.bg_color = Color("ffe0a0") if primary else Color("20435a")
			box.border_color = UIStyle.CYAN
		button.add_theme_stylebox_override(state, box)
		button.add_theme_color_override("font_color" if state == "normal" else "font_" + state + "_color", UIStyle.PANEL if primary else UIStyle.INK)

func _process(delta: float) -> void:
	if visible:
		_rain_time = fmod(_rain_time + delta, 20.0)
		queue_redraw()

var _rain_time := 0.0

func _draw() -> void:
	# 与夜景图保持同一裁切，车窗光带沿远处高架移动。
	var tex := preload("res://assets/environment/menu_background.png")
	var scale_factor := maxf(size.x / tex.get_width(), size.y / tex.get_height())
	var extent := tex.get_size() * scale_factor
	var origin := (size - extent) * 0.5
	var phase := fmod(_rain_time, 10.0) / 10.0
	for i in 17:
		var x := 0.26 + phase * 0.35 - i * 0.006
		if x < 0.29 or x > 0.485:
			continue
		var pos := origin + Vector2(x, 0.38 + (x - 0.29) * 0.18) * extent
		draw_rect(Rect2(pos, Vector2(4, 2) * scale_factor), Color(1, 0.78, 0.41, 0.64))
	for light in [Vector2(0.638, 0.022), Vector2(0.731, 0.06)]:
		draw_circle(origin + light * extent, 1.6 * scale_factor, Color(1, 0.26, 0.23, 0.45 + 0.4 * sin(_rain_time * PI)))
	for i in 110:
		var x := fposmod(i * 131.7 - _rain_time * 64.0, 1280.0) / 1280.0 * size.x
		var y := fposmod(i * 277.3 + _rain_time * (360 + 36 * (i % 5)), 720.0) / 720.0 * size.y
		draw_line(Vector2(x, y), Vector2(x - 2, y + 13), Color(0.67, 0.86, 1, 0.14), 1.0)

func _refresh() -> void:
	var playing: bool = Game.session_started
	_continue.visible = playing
	_continue.disabled = not playing
	var has: bool = Game.has_save()
	_load.disabled = not has
	_style_action(_continue, playing)
	_style_action(_new, not playing and not has)
	_style_action(_load, not playing and has)
	_home.move_child(_load, 1 if has and not playing else 2)
	var legacy := Game._Save.legacy_message()
	_load.text = ("读档" if playing else "继续游戏") if has else ("旧版存档 · 需新游戏" if not legacy.is_empty() else "读档（没有存档）")
	if _legacy_hint == null:
		_legacy_hint = UIStyle.label(12, UIStyle.GOLD)
		_legacy_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_legacy_hint.custom_minimum_size.x = 300
		_home.add_child(_legacy_hint)
	_legacy_hint.text = legacy
	_legacy_hint.visible = not legacy.is_empty()
	_full.text = "显示：全屏" if _fullscreen else "显示：窗口"
	_vsync.text = "垂直同步：开" if _vsync_on else "垂直同步：关"
	_ground_button.text = "地图：连续铺装" if _grounding else "地图：原版"
	_volume_label.text = "主音量  %d" % _volume_pct
	_volume.set_value_no_signal(_volume_pct)


func _show_home() -> void:
	_home.visible = true
	_settings.visible = false
	_ask.visible = false
	_refresh()


func _show_settings() -> void:
	_home.visible = false
	_settings.visible = true
	_refresh()


func _on_continue() -> void:
	_enter_play(false)


func _on_new() -> void:
	if Game.has_save() or not Game._Save.legacy_message().is_empty() or Game.session_started:
		_home.visible = false
		_settings.visible = false
		_ask.visible = true
		return
	_do_new()


func _do_new() -> void:
	if hud != null and hud.view != null:
		hud.view.cancel_placement()
		hud.view.selected_bid = -1
		hud.view.selected_rid = -1
	Game.new_game()
	_enter_play(true)


func _on_load() -> void:
	if not Game.load_slot(true):
		EventBus.notice.emit("没有可读的存档")
		_refresh()
		return
	if hud != null and hud.view != null:
		hud.view.cancel_placement()
		hud.view.selected_bid = -1
		hud.view.selected_rid = -1
		hud.view.build_mode = ""
	_enter_play(false)
	EventBus.notice.emit("读档 · 第%d天" % Game.day())


func _on_quit() -> void:
	get_tree().quit()


func _enter_play(show_tip: bool) -> void:
	Game.at_menu = false
	visible = false
	if hud != null:
		hud.visible = true
		if hud.view != null:
			hud.view.visible = true
	if Game.speed <= 0:
		Game.set_speed(1)
	else:
		Game.set_speed(Game.speed)
	if show_tip:
		EventBus.notice.emit("把「霓虹面馆」和「霓虹酒吧」贴在一起，再派人去做委托")


func _on_return() -> void:
	Game.at_menu = true
	Game.set_speed(0)
	if hud != null:
		hud.visible = false
		if hud.view != null:
			hud.view.visible = false
	visible = true
	_show_home()


func _toggle_full() -> void:
	_fullscreen = not _fullscreen
	_apply_settings()
	_save_settings()
	_refresh()


func _toggle_vsync() -> void:
	_vsync_on = not _vsync_on
	_apply_settings()
	_save_settings()
	_refresh()


func _on_volume(v: float) -> void:
	_volume_pct = int(v)
	_apply_settings()
	_save_settings()
	_volume_label.text = "主音量  %d" % _volume_pct


func _load_settings() -> void:
	var cf := ConfigFile.new()
	if cf.load(settings_path()) != OK:
		return
	_fullscreen = bool(cf.get_value("video", "fullscreen", false))
	_vsync_on = bool(cf.get_value("video", "vsync", true))
	_grounding = bool(cf.get_value("video", "grounding", true))
	_volume_pct = clampi(int(cf.get_value("audio", "volume", 80)), 0, 100)


func _save_settings() -> void:
	var cf := ConfigFile.new()
	cf.set_value("video", "fullscreen", _fullscreen)
	cf.set_value("video", "vsync", _vsync_on)
	cf.set_value("video", "grounding", _grounding)
	cf.set_value("audio", "volume", _volume_pct)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(settings_path().get_base_dir()))
	cf.save(settings_path())


func _apply_settings() -> void:
	if hud != null and hud.view != null:
		hud.view.set_grounding_enabled(_grounding)
	var mode := DisplayServer.WINDOW_MODE_FULLSCREEN if _fullscreen else DisplayServer.WINDOW_MODE_WINDOWED
	DisplayServer.window_set_mode(mode)
	var vs := DisplayServer.VSYNC_ENABLED if _vsync_on else DisplayServer.VSYNC_DISABLED
	DisplayServer.window_set_vsync_mode(vs)
	var bus := AudioServer.get_bus_index("Master")
	if bus < 0:
		return
	if _volume_pct <= 0:
		AudioServer.set_bus_mute(bus, true)
	else:
		AudioServer.set_bus_mute(bus, false)
		AudioServer.set_bus_volume_db(bus, linear_to_db(float(_volume_pct) / 100.0))

func _settings_from_game() -> void:
	_on_return()
	_show_settings()

func _toggle_ground() -> void:
	_grounding = not _grounding
	_apply_settings()
	_save_settings()
	_refresh()

static func settings_path() -> String:
	var slot: String = Game._Save.slot_path()
	return SETTINGS_PATH if slot == Game._Save.PATH else slot.get_base_dir().path_join("settings.cfg")
