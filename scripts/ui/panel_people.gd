extends Control
## 居民列表：立绘、职业、三项需求和状态筛选。

const UIStyle := preload("res://scripts/ui/ui_style.gd")

var host
var _sig := ""
var _all: Button
var _filter := "全部"
var _empty: Label
var _grid: GridContainer

func _ready() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	var root := UIStyle.vbox(8)
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(root)
	var filters := UIStyle.hbox(5)
	root.add_child(filters)
	var group := ButtonGroup.new()
	for title in ["全部", "可派遣", "外出", "受伤", "需照顾"]:
		var button := UIStyle.make_button(title, UIStyle.CYAN, Vector2(0, 30))
		if title == "全部":
			_all = button
		button.toggle_mode = true
		button.button_group = group
		button.button_pressed = title == _filter
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(func() -> void:
			_filter = title
			refresh()
		)
		filters.add_child(button)
	_empty = UIStyle.label(13, UIStyle.MUTED)
	_empty.text = "暂无符合条件的居民"
	root.add_child(_empty)
	var sc := UIStyle.fill_scroll()
	root.add_child(sc)
	_grid = GridContainer.new()
	_grid.columns = 2
	_grid.add_theme_constant_override("h_separation", 8)
	_grid.add_theme_constant_override("v_separation", 8)
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(_grid)

func reset_filter() -> void:
	_filter = "全部"
	_all.button_pressed = true

func invalidate() -> void:
	_sig = ""

var _cards := {}

func refresh() -> void:
	var alive := {}
	var shown := 0
	for r in Game.residents:
		alive[int(r.id)] = true
		if not _cards.has(int(r.id)):
			_grid.add_child(_card(r))
		var refs: Dictionary = _cards[int(r.id)]
		var care: bool = float(r.needs.hunger) < 35 or float(r.needs.fun) < 35 or float(r.needs.health) < 35 or r.unhappy_days > 0
		var visible_card: bool = _filter == "全部" or (_filter == "可派遣" and Game.can_send(r.id)) or (_filter == "外出" and r.state == Resident.State.AWAY) or (_filter == "受伤" and r.injured(Game.tick)) or (_filter == "需照顾" and care)
		refs.card.visible = visible_card
		shown += int(visible_card)
		var selected: bool = host.view != null and int(host.view.selected_rid) == int(r.id)
		var style_key := "%s:%s" % [selected, r.color]
		if refs.get("style", "") != style_key:
			refs["card"].add_theme_stylebox_override("panel", UIStyle.card_box(r.color, selected))
			refs["style"] = style_key
		refs["name"].text = String(r.rname)
		refs["sub"].text = "%s Lv%d" % [r.job_name, int(r.level)]
		if refs["job"] != String(r.job_id):
			var old: Control = refs["portrait"]
			var parent: Node = old.get_parent()
			parent.remove_child(old)
			old.queue_free()
			refs["portrait"] = UIStyle.portrait(host.portrait(String(r.job_id)), r.color, 40.0)
			parent.add_child(refs["portrait"])
			refs["job"] = String(r.job_id)
		refs["status"].text = r.status_text(Game.tick)
		refs["warning"].visible = r.unhappy_days > 0
		refs["warning"].text = "不满 %d/3" % int(r.unhappy_days) if r.unhappy_days > 0 else ""
		var i := 0
		for k in ["hunger", "fun", "health"]:
			var value := clampi(roundi(r.needs[k]), 0, 100)
			refs["dots"][i].text = "%s%d" % [["食", "乐", "医"][i], value]
			refs["dots"][i].add_theme_color_override("font_color", UIStyle.need_color(value))
			i += 1
	_empty.visible = shown == 0
	for rid in _cards.keys():
		if not alive.has(rid):
			var card: Control = _cards[rid]["card"]
			_grid.remove_child(card)
			card.queue_free()
			_cards.erase(rid)

func _card(r) -> PanelContainer:
	var rid := int(r.id)
	var on: bool = host.view != null and int(host.view.selected_rid) == rid
	var accent: Color = r.color
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(156, 64)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_theme_stylebox_override("panel", UIStyle.card_box(accent, on))
	card.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			host.on_resident(rid)
	)
	var row := UIStyle.hbox(8)
	card.add_child(row)
	var pad := MarginContainer.new()
	pad.add_theme_constant_override("margin_left", 6)
	pad.add_theme_constant_override("margin_top", 6)
	pad.add_theme_constant_override("margin_bottom", 6)
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(pad)
	var portrait := UIStyle.portrait(host.portrait(String(r.job_id)), accent, 40.0)
	pad.add_child(portrait)
	var col := UIStyle.vbox(2)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(col)
	var name := UIStyle.label(13, UIStyle.INK)
	name.text = String(r.rname)
	name.clip_text = true
	col.add_child(name)
	var sub := UIStyle.label(11, UIStyle.MUTED)
	sub.text = "%s Lv%d" % [r.job_name, int(r.level)]
	col.add_child(sub)
	var status := UIStyle.label(10, Color(0.7, 0.85, 1.0))
	col.add_child(status)
	var dots := UIStyle.hbox(6)
	col.add_child(dots)
	var warning := UIStyle.label(10, UIStyle.DANGER)
	col.add_child(warning)
	var indicators: Array = []
	for k in ["hunger", "fun", "health"]:
		var dot := UIStyle.label(11, UIStyle.INK)
		dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		dots.add_child(dot)
		indicators.append(dot)
	_cards[rid] = {"card": card, "name": name, "sub": sub, "portrait": portrait, "job": String(r.job_id), "status": status, "warning": warning, "dots": indicators}
	return card
