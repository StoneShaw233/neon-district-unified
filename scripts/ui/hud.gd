extends Control
## 街区优先：顶部状态、底部导航、按需抽屉与上下文详情。

const UIStyle := preload("res://scripts/ui/ui_style.gd")
const DRAWER_WIDTH := 480.0
const DRAWER_LEFT := 18.0
const NavIcon = preload("res://scripts/ui/nav_icon.gd")

var view
var bank
var _top: PanelContainer
var _dock: PanelContainer
var _more: PanelContainer
var _more_button: Button
var _drawer_title: Label
var _satisfaction_label: Label
var _gig_badge: Label
var _event_button: Button
var _brand: HBoxContainer
var _brand_sub: Label
var _nav_icons := {}
var _nav_labels := {}
var _modal_shade: ColorRect
var _goal_progress: Label

var _net: Label
var _money_label: Label
var _star_label: Label
var _star_bar: ProgressBar
var _star_box: PanelContainer
var _rep_label: Label
var _pop_label: Label
var _clock_label: Label
var _speed_buttons: Array = []
var _rail_buttons: Dictionary = {}
var _drawer: PanelContainer
var _pages: Dictionary = {}
var _hint: Label
var _hint_time := 3.0
var _head: PanelContainer
var _head_body: Label
var _head_time := 0.0
var _notice_box: VBoxContainer
var _drawer_tween: Tween
var _drawer_open := false
var _menu: PanelContainer
var _ask: PanelContainer
var _intro_warn: PanelContainer
var _intro_body: Label
var _news: PanelContainer
var _district_photo: TextureRect
var _news_title: Label
var _news_body: Label
var _news_queue: Array[Dictionary] = []

var _tab := ""
var _placement_card: PanelContainer
var _placement_title: Label
var _placement_body: Label
var _goal_action: Button
var picking_uid := -1
var picked: Array = []
var boss_picked: Array = []

const _TAB_NAME := {
	"build": "建造",
	"gig": "委托",
	"people": "居民",
	"threat": "威胁",
	"armory": "军火",
	"cyber": "义体",
	"research": "研究",
	"combos": "相性",
	"ach": "成就",
	"expand": "扩张",
	"business": "经营",
	"more": "更多",
}

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	theme = UIFont.build_theme()
	bank = preload("res://scripts/view/sprite_bank.gd").new()
	_build_top()
	_build_rail()
	_build_drawer()
	_build_inspect()
	_build_notices()
	_build_headline()
	_build_hint()
	_build_goal_card()
	_build_placement_card()
	_build_modal_shade()
	_build_pause_menu()
	_build_confirm()
	_build_intro_warning()
	_build_news()
	EventBus.money_changed.connect(_on_money)
	EventBus.notice.connect(_on_notice)
	EventBus.speed_changed.connect(_on_speed)
	EventBus.star_up.connect(_on_star)
	EventBus.board_changed.connect(_invalidate_pages)
	EventBus.boss_changed.connect(_on_threat_changed)
	EventBus.intro_boss.connect(_on_intro_boss)
	EventBus.news_paper.connect(_on_news_paper)
	EventBus.achievement_unlocked.connect(_on_achievement)
	EventBus.session_reset.connect(_reset_dialogs)
	_on_money(Game.money)
	_on_speed(Game.speed)
	_close_drawer(false)
	resized.connect(_layout_hud)
	call_deferred("_layout_hud")

var _refresh_left := 0.0

func _process(delta: float) -> void:
	_sync_modals()
	_tick_hint(delta)
	_tick_notices(delta)
	_tick_headline(delta)
	_tick_placement_card()
	_refresh_left -= delta
	if _refresh_left > 0.0:
		return
	_refresh_left = 0.1
	var net := Game.money - Game.opening_cash
	_net.text = ("今日净额 " if Game.day() >= Game.history_start_day else "读档后 ") + ("+" if net > 0 else ("-" if net < 0 else "")) + "€" + UIStyle.group(absi(net))
	_net.add_theme_color_override("font_color", UIStyle.DANGER if net < 0 else UIStyle.MONEY)
	_clock_label.text = "第%d天 %02d:00" % [
		Game.day(), Game.hour_of_day()]
	_pop_label.text = "居民 %d / %d" % [Game.residents.size(), Game.resident_cap()]
	_satisfaction_label.text = "满意度 %d%%" % floori(_avg_satisfaction())
	_gig_badge.text = str(Game.gig_board.size())
	_gig_badge.visible = not Game.gig_board.is_empty()
	_event_button.visible = not Game.boss.is_empty() or not Game.current_event().is_empty()
	_event_button.text = ("%s · %d 小时后袭击  →" % [Game.boss["name"], Game.hours_left(Game.boss["attack_in"])]) if not Game.boss.is_empty() else Game.event_text()
	_star_label.text = "★%d %s" % [Game.star, Game.star_title()]
	_rep_label.text = "声望 %s" % UIStyle.group(Game.rep)
	_star_bar.value = _star_ratio() * 100.0
	_star_box.tooltip_text = Game.next_goal()
	_paint_rail()
	if _drawer_open and _pages.has(_tab):
		_pages[_tab].refresh()
	_pages["inspect"].refresh()
	_tick_goal_card()
	_resize_goal()

func _input(event: InputEvent) -> void:
	_hint_time = 3.0
	if not visible or Game.at_menu:
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		if _ask.visible:
			_ask.hide()
			_sync_modals()
			get_viewport().set_input_as_handled()
			return
		if _menu.visible:
			_resume_play()
			get_viewport().set_input_as_handled()
			return
	if Game.has_modal_pause():
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		if _more.visible:
			_more.hide()
		elif _drawer_open:
			_close_drawer()
		else:
			return
		get_viewport().set_input_as_handled()
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if _more.visible and not _more.get_global_rect().has_point(event.position) and not _more_button.get_global_rect().has_point(event.position):
			_more.hide()

func building_texture(fid: String) -> Texture2D:
	if bank == null:
		return null
	return bank.building_tex(fid, 0)

func portrait(job_id: String) -> Texture2D:
	if bank == null:
		return null
	return bank.idles.get(job_id, null)

func on_build(fid: String) -> void:
	if view == null:
		return
	var was_selected: bool = view.build_mode == fid and view.moving_bid < 0
	view.cancel_placement()
	if not was_selected:
		view.build_mode = fid
		view.selected_bid = -1
		view.selected_rid = -1
		_close_drawer(true, true)
		EventBus.notice.emit("点格子，放下「%s」" % ConfigDB.get_facility(fid)["name"])

func on_rotate() -> void:
	if view == null:
		return
	if view.placement_fid() == "":
		EventBus.notice.emit("先选一栋建筑")
		return
	view.rotate_build()

func on_demolish_mode() -> void:
	if view == null:
		return
	var was_selected: bool = view.demolish
	view.cancel_placement()
	view.demolish = not was_selected
	if view.demolish:
		EventBus.notice.emit("拆除：点一栋房子，返还一半造价")

# 每轮选使全队战力最高的可用成员，达标后留人经营。
func recommend_team(key: String, need: int, threat := false) -> Array:
	var team := []
	for slot in Game.MAX_SQUAD:
		var best := -1
		var power := -1
		for r in Game.residents:
			if r.id in team or not Game.can_send(r.id):
				continue
			var candidate := Game.boss_team_power(team + [r.id]) if threat else Game.gig_team_power(team + [r.id], key)
			if candidate > power:
				best = r.id
				power = candidate
		if best < 0:
			break
		team.append(best)
		if power >= need:
			break
	return team

func start_pick(uid: int) -> void:
	picking_uid = uid
	picked.clear()
	_pages["gig"].invalidate()

func cancel_pick() -> void:
	picking_uid = -1
	picked.clear()
	_pages["gig"].invalidate()

func toggle_pick(rid: int) -> void:
	if picked.has(rid):
		picked.erase(rid)
	elif picked.size() < Game.MAX_SQUAD and Game.can_send(rid):
		picked.append(rid)
	_pages["gig"].invalidate()

func send_gig(uid: int) -> void:
	if Game.dispatch_gig(uid, picked):
		picking_uid = -1
		picked.clear()
		_pages["gig"].invalidate()
	else:
		EventBus.notice.emit("队伍里有人现在出不了门")

func toggle_boss_pick(rid: int) -> void:
	if boss_picked.has(rid):
		boss_picked.erase(rid)
	elif boss_picked.size() < Game.MAX_SQUAD and Game.can_send(rid):
		boss_picked.append(rid)
	_pages["threat"].invalidate()

func send_boss() -> void:
	if Game.dispatch_boss(boss_picked):
		boss_picked.clear()
		_pages["threat"].invalidate()
	else:
		EventBus.notice.emit("队伍里有人现在出不了门")

func on_resident(rid: int) -> void:
	if view == null:
		return
	view.focus_on(rid)

func on_upgrade() -> void:
	if view == null:
		return
	var bid := int(view.selected_bid)
	var cost := Game.upgrade_cost(bid)
	if cost < 0:
		return
	if not Game.upgrade(bid):
		EventBus.notice.emit("升级要 €%d" % cost)

func on_repair() -> void:
	if view == null:
		return
	if not Game.repair(int(view.selected_bid)):
		EventBus.notice.emit("修复要 €%d" % Game.REPAIR_COST)

func on_move() -> void:
	if view == null or Game.index_of_bid(int(view.selected_bid)) < 0:
		return
	var bid := int(view.selected_bid)
	_close_drawer()
	view.begin_move(bid)
	EventBus.notice.emit("免费搬迁：左键确认新位置 · R 旋转 · Esc 取消，原建筑保留到确认")

func on_inspect_demolish() -> void:
	if view == null:
		return
	var bid := int(view.selected_bid)
	var idx := Game.index_of_bid(bid)
	if idx < 0:
		return
	var nm := String(Game.buildings[idx]["name"])
	Game.remove_bid(bid)
	view.selected_bid = -1
	EventBus.notice.emit("已拆除「%s」，返还一半造价" % nm)

func on_hunt() -> void:
	if view == null:
		return
	if not Game.dispatch_boss([int(view.selected_rid)]):
		EventBus.notice.emit("这个人现在出不了门")

func _build_top() -> void:
	_top = PanelContainer.new()
	_top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_top.offset_bottom = 64
	_top.mouse_filter = Control.MOUSE_FILTER_STOP
	var box := UIStyle.panel_box(UIStyle.MUTED)
	box.set_corner_radius_all(0)
	box.content_margin_left = 18
	box.content_margin_right = 18
	box.content_margin_top = 7
	box.content_margin_bottom = 7
	_top.add_theme_stylebox_override("panel", box)
	add_child(_top)
	var row := UIStyle.hbox(16)
	_top.add_child(row)
	_brand = UIStyle.hbox(8)
	row.add_child(_brand)
	var mark = NavIcon.new()
	mark.kind = "brand"
	mark.ink = UIStyle.CYAN
	mark.custom_minimum_size = Vector2(32, 32)
	_brand.add_child(mark)
	var name := UIStyle.vbox(0)
	_brand.add_child(name)
	var title := UIStyle.label(20, UIStyle.INK)
	title.text = "霓虹街区"
	name.add_child(title)
	_brand_sub = UIStyle.label(9, UIStyle.MUTED)
	_brand_sub.text = "N E O N  D I S T R I C T"
	name.add_child(_brand_sub)
	row.add_child(VSeparator.new())
	_money_label = UIStyle.label(23, UIStyle.CYAN)
	_money_label.custom_minimum_size.x = 124
	_money_label.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_money_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var balance := UIStyle.vbox(0)
	balance.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(balance)
	balance.add_child(_money_label)
	_net = UIStyle.label(11, UIStyle.MONEY)
	_net.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	balance.add_child(_net)
	_star_box = PanelContainer.new()
	_star_box.mouse_filter = Control.MOUSE_FILTER_STOP
	row.add_child(_star_box)
	var star_col := UIStyle.vbox(1)
	_star_box.add_child(star_col)
	_star_label = UIStyle.label(14, UIStyle.GOLD)
	star_col.add_child(_star_label)
	var progress := UIStyle.hbox(6)
	star_col.add_child(progress)
	_star_bar = UIStyle.meter(100.0, UIStyle.GOLD)
	_star_bar.custom_minimum_size = Vector2(45, 3)
	_star_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	progress.add_child(_star_bar)
	_rep_label = UIStyle.label(10, UIStyle.MUTED)
	progress.add_child(_rep_label)
	row.add_child(VSeparator.new())
	_pop_label = UIStyle.label(13, UIStyle.INK)
	row.add_child(_pop_label)
	_satisfaction_label = UIStyle.label(13, UIStyle.GOLD)
	row.add_child(_satisfaction_label)
	var spacer := Control.new()
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)
	row.add_child(VSeparator.new())
	_clock_label = UIStyle.label(13, UIStyle.INK)
	row.add_child(_clock_label)
	var controls := UIStyle.hbox(5)
	row.add_child(controls)
	for i in 4:
		var button := UIStyle.make_button(["Ⅱ", "1×", "2×", "3×"][i], UIStyle.MUTED, Vector2(32, 30))
		button.pressed.connect(_on_speed_button.bind(i))
		controls.add_child(button)
		_speed_buttons.append(button)
	var settings := UIStyle.make_button("", UIStyle.MUTED, Vector2(32, 30))
	settings.tooltip_text = "菜单与设置"
	settings.pressed.connect(_toggle_menu)
	controls.add_child(settings)
	var gear = NavIcon.new()
	gear.kind = "settings"
	gear.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	gear.offset_left = 4
	gear.offset_top = 3
	gear.offset_right = -4
	gear.offset_bottom = -3
	settings.add_child(gear)
	_event_button = UIStyle.make_button("", UIStyle.GOLD, Vector2(0, 30))
	_event_button.anchor_left = 0.5
	_event_button.anchor_right = 0.5
	_event_button.offset_left = -145
	_event_button.offset_right = 145
	_event_button.offset_top = 76
	_event_button.offset_bottom = 106
	_event_button.clip_text = true
	_event_button.visible = false
	_event_button.pressed.connect(func() -> void:
		if not Game.boss.is_empty():
			_open_tab("threat")
		else:
			EventBus.notice.emit(Game.event_text())
	)
	add_child(_event_button)

func _build_rail() -> void:
	_dock = PanelContainer.new()
	_dock.anchor_left = 0.5
	_dock.anchor_right = 0.5
	_dock.anchor_top = 1.0
	_dock.anchor_bottom = 1.0
	_dock.offset_left = -330
	_dock.offset_right = 330
	_dock.offset_top = -94
	_dock.offset_bottom = -18
	_dock.mouse_filter = Control.MOUSE_FILTER_STOP
	var box := UIStyle.panel_box(UIStyle.MUTED)
	box.content_margin_top = 5
	box.content_margin_bottom = 5
	_dock.add_theme_stylebox_override("panel", box)
	add_child(_dock)
	var row := UIStyle.hbox(6)
	_dock.add_child(row)
	for id in ["build", "people", "gig", "research", "business", "more"]:
		var button := UIStyle.make_button("", UIStyle.INK, Vector2(94, 64))
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(_on_rail.bind(id))
		row.add_child(button)
		var col := UIStyle.vbox(3)
		col.alignment = BoxContainer.ALIGNMENT_CENTER
		col.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		button.add_child(col)
		var icon = NavIcon.new()
		icon.kind = id
		icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		col.add_child(icon)
		_nav_icons[id] = icon
		var name := UIStyle.label(13, UIStyle.INK)
		name.text = _TAB_NAME[id]
		name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col.add_child(name)
		_nav_labels[id] = name
		_rail_buttons[id] = button
		if id == "more":
			_more_button = button
		if id == "gig":
			_gig_badge = UIStyle.label(10, Color("172032"))
			_gig_badge.add_theme_stylebox_override("normal", UIStyle.chip_box(UIStyle.GOLD, 1.0))
			_gig_badge.position = Vector2(68, 1)
			button.add_child(_gig_badge)
	_more = PanelContainer.new()
	_more.anchor_left = 0.5
	_more.anchor_right = 0.5
	_more.anchor_top = 1.0
	_more.anchor_bottom = 1.0
	_more.offset_left = 68
	_more.offset_right = 298
	_more.offset_top = -416
	_more.offset_bottom = -106
	_more.add_theme_stylebox_override("panel", UIStyle.panel_box(UIStyle.MUTED))
	_more.mouse_filter = Control.MOUSE_FILTER_STOP
	_more.visible = false
	add_child(_more)
	var options := UIStyle.vbox(6)
	_more.add_child(options)
	for id in ["armory", "cyber", "combos", "ach", "expand", "threat"]:
		var button := UIStyle.make_button(_TAB_NAME[id] + "  →", UIStyle.INK, Vector2(0, 38))
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.pressed.connect(_open_tab.bind(id))
		options.add_child(button)
		_rail_buttons[id] = button

func _build_drawer() -> void:
	_drawer = PanelContainer.new()
	_drawer.anchor_top = 0.0
	_drawer.anchor_bottom = 1.0
	_drawer.offset_top = 78.0
	_drawer.offset_bottom = -108.0
	_drawer.offset_left = DRAWER_LEFT
	_drawer.offset_right = DRAWER_LEFT + DRAWER_WIDTH
	_drawer.clip_contents = true
	_drawer.mouse_filter = Control.MOUSE_FILTER_STOP
	_drawer.add_theme_stylebox_override("panel", UIStyle.panel_box(Color(0.45, 0.75, 1.0)))
	add_child(_drawer)
	var content := UIStyle.vbox(12)
	_drawer.add_child(content)
	var heading := UIStyle.hbox(8)
	content.add_child(heading)
	_drawer_title = UIStyle.label(18, UIStyle.INK)
	_drawer_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_child(_drawer_title)
	var close := UIStyle.make_button("×", UIStyle.MUTED, Vector2(28, 28))
	close.tooltip_text = "收起面板 · Esc"
	close.pressed.connect(_close_drawer)
	heading.add_child(close)
	content.add_child(HSeparator.new())
	var stack := MarginContainer.new()
	stack.clip_contents = true
	stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stack.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stack.mouse_filter = Control.MOUSE_FILTER_STOP
	content.add_child(stack)
	var scripts := {
		"build": preload("res://scripts/ui/panel_build.gd"),
		"gig": preload("res://scripts/ui/panel_gig.gd"),
		"people": preload("res://scripts/ui/panel_people.gd"),
		"threat": preload("res://scripts/ui/panel_threat.gd"),
		"armory": preload("res://scripts/ui/panel_armory.gd"),
		"cyber": preload("res://scripts/ui/panel_cyber.gd"),
		"research": preload("res://scripts/ui/panel_research.gd"),
		"combos": preload("res://scripts/ui/panel_combos.gd"),
		"ach": preload("res://scripts/ui/panel_achievements.gd"),
		"expand": preload("res://scripts/ui/panel_expand.gd"),
		"business": preload("res://scripts/ui/panel_business.gd"),
	}
	for id in scripts.keys():
		var page = scripts[id].new()
		page.host = self
		page.clip_contents = true
		page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		page.size_flags_vertical = Control.SIZE_EXPAND_FILL
		page.visible = false
		stack.add_child(page)
		_pages[id] = page

func _build_inspect() -> void:
	var page = preload("res://scripts/ui/panel_inspect.gd").new()
	page.host = self
	page.anchor_left = 1.0
	page.anchor_right = 1.0
	page.anchor_top = 0.0
	page.anchor_bottom = 1.0
	page.offset_left = -330.0
	page.offset_right = -12.0
	page.offset_top = 78.0
	page.offset_bottom = -108.0
	page.clip_contents = true
	page.visible = false
	add_child(page)
	_pages["inspect"] = page

func _build_notices() -> void:
	_notice_box = VBoxContainer.new()
	_notice_box.alignment = BoxContainer.ALIGNMENT_END
	_notice_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_notice_box.anchor_top = 1.0
	_notice_box.anchor_bottom = 1.0
	_notice_box.offset_left = 18
	_notice_box.offset_right = 314
	_notice_box.offset_top = -170
	_notice_box.offset_bottom = -110
	add_child(_notice_box)

func _build_headline() -> void:
	_head = PanelContainer.new()
	_head.anchor_left = 0.5
	_head.anchor_right = 0.5
	_head.anchor_top = 0.5
	_head.anchor_bottom = 0.5
	_head.offset_left = -220.0
	_head.offset_right = 220.0
	_head.offset_top = -70.0
	_head.offset_bottom = 50.0
	_head.add_theme_stylebox_override("panel", UIStyle.news_box())
	_head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_head.visible = false
	add_child(_head)
	var col := UIStyle.vbox(6)
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	_head.add_child(col)
	var title := UIStyle.label(13, UIStyle.GOLD)
	title.text = "号外"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(title)
	_head_body = UIStyle.label(20, Color(0.95, 0.95, 1.0))
	_head_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(_head_body)

var _fold: Button
var _goal_body: VBoxContainer
var _goal_card: PanelContainer
var _goal_title: Label
var _goal_text: Label
var _goal_hint: Label
var _goal_bar: ProgressBar

## 新手引导目标卡（阶段 B）：显示当前目标与提示，全部完成后变灰收起。
func _build_goal_card() -> void:
	_goal_card = PanelContainer.new()
	_goal_card.anchor_left = 0.0
	_goal_card.anchor_right = 0.0
	_goal_card.anchor_top = 0.0
	_goal_card.offset_left = 18.0
	_goal_card.offset_top = 78.0
	_goal_card.offset_right = 306.0
	_goal_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_goal_card.add_theme_stylebox_override("panel", UIStyle.panel_box(UIStyle.MUTED))
	add_child(_goal_card)
	var col := UIStyle.vbox(8)
	_goal_card.add_child(col)
	_goal_title = UIStyle.label(11, UIStyle.GOLD)
	var heading := UIStyle.hbox(6)
	col.add_child(heading)
	_goal_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_child(_goal_title)
	_fold = UIStyle.make_button("收起", UIStyle.MUTED, Vector2(52, 24))
	heading.add_child(_fold)
	_goal_body = UIStyle.vbox(7)
	col.add_child(_goal_body)
	col = _goal_body
	_fold.pressed.connect(func() -> void:
		_goal_body.visible = not _goal_body.visible
		_fold.text = "收起" if _goal_body.visible else "展开"
		_resize_goal()
	)
	_goal_text = UIStyle.label(14, UIStyle.INK)
	_goal_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(_goal_text)
	_goal_hint = UIStyle.label(11, UIStyle.MUTED)
	_goal_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_goal_hint.max_lines_visible = 2
	col.add_child(_goal_hint)
	_goal_bar = UIStyle.meter(float(maxi(1, ConfigDB.tutorial_steps.size())), UIStyle.GOLD)
	_goal_bar.custom_minimum_size = Vector2(0, 6)
	var progress := UIStyle.hbox(8)
	col.add_child(progress)
	progress.add_child(_goal_bar)
	_goal_progress = UIStyle.label(12, UIStyle.MUTED)
	progress.add_child(_goal_progress)
	_goal_action = UIStyle.make_button("查看目标", UIStyle.GOLD, Vector2(0, 28))
	_goal_action.pressed.connect(_focus_goal)
	col.add_child(_goal_action)

func _resize_goal() -> void:
	_goal_card.size = Vector2(288, 0)

func _focus_goal() -> void:
	var goal: Dictionary = Game.current_goal()
	if goal.is_empty():
		return
	if String(goal["id"]) == "move1":
		for b in Game.buildings:
			if String(b["fid"]) == "neon_bar":
				view.selected_bid = int(b["bid"])
				on_move()
				return
	_open_tab(String(goal.get("tab", "build")))
	var fid := String(goal.get("facility", ""))
	if fid != "" and view.build_mode != fid:
		on_build(fid)

func _build_placement_card() -> void:
	_placement_card = PanelContainer.new()
	_placement_card.anchor_top = 1.0
	_placement_card.anchor_bottom = 1.0
	_placement_card.anchor_right = 0.0
	_placement_card.offset_left = 18.0
	_placement_card.offset_right = 460.0
	_placement_card.offset_top = -300.0
	_placement_card.offset_bottom = -108.0
	_placement_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_placement_card.add_theme_stylebox_override("panel", UIStyle.panel_box(UIStyle.GOLD))
	_placement_card.visible = false
	add_child(_placement_card)
	var col := UIStyle.vbox(5)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_placement_card.add_child(col)
	_placement_title = UIStyle.label(15, UIStyle.GOLD)
	_placement_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(_placement_title)
	_placement_body = UIStyle.label(12, UIStyle.INK)
	_placement_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(_placement_body)

func _tick_placement_card() -> void:
	var active: bool = view != null and not Game.at_menu and view.placement_fid() != "" and not Game.has_modal_pause()
	_placement_card.visible = active
	_notice_box.visible = not active
	if not active:
		return
	var preview: Dictionary = view.placement_preview
	var moving: bool = view.moving_bid >= 0
	var facility: Dictionary = ConfigDB.get_facility(view.placement_fid())
	_placement_title.text = ("免费搬迁 · " if moving else "放置预览 · ") + String(facility.get("name", ""))
	if preview.is_empty():
		_placement_body.text = "把鼠标移到街区查看位置 · 左键确认 · R 旋转 · Esc 取消"
		return
	if not bool(preview["valid"]):
		_placement_body.text = String(preview["reason"]) + ("\n红色位置不可放置，原建筑保持不变 · Esc 取消" if moving else "\n换个绿色位置，确认后才扣费 · Esc 取消")
		return
	var lines := PackedStringArray()
	if moving:
		lines.append("预计单次消费 €%d → €%d · 保留等级与记录" % [preview["before_income"], preview["income"]])
	else:
		lines.append("造价 €%d · 预计单次消费 €%d" % [Game.facility_cost(facility), preview["income"]])
	for combo in preview["combos"]:
		if float(combo["mult"]) > 1.0:
			lines.append("✓ %s · %d 栋连通 · 收入 ×%.2f" % [combo["name"], combo["count"], combo["mult"]])
		else:
			lines.append("✓ %s · %s" % [combo["name"], combo["desc"]])
	if not preview["lost"].is_empty():
		lines.append("⚠ 原布局将失效：" + "、".join(PackedStringArray(preview["lost"])))
	if preview["combos"].is_empty() and not preview["hints"].is_empty():
		lines.append(String(preview["hints"][0]))
	lines.append("金色轮廓为相性成员 · 同一建筑取最高倍率 · 左键确认 / Esc 取消")
	_placement_body.text = "\n".join(lines)

func _tick_goal_card() -> void:
	if _goal_card == null:
		return
	if Game.at_menu:
		_goal_card.visible = false
		return
	_goal_card.visible = not _drawer_open and (view == null or view.placement_fid().is_empty())
	var goal: Dictionary = Game.current_goal()
	var prog: Vector2i = Game.goal_progress()
	_goal_bar.max_value = float(maxi(1, prog.y))
	_goal_bar.value = float(prog.x)
	_goal_progress.text = "%d / %d" % [prog.x, prog.y]
	if goal.is_empty():
		_goal_action.visible = false
		var req := Game._next_star_req()
		_goal_title.text = "下一目标 · %d 星" % (Game.star + 1) if not req.is_empty() else "最高星级 · 自由经营"
		_goal_text.text = "\n".join(Game.star_progress().remaining) if not req.is_empty() else Game.star_title()
		_goal_hint.text = ["", "相性需四向贴边，委托需成功。", "同主题建筑贴边，威胁离开即算处理。", "仅统计顾客消费，委托可培养居民。", "地标可选创伤小队总部或来生俱乐部。", "继续经营，发现更多建筑相性。"][Game.star]
		_goal_card.tooltip_text = Game.next_goal()
		_goal_bar.max_value = 100
		_goal_bar.value = _star_ratio() * 100
		_goal_progress.text = "%d%%" % int(_goal_bar.value)
		return
	_goal_title.text = "当前目标 %d/%d" % [prog.x + 1, prog.y]
	_goal_action.visible = true
	_goal_action.text = String(goal.get("action", "查看目标"))
	_goal_text.text = String(goal.get("text", ""))
	_goal_hint.text = String(goal.get("hint", ""))
	_goal_card.tooltip_text = _goal_hint.text
	var target := float(goal.get("n", 1))
	var current := minf(target, Game._goal_value(String(goal.get("check", ""))))
	_goal_bar.max_value = target
	_goal_bar.value = current
	_goal_progress.text = "%d / %d" % [int(current), int(target)]

func _build_hint() -> void:
	_hint = UIStyle.label(12, Color(0.7, 0.76, 0.9, 0.9))
	_hint.text = "左键选择 · 右键拖动 · 滚轮缩放 · 空格暂停"
	_hint.anchor_left = 0.0
	_hint.anchor_right = 1.0
	_hint.anchor_top = 1.0
	_hint.anchor_bottom = 1.0
	_hint.offset_left = 18.0
	_hint.offset_right = -18.0
	_hint.offset_top = -16.0
	_hint.offset_bottom = 0.0
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_hint.add_theme_font_size_override("font_size", 10)
	add_child(_hint)

func _cancel_build_modes() -> void:
	if view == null:
		return
	if view.build_mode == "" and view.moving_bid < 0 and not view.demolish and not view.road_mode and not view.clear_mode:
		return
	view.cancel_placement()
	EventBus.notice.emit("已取消建造")

func on_road_mode() -> void:
	if view == null:
		return
	var was_selected: bool = view.road_mode
	view.cancel_placement()
	view.road_mode = not was_selected
	if view.road_mode:
		EventBus.notice.emit("铺路：点可走的格子，€%d/格" % Game.ROAD_COST)

func on_clear_mode() -> void:
	if view == null:
		return
	var was_selected: bool = view.clear_mode
	view.cancel_placement()
	view.clear_mode = not was_selected
	if view.clear_mode:
		EventBus.notice.emit("清废墟：点暗红色的格子，€%d/格" % Game.RUIN_CLEAR_COST)

func _open_tab(id: String, animate: bool = true) -> void:
	_head.hide()
	if not _pages.has(id) or id == "inspect":
		return
	_more.hide()
	_drawer_title.text = _TAB_NAME.get(id, id)
	if id != "build":
		_cancel_build_modes()
	if id != "gig":
		picking_uid = -1
		picked.clear()
	if id != "threat":
		boss_picked.clear()
	_tab = id
	for k in ["build", "gig", "people", "threat", "armory", "cyber", "research", "combos", "ach", "expand", "business"]:
		_pages[k].visible = k == id
	if _pages.has(id):
		_pages[id].invalidate()
	_slide_drawer(true, animate)
	EventBus.music_context_changed.emit(id)

func _close_drawer(animate: bool = true, keep_tool: bool = false) -> void:
	if not keep_tool:
		_cancel_build_modes()
	_tab = ""
	for k in ["build", "gig", "people", "threat", "armory", "cyber", "research", "combos", "ach", "expand", "business"]:
		_pages[k].visible = false
	_slide_drawer(false, animate)
	EventBus.music_context_changed.emit("")

func _on_rail(id: String) -> void:
	if id == "more":
		_more.visible = not _more.visible
		_paint_rail()
		return
	if _tab == id and _drawer_open:
		_close_drawer()
	else:
		_open_tab(id)

func _slide_drawer(open: bool, animate: bool) -> void:
	_drawer_open = open
	_notice_box.offset_left = DRAWER_LEFT + DRAWER_WIDTH + 16 if open else 18
	_notice_box.offset_right = _notice_box.offset_left + 296
	_tick_goal_card()
	if _drawer_tween != null and _drawer_tween.is_valid():
		_drawer_tween.kill()
	var x := DRAWER_LEFT if open else -DRAWER_WIDTH
	if not animate:
		_drawer.offset_left = x
		_drawer.offset_right = x + DRAWER_WIDTH
		_drawer.visible = open
		_drawer.mouse_filter = Control.MOUSE_FILTER_STOP if open else Control.MOUSE_FILTER_IGNORE
		return
	_drawer.visible = true
	_drawer.mouse_filter = Control.MOUSE_FILTER_STOP
	_drawer_tween = create_tween()
	_drawer_tween.tween_property(_drawer, "offset_left", x, 0.18).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_drawer_tween.parallel().tween_property(_drawer, "offset_right", x + DRAWER_WIDTH, 0.18)
	if not open:
		_drawer_tween.finished.connect(func() -> void:
			if not _drawer_open:
				_drawer.visible = false
				_drawer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		)

func _paint_rail() -> void:
	for id in _rail_buttons.keys():
		var b: Button = _rail_buttons[id]
		var on: bool = (_drawer_open and _tab == String(id)) or (id == "more" and _more.visible)
		if id == "more" and _drawer_open and _tab in ["armory", "cyber", "combos", "ach", "expand", "threat"]:
			on = true
		if id == "build" and view != null and not view.placement_fid().is_empty():
			on = true
		if _nav_icons.has(id):
			_nav_icons[id].ink = UIStyle.GOLD if on else UIStyle.MUTED
		var accent := UIStyle.GOLD if on else UIStyle.MUTED
		if _nav_labels.has(id):
			_nav_labels[id].add_theme_color_override("font_color", UIStyle.GOLD if on else UIStyle.INK)
		b.add_theme_stylebox_override("normal", UIStyle.button_box(accent, on))
		b.add_theme_stylebox_override("hover", UIStyle.button_box(accent, true))
		b.add_theme_stylebox_override("pressed", UIStyle.button_box(accent, true))

func _star_ratio() -> float:
	return Game.star_progress().ratio

func _avg_satisfaction() -> float:
	if Game.residents.is_empty():
		return 0.0
	var s := 0.0
	for r in Game.residents:
		s += r.satisfaction()
	return s / float(Game.residents.size())

func _on_money(amount: int) -> void:
	_money_label.text = "€%s" % UIStyle.group(amount)
	_money_label.tooltip_text = _money_label.text

func _build_pause_menu() -> void:
	_menu = PanelContainer.new()
	_menu.anchor_left = 0.5
	_menu.anchor_right = 0.5
	_menu.anchor_top = 0.5
	_menu.anchor_bottom = 0.5
	_menu.offset_left = -140.0
	_menu.offset_right = 140.0
	_menu.offset_top = -150.0
	_menu.offset_bottom = 150.0
	_menu.mouse_filter = Control.MOUSE_FILTER_STOP
	_menu.add_theme_stylebox_override("panel", UIStyle.panel_box(Color(0.45, 0.85, 1.0)))
	_menu.visible = false
	add_child(_menu)
	var col := UIStyle.vbox(10)
	_menu.add_child(col)
	var title := UIStyle.label(16, UIStyle.INK)
	title.text = "街区菜单"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(title)
	var resume := UIStyle.make_button("继续", UIStyle.MONEY, Vector2(220, 36))
	resume.pressed.connect(_resume_play)
	col.add_child(resume)
	var save := UIStyle.make_button("存档", UIStyle.GOLD, Vector2(220, 36))
	save.pressed.connect(func() -> void: Game.save_slot())
	col.add_child(save)
	var settings := UIStyle.make_button("声音与显示设置", UIStyle.INK, Vector2(220, 36))
	settings.pressed.connect(func() -> void:
		_menu.hide()
		Game.resume_from("menu")
		EventBus.settings_requested.emit()
	)
	col.add_child(settings)
	var fresh := UIStyle.make_button("新游戏", UIStyle.DANGER, Vector2(220, 36))
	fresh.pressed.connect(_start_new_game)
	col.add_child(fresh)
	var back := UIStyle.make_button("返回主菜单", Color(0.75, 0.82, 1.0), Vector2(220, 36))
	back.pressed.connect(func() -> void:
		_menu.hide()
		Game.resume_from("menu")
		EventBus.return_to_menu.emit()
	)
	col.add_child(back)

func _build_confirm() -> void:
	_ask = PanelContainer.new()
	_ask.anchor_left = 0.5
	_ask.anchor_right = 0.5
	_ask.anchor_top = 0.5
	_ask.anchor_bottom = 0.5
	_ask.offset_left = -180.0
	_ask.offset_right = 180.0
	_ask.offset_top = -110.0
	_ask.offset_bottom = 110.0
	_ask.mouse_filter = Control.MOUSE_FILTER_STOP
	_ask.add_theme_stylebox_override("panel", UIStyle.panel_box(UIStyle.GOLD))
	_ask.visible = false
	add_child(_ask)
	var col := UIStyle.vbox(10)
	_ask.add_child(col)
	var title := UIStyle.label(16, UIStyle.GOLD)
	title.text = "覆盖存档？"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(title)
	var body := UIStyle.label(13, UIStyle.INK)
	body.text = "新游戏会覆盖当前存档。上一份会留在 slot1.json.bak。"
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.custom_minimum_size = Vector2(300, 0)
	col.add_child(body)
	var yes := UIStyle.make_button("确认新游戏", UIStyle.DANGER, Vector2(300, 36))
	yes.pressed.connect(_confirm_new_game)
	col.add_child(yes)
	var no := UIStyle.make_button("取消", UIStyle.INK, Vector2(300, 36))
	no.pressed.connect(func() -> void: _ask.visible = false)
	col.add_child(no)

func _build_intro_warning() -> void:
	_intro_warn = PanelContainer.new()
	_intro_warn.anchor_left = 0.5
	_intro_warn.anchor_right = 0.5
	_intro_warn.anchor_top = 0.5
	_intro_warn.anchor_bottom = 0.5
	_intro_warn.offset_left = -210.0
	_intro_warn.offset_right = 210.0
	_intro_warn.offset_top = -120.0
	_intro_warn.offset_bottom = 120.0
	_intro_warn.mouse_filter = Control.MOUSE_FILTER_STOP
	_intro_warn.add_theme_stylebox_override("panel", UIStyle.panel_box(UIStyle.DANGER))
	_intro_warn.visible = false
	add_child(_intro_warn)
	var col := UIStyle.vbox(10)
	_intro_warn.add_child(col)
	var title := UIStyle.label(16, UIStyle.DANGER)
	title.text = "教学威胁"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(title)
	_intro_body = UIStyle.label(14, UIStyle.INK)
	_intro_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_intro_body.custom_minimum_size = Vector2(360, 0)
	col.add_child(_intro_body)
	var go := UIStyle.make_button("去威胁栏", UIStyle.DANGER, Vector2(360, 36))
	go.pressed.connect(_dismiss_intro)
	col.add_child(go)

func _on_intro_boss(boss_name: String, hours: int, power: int) -> void:
	_defer_visible_news()
	_intro_body.text = "「%s」闯进街区，战力 %d。\n%d 小时后才会动手。未拦截会让一家店停业 4 小时，随后威胁离开。\n时间已暂停。" % [boss_name, power, hours]
	_intro_warn.visible = true
	_sync_modals()
	if _menu != null:
		_menu.visible = false

func _dismiss_intro() -> void:
	Game.intro_warning = false
	_intro_warn.visible = false
	_open_tab("threat")
	_show_next_news()
	Game.resume_from("intro")

## 报纸（阶段 12）：升星/首次相性/首次讨伐某类 Boss 时弹出并暂停。
func _build_news() -> void:
	_news = PanelContainer.new()
	_news.anchor_left = 0.5
	_news.anchor_right = 0.5
	_news.anchor_top = 0.5
	_news.anchor_bottom = 0.5
	_news.offset_left = -240.0
	_news.offset_right = 240.0
	_news.offset_top = -120.0
	_news.offset_bottom = 120.0
	_news.mouse_filter = Control.MOUSE_FILTER_STOP
	_news.add_theme_stylebox_override("panel", UIStyle.panel_box(UIStyle.GOLD))
	_news.visible = false
	add_child(_news)
	var col := UIStyle.vbox(10)
	_news.add_child(col)
	_news_title = UIStyle.label(18, UIStyle.GOLD)
	_news_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(_news_title)
	_district_photo = TextureRect.new()
	_district_photo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_district_photo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_district_photo.custom_minimum_size = Vector2(400, 206)
	_district_photo.hide()
	col.add_child(_district_photo)
	_news_body = UIStyle.label(13, UIStyle.INK)
	_news_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_news_body.custom_minimum_size = Vector2(400, 0)
	_news_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(_news_body)
	var go := UIStyle.make_button("继续", UIStyle.MONEY, Vector2(400, 36))
	go.pressed.connect(_dismiss_news)
	col.add_child(go)

func _on_news_paper(title: String, body: String) -> void:
	if _news == null:
		return
	_news_queue.append({"title": title, "body": body})
	Game.pause_for("news")
	_show_next_news()

func _show_next_news() -> void:
	if _news.visible or _news_queue.is_empty() or _intro_warn.visible:
		return
	var item: Dictionary = _news_queue.pop_front()
	_news_title.text = String(item["title"])
	_news_body.text = String(item["body"])
	_district_photo.hide()
	_news.offset_top = -120
	_news.offset_bottom = 120
	if _news_title.text == "传奇街区落成":
		_news.offset_top = -185
		_news.offset_bottom = 185
		if DisplayServer.get_name() != "headless":
			_capture_district()
	_news.visible = true
	_sync_modals()
	if _menu != null:
		_menu.visible = false

func _capture_district() -> void:
	hide()
	await RenderingServer.frame_post_draw
	show()
	if _news.visible and _news_title.text == "传奇街区落成":
		var photo := get_viewport().get_texture().get_image()
		if photo != null:
			_district_photo.texture = ImageTexture.create_from_image(photo)
			_district_photo.show()

func _dismiss_news() -> void:
	if _news != null:
		_news.visible = false
		_district_photo.texture = null
	_show_next_news()
	if _news_queue.is_empty() and not _news.visible:
		Game.resume_from("news")

func _reset_dialogs() -> void:
	_goal_body.show()
	_fold.text = "收起"
	_pages["people"].reset_filter()
	_pages["build"]._filter = "all"
	_pages["build"].invalidate()
	_news_queue.clear()
	_more.hide()
	_close_drawer(false)
	EventBus.music_context_changed.emit(_tab)
	for panel in [_news, _intro_warn, _ask, _menu]:
		if panel != null:
			panel.visible = false

func _defer_visible_news() -> void:
	if _news.visible:
		_news_queue.push_front({"title": _news_title.text, "body": _news_body.text})
		_news.visible = false

## 暂停菜单。
func _resume_play() -> void:
	_menu.hide()
	Game.resume_from("menu")
	_sync_modals()

func _start_new_game() -> void:
	if Game.has_save() or Game.session_started:
		_ask.visible = true
		return
	_confirm_new_game()

func _confirm_new_game() -> void:
	_ask.visible = false
	if view != null:
		view.build_mode = ""
		view.demolish = false
		view.road_mode = false
		view.clear_mode = false
		view.selected_bid = -1
		view.selected_rid = -1
	Game.new_game()
	Game.set_speed(1)
	_invalidate_pages()

func _on_speed(s: int) -> void:
	for i in _speed_buttons.size():
		var b: Button = _speed_buttons[i]
		b.disabled = Game.has_modal_pause()
		var on: bool = i == s
		var accent := UIStyle.GOLD if on else Color(0.55, 0.88, 1.0)
		b.add_theme_color_override("font_color", accent)
		b.add_theme_stylebox_override("normal", UIStyle.button_box(accent, on))
		b.add_theme_stylebox_override("hover", UIStyle.button_box(accent, true))
		b.add_theme_stylebox_override("pressed", UIStyle.button_box(accent, true))
	if _menu != null and s > 0:
		_menu.hide()

func _on_speed_button(s: int) -> void:
	Game.set_speed(s)

func _on_notice(text: String) -> void:
	var p := PanelContainer.new()
	p.mouse_filter = Control.MOUSE_FILTER_STOP
	p.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed:
			p.set_meta("t", 0.0)
	)
	p.add_theme_stylebox_override("panel", UIStyle.toast_box())
	p.set_meta("t", 2.5)
	var l := UIStyle.label(13, Color(1.0, 0.94, 0.8))
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.max_lines_visible = 2
	l.custom_minimum_size = Vector2(250, 0)
	p.add_child(l)
	_notice_box.add_child(p)
	_notice_box.move_child(p, 0)
	while _notice_box.get_child_count() > 1:
		var last := _notice_box.get_child(_notice_box.get_child_count() - 1)
		_notice_box.remove_child(last)
		last.queue_free()

func _tick_notices(delta: float) -> void:
	for i in range(_notice_box.get_child_count() - 1, -1, -1):
		var p := _notice_box.get_child(i)
		var t := float(p.get_meta("t")) - delta
		p.set_meta("t", t)
		p.modulate.a = clampf(t / 0.35, 0.0, 1.0)
		if t <= 0.0:
			p.queue_free()

func _tick_hint(delta: float) -> void:
	if view != null:
		if view.moving_bid >= 0:
			_hint.text = "左键确认搬迁 · R 旋转 · Esc 取消"
		elif view.build_mode != "":
			_hint.text = "左键建造 · R 旋转 · Esc 取消"
		elif view.road_mode or view.clear_mode or view.demolish:
			_hint.text = ("左键铺路" if view.road_mode else ("左键清理废墟" if view.clear_mode else "左键选择拆除目标")) + " · Esc 取消"
		else:
			_hint.text = "左键选择 · 右键拖动 · 滚轮缩放 · 空格暂停"
		if view.moving_bid >= 0 or view.build_mode != "" or view.road_mode or view.clear_mode or view.demolish:
			_hint_time = 3.0
	if _hint_time > 0.0:
		_hint_time -= delta
	_hint.modulate.a = clampf(_hint_time / 0.4, 0.0, 1.0)

func _tick_headline(delta: float) -> void:
	if _head_time <= 0.0:
		return
	_head_time -= delta
	_head.modulate.a = clampf(_head_time / 0.4, 0.0, 1.0)
	if _head_time <= 0.0:
		_head.visible = false

func _on_star(star: int, title: String) -> void:
	_head_body.text = "%d 星\n%s" % [star, title]
	_head.visible = true
	_head_time = 3.4
	_head.modulate.a = 1.0
	_head.scale = Vector2(0.92, 0.92)

## 成就解锁：复用头条条插播一条金色提示（阶段 C）。
func _on_achievement(_id: String, title: String, desc: String, money: int, rep: int) -> void:
	var extra := PackedStringArray()
	if money > 0:
		extra.append("€%s" % UIStyle.group(money))
	if rep > 0:
		extra.append("声望 +%d" % rep)
	_head_body.text = "🏆 %s\n%s%s" % [title, desc, ("  ·  " + " / ".join(extra)) if extra.size() > 0 else ""]
	_head.visible = true
	_head_time = 3.0
	_head.modulate.a = 1.0
	_head.scale = Vector2(0.92, 0.92)
	var tw := create_tween()
	tw.tween_property(_head, "scale", Vector2.ONE, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	if _pages.has("build"):
		_pages["build"].invalidate()

func _on_threat_changed() -> void:
	boss_picked.clear()
	_invalidate_pages()

func _invalidate_pages() -> void:
	for id in ["gig", "threat", "people", "build", "armory", "cyber", "research", "combos", "ach", "expand", "business"]:
		if _pages.has(id):
			_pages[id].invalidate()

func _layout_hud() -> void:
	if _dock == null:
		return
	_brand_sub.visible = size.x >= 1200
	_brand.visible = size.x >= 1100
	_satisfaction_label.visible = size.x >= 1030
	if _drawer_tween != null and _drawer_tween.is_valid():
		_drawer_tween.kill()
	var x := DRAWER_LEFT if _drawer_open else -DRAWER_WIDTH
	_drawer.offset_left = x
	_drawer.offset_right = x + DRAWER_WIDTH
	_drawer.visible = _drawer_open
	_drawer.mouse_filter = Control.MOUSE_FILTER_STOP if _drawer_open else Control.MOUSE_FILTER_IGNORE

func _toggle_menu() -> void:
	if _menu.visible:
		_resume_play()
		return
	if Game.has_modal_pause():
		return
	_more.hide()
	Game.pause_for("menu")
	_menu.show()
	_sync_modals()

func focus_building(bid: int) -> void:
	var index := Game.index_of_bid(bid)
	if index >= 0 and view != null and view.camera != null:
		var building: Dictionary = Game.buildings[index]
		view.focus_left = 0.0
		view.camera.position = view.iso(Vector2(building["gx"], building["gy"])) + Vector2(150, 0)

func rotate_selected() -> void:
	if view != null and Game.rotate_building(int(view.selected_bid)):
		_pages["inspect"].invalidate()

func show_map() -> void:
	_close_drawer()
	_more.hide()

func _build_modal_shade() -> void:
	_modal_shade = ColorRect.new()
	_modal_shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_modal_shade.color = Color(0.015, 0.02, 0.04, 0.65)
	_modal_shade.mouse_filter = Control.MOUSE_FILTER_STOP
	_modal_shade.hide()
	add_child(_modal_shade)

func _sync_modals() -> void:
	if _modal_shade != null:
		_modal_shade.visible = (_menu != null and _menu.visible) or (_news != null and _news.visible) or (_intro_warn != null and _intro_warn.visible) or (_ask != null and _ask.visible)
