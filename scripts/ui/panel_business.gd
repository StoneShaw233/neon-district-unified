extends Control
## 只读经营概览，使用真实累计入账与建筑经营记录，不虚构日收入。
const UIStyle = preload("res://scripts/ui/ui_style.gd")
var host
var _sig := ""
var _body: VBoxContainer

func _ready() -> void:
	var sc := UIStyle.fill_scroll()
	sc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(sc)
	_body = UIStyle.vbox(12)
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(_body)

func invalidate() -> void:
	_sig = ""

func refresh() -> void:
	var rows: Array = []
	var visits := 0
	for b in Game.buildings:
		visits += int(b.get("visits", 0))
		if int(b.get("base_income", 0)) > 0:
			rows.append(b)
	var signature := "%d/%d/%d/%d/%d" % [Game.money, Game.lifetime_income, visits, Game.layout_revision, Game.tick / Game.TICKS_PER_HOUR]
	if signature == _sig:
		return
	_sig = signature
	for child in _body.get_children():
		_body.remove_child(child)
		child.queue_free()
	var title := UIStyle.label(11, UIStyle.MUTED)
	title.text = "街区账本 · 本局累计"
	_body.add_child(title)
	var cash := UIStyle.label(30, UIStyle.GOLD)
	cash.text = "€" + UIStyle.group(Game.money)
	_body.add_child(cash)
	_metric("累计入账", "€" + UIStyle.group(Game.lifetime_income))
	_metric("消费人次", str(visits))
	_metric("成功委托", str(Game.gigs_done))
	var note := UIStyle.label(12, UIStyle.MUTED)
	note.text = "累计入账包含消费、委托及其他资金奖励。建筑排行仅统计各设施实际入账，已拆建筑不参与排行。"
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body.add_child(note)
	_body.add_child(HSeparator.new())
	var heading := UIStyle.label(16, UIStyle.INK)
	heading.text = "建筑收入排行"
	_body.add_child(heading)
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.get("income_acc", 0)) > int(b.get("income_acc", 0)))
	if rows.is_empty():
		var empty := UIStyle.label(13, UIStyle.MUTED)
		empty.text = "还没有营业设施。建一间面馆，开始第一笔生意。"
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_body.add_child(empty)
	for i in mini(12, rows.size()):
		var b: Dictionary = rows[i]
		var button := UIStyle.make_button("%02d  %s   €%s" % [i + 1, b["name"], UIStyle.group(int(b.get("income_acc", 0)))], UIStyle.INK, Vector2(0, 40))
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.pressed.connect(func() -> void:
			host.view.selected_bid = int(b["bid"])
			host.view.selected_rid = -1
			host._close_drawer()
			host.focus_building(int(b["bid"]))
		)
		_body.add_child(button)

func _metric(caption: String, value: String) -> void:
	var row := UIStyle.hbox(12)
	_body.add_child(row)
	var name := UIStyle.label(13, UIStyle.MUTED)
	name.text = caption
	name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(name)
	var number := UIStyle.label(18, UIStyle.INK)
	number.text = value
	row.add_child(number)
