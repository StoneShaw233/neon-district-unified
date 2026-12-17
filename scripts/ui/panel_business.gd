extends Control
## 只读经营概览，使用真实累计入账与建筑经营记录，不虚构日收入。
const UIStyle = preload("res://scripts/ui/ui_style.gd")
var host
var _sig := ""
var _body: VBoxContainer
var _date: Label
var _prev: Button
var _next: Button
var _selected_day := 0
var _cumulative := false
var _mode: Button

func _ready() -> void:
	var root := UIStyle.vbox(10)
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(root)
	var nav := UIStyle.hbox(6)
	root.add_child(nav)
	_prev = UIStyle.make_button("上一天", UIStyle.MUTED, Vector2(74, 32))
	_prev.pressed.connect(func(): _select(-1))
	nav.add_child(_prev)
	_date = UIStyle.label(15, UIStyle.GOLD)
	_date.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_date.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nav.add_child(_date)
	_next = UIStyle.make_button("下一天", UIStyle.MUTED, Vector2(74, 32))
	_next.pressed.connect(func(): _select(1))
	nav.add_child(_next)
	_mode = UIStyle.make_button("累计", UIStyle.GOLD, Vector2(58, 32))
	_mode.pressed.connect(func():
		_cumulative = not _cumulative
		refresh()
	)
	nav.add_child(_mode)
	var sc := UIStyle.fill_scroll()
	root.add_child(sc)
	_body = UIStyle.vbox(8)
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(_body)
	EventBus.session_reset.connect(_reset)

func _reset() -> void:
	_cumulative = false
	_selected_day = 0
	invalidate()

func invalidate() -> void:
	_sig = ""

func _select(delta: int) -> void:
	_cumulative = false
	var day := (_selected_day if _selected_day else Game.day()) + delta
	_selected_day = day if day < Game.day() else 0
	refresh()

func refresh() -> void:
	if Game.ledger.is_empty():
		return
	var first := int(Game.ledger.front().day)
	if _selected_day > 0:
		_selected_day = maxi(first, _selected_day)
	var day := _selected_day if _selected_day else Game.day()
	var book: Dictionary = Game.ledger.back()
	for entry in Game.ledger:
		if int(entry.day) == day:
			book = entry
			break
	_prev.disabled = day <= first
	_next.disabled = day >= Game.day()
	_date.text = "第 %d 天 · %s" % [day, "部分记录" if book.partial else ("今日" if day == Game.day() else "已结算")]
	_mode.text = "按日" if _cumulative else "累计"
	if _cumulative:
		_date.text = "本局累计"
		_prev.disabled = true
		_next.disabled = true
	var signature := str([_cumulative, day, Game.layout_revision, book.flows])
	if _cumulative:
		signature += str([Game.lifetime_income, Game.gigs_done])
	if signature == _sig:
		return
	_sig = signature
	for child in _body.get_children():
		_body.remove_child(child)
		child.queue_free()
	if _cumulative:
		var visits := 0
		var shops := {}
		for b in Game.buildings:
			visits += int(b.visits)
			if b.base_income > 0:
				shops[str(int(b.bid))] = {"fid": b.fid, "amount": b.income_acc}
		_metric("累计收入", "€" + UIStyle.group(Game.lifetime_income))
		_metric("顾客消费", "€" + UIStyle.group(Game.consumer_income))
		_metric("在营建筑累计客流", "%d 人次" % visits)
		_metric("成功委托", str(Game.gigs_done))
		_ranking(shops, "累计 · 现有建筑")
		return
	var incoming := 0
	var outgoing := 0
	for amount in book.flows.values():
		incoming += maxi(0, int(amount))
		outgoing += maxi(0, -int(amount))
	var totals := UIStyle.hbox(6)
	_body.add_child(totals)
	for item in [["入账", incoming, UIStyle.MONEY], ["支出", outgoing, UIStyle.DANGER], ["净额", incoming - outgoing, UIStyle.GOLD]]:
		var card := PanelContainer.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.add_theme_stylebox_override("panel", UIStyle.card_box(item[2], false))
		totals.add_child(card)
		var text := UIStyle.label(15, item[2])
		text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		text.text = "%s\n%s€%s" % [item[0], "-" if item[1] < 0 else "", UIStyle.group(absi(item[1]))]
		card.add_child(text)
	if book.partial:
		_heading("旧档只保留当日净额，分类从更新后开始")
	for sign_value in [1, -1]:
		for key in book.flows:
			var amount := int(book.flows[key])
			if signi(amount) == sign_value:
				_metric(key, ("+" if amount > 0 else "−") + "€" + UIStyle.group(absi(amount)))
	if book.flows.is_empty():
		_heading("当天暂无收支")
	_ranking(book.shops, "当日")
	_heading("账本保留最近七天 · 拆除退款只计入现金流")

func _ranking(shops: Dictionary, period: String) -> void:
	_body.add_child(HSeparator.new())
	_heading("建筑收入排行 · " + period)
	var ids: Array = shops.keys()
	ids.sort_custom(func(a, b): return shops[a].amount > shops[b].amount)
	if ids.is_empty():
		_heading("暂无建筑收入")
	for i in mini(12, ids.size()):
		var bid := int(ids[i])
		var row: Dictionary = shops[ids[i]]
		var active := Game.index_of_bid(bid) >= 0
		var label := "%02d   %s  #%d%s     €%s" % [i+1, ConfigDB.get_facility(row.fid).name, bid, "" if active else "（已拆）", UIStyle.group(int(row.amount))]
		var button := UIStyle.make_button(label, UIStyle.INK, Vector2(0, 32))
		button.disabled = not active
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.pressed.connect(func() -> void:
			host.view.selected_bid = bid
			host.view.selected_rid = -1
			host._close_drawer()
			host.focus_building(bid)
		)
		_body.add_child(button)

func _heading(caption: String) -> void:
	var label := UIStyle.label(13, UIStyle.MUTED)
	label.text = caption
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body.add_child(label)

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
