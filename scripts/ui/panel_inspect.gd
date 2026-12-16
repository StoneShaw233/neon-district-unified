extends PanelContainer
## 点选建筑或居民后出现在右侧。

const UIStyle := preload("res://scripts/ui/ui_style.gd")

const SLOT_TEXT := {"neural": "神经", "body": "躯体", "limbs": "四肢"}
const STAT_TEXT := {
	"body": "体质", "reflex": "反应", "tech": "技术", "intelligence": "智力", "cool": "酷",
}

## 职业被动的中文说明（jobs.json 的 passive id → 检视/转职面板文案）。
const PASSIVE_TEXT := {
	"combat_gig": "战斗委托战力 +15%", "resilient": "委托受伤概率降低 30%",
	"heist_bonus": "技术委托战力 +15%", "fast_sabotage": "技术委托耗时 -20%",
	"fixer_reward": "委托金钱报酬 +15%", "media_rep": "成功委托声望 +20%",
}

var host
var _sig := ""
var _title: Label
var _sub: Label
var _thumb: CenterContainer
var _body: VBoxContainer
var _need_bars: Dictionary = {}
var _btn_up: Button
var _btn_fix: Button
var _btn_del: Button
var _btn_hunt: Button
var _btn_job: Button
var _btn_move: Button
var _picker_open := false
var _details_open := false
var _btn_rotate: Button
var _status: Label

func _ready() -> void:
	clip_contents = true
	add_theme_stylebox_override("panel", UIStyle.panel_box(UIStyle.MUTED))
	mouse_filter = Control.MOUSE_FILTER_STOP
	var root := UIStyle.vbox(9)
	root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(root)
	var head := UIStyle.hbox(10)
	root.add_child(head)
	_thumb = CenterContainer.new()
	_thumb.custom_minimum_size = Vector2(64, 68)
	_thumb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(_thumb)
	var titles := UIStyle.vbox(5)
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(titles)
	_title = UIStyle.label(20, UIStyle.INK)
	_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	titles.add_child(_title)
	_sub = UIStyle.label(12, UIStyle.MUTED)
	titles.add_child(_sub)
	_status = UIStyle.label(11, UIStyle.CYAN)
	titles.add_child(_status)
	var close := UIStyle.make_button("×", UIStyle.MUTED, Vector2(24, 24))
	close.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	close.tooltip_text = "取消选择"
	close.pressed.connect(func() -> void:
		host.view.selected_bid = -1
		host.view.selected_rid = -1
		hide()
	)
	head.add_child(close)
	root.add_child(HSeparator.new())
	var sc := UIStyle.fill_scroll()
	root.add_child(sc)
	_body = UIStyle.vbox(6)
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(_body)
	_btn_up = UIStyle.primary_button("升级")
	_btn_up.pressed.connect(func() -> void: host.on_upgrade())
	root.add_child(_btn_up)
	_btn_fix = UIStyle.make_button("修复", UIStyle.GOLD, Vector2(0, 32))
	_btn_fix.pressed.connect(func() -> void: host.on_repair())
	root.add_child(_btn_fix)
	var row := UIStyle.hbox(8)
	root.add_child(row)
	_btn_move = UIStyle.make_button("搬迁", UIStyle.INK, Vector2(0, 34))
	_btn_move.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_move.pressed.connect(func() -> void: host.on_move())
	row.add_child(_btn_move)
	_btn_rotate = UIStyle.make_button("旋转", UIStyle.INK, Vector2(0, 34))
	_btn_rotate.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_rotate.pressed.connect(func() -> void: host.rotate_selected())
	row.add_child(_btn_rotate)
	_btn_del = UIStyle.make_button("拆除", UIStyle.DIM, Vector2(0, 26))
	_btn_del.pressed.connect(func() -> void: host.on_inspect_demolish())
	root.add_child(_btn_del)
	_btn_hunt = UIStyle.make_button("派去讨伐", UIStyle.DANGER, Vector2(0, 34))
	_btn_hunt.pressed.connect(func() -> void: host.on_hunt())
	root.add_child(_btn_hunt)
	_btn_job = UIStyle.make_button("转职", UIStyle.GOLD, Vector2(0, 34))
	_btn_job.pressed.connect(_open_job_picker)
	root.add_child(_btn_job)

func invalidate() -> void:
	_sig = ""

func refresh() -> void:
	if host.view == null:
		visible = false
		return
	if host.view.moving_bid >= 0:
		visible = false
		return
	var bid := int(host.view.selected_bid)
	var rid := int(host.view.selected_rid)
	if bid >= 0 and Game.index_of_bid(bid) >= 0:
		visible = true
		_show_building(bid)
		return
	if rid >= 0 and Game.resident_by_id(rid) != null:
		visible = true
		_show_resident(rid)
		return
	visible = false
	_sig = ""

func _clear_thumb() -> void:
	for c in _thumb.get_children():
		c.queue_free()

func _clear_body() -> void:
	for c in _body.get_children():
		c.queue_free()
	_need_bars.clear()

func _show_building(bid: int) -> void:
	var idx := Game.index_of_bid(bid)
	var b: Dictionary = Game.buildings[idx]
	var tier: Dictionary = Game.region_tier_for(idx)
	var details := Game.income_breakdown(idx)
	var signature := str([bid, b["level"], b["rot"], b.get("income_acc", 0), b["visits"], details, Game.day(), b.get("today_income", 0), _details_open])
	if signature != _sig:
		_sig = signature
		add_theme_stylebox_override("panel", UIStyle.panel_box(UIStyle.MUTED))
		_clear_thumb()
		_thumb.add_child(UIStyle.building_thumb(host.bank.building_tex(String(b["fid"]), int(b.get("rot", 0))), UIStyle.GOLD))
		_title.text = String(b["name"])
		_sub.text = "Lv.%d / %d  ·  %s" % [int(b["level"]), int(ConfigDB.get_facility(b["fid"])["max_level"]), ConfigDB.theme_name(b["theme"])]
		_status.text = "环境装饰" if b["theme"] == "deco" else ("停业中" if Game.is_hacked(b) else ("受损 · 可维修" if b.get("damaged", false) else "营业中"))
		_status.add_theme_color_override("font_color", UIStyle.DANGER if b.get("damaged", false) else UIStyle.CYAN)
		_clear_body()
		_section("经营表现")
		var hero := UIStyle.hbox(12)
		_body.add_child(hero)
		var income := UIStyle.vbox(2)
		income.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hero.add_child(income)
		var amount := UIStyle.label(30, UIStyle.GOLD)
		amount.text = "€%d" % int(details["amount"])
		income.add_child(amount)
		var per_visit := UIStyle.label(11, UIStyle.MUTED)
		per_visit.text = "不接待消费" if b["theme"] == "deco" else "每次消费"
		income.add_child(per_visit)
		var totals := UIStyle.vbox(7)
		hero.add_child(totals)
		var visits := UIStyle.label(12, UIStyle.MUTED)
		visits.text = "累计访客  %d" % int(b["visits"])
		totals.add_child(visits)
		var total := UIStyle.label(12, UIStyle.INK)
		total.text = "累计收入  €%s" % UIStyle.group(int(b.get("income_acc", 0)))
		totals.add_child(total)
		if b["theme"] != "deco":
			_data_row("今日" if Game.day() >= Game.history_start_day else "读档后", "€%s · %d 人次" % [UIStyle.group(b.get("today_income", 0)), b.get("today_visits", 0)])
			_data_row("昨日", "€%s · %d 人次" % [UIStyle.group(b.get("yesterday_income", 0)), b.get("yesterday_visits", 0)] if Game.day() > Game.history_start_day else "暂无完整记录")
		_body.add_child(HSeparator.new())
		_section("布局加成")
		_data_row(ConfigDB.theme_name(b["theme"]) + "区域 · " + String(tier["name"]), "×%.1f" % float(tier["mult"]))
		var active: Array = []
		for combo in ConfigDB.combos:
			if Game._combo_members.get(combo["id"], {}).has(idx):
				active.append(combo)
		if active.is_empty():
			_data_row("建筑相性", "未激活")
		else:
			for combo in active:
				_data_row(String(combo["name"]), "×%.1f" % float(combo.get("income_mult", 1.0)))
			var recipe := UIStyle.hbox(5)
			_body.add_child(recipe)
			for fid in active[-1]["fids"]:
				var image := TextureRect.new()
				image.custom_minimum_size = Vector2(44, 42)
				image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
				image.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
				image.texture = host.building_texture(fid)
				image.tooltip_text = ConfigDB.get_facility(fid)["name"]
				recipe.add_child(image)
		var note := UIStyle.label(11, UIStyle.MUTED)
		note.text = "同主题贴边形成区域，相性收入取最高倍率。" if active.is_empty() else String(active[-1].get("desc", ""))
		note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_body.add_child(note)
		var near := _near_text(b)
		if _details_open and not near.is_empty():
			var aura := UIStyle.label(11, UIStyle.CYAN)
			aura.text = near
			aura.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			_body.add_child(aura)
		note.tooltip_text = near
		var disclosure := UIStyle.make_button("收起收入明细  −" if _details_open else "查看收入明细  +", UIStyle.MUTED, Vector2(0, 26))
		disclosure.pressed.connect(func() -> void:
			_details_open = not _details_open
			_sig = ""
			refresh()
		)
		_body.add_child(disclosure)
		if _details_open:
			_data_row("基础收入", "€%d" % details["base"])
			for factor in details["factors"]:
				_data_row(factor["label"], "×%.2f" % factor["mult"])
			if details["casino"]:
				_data_row("赌场随机实收", "0.3–3 倍")
			if details["office_income"] > 0:
				_data_row("每 2 小时固定入账", "€%d" % details["office_income"])
		if _details_open and Game.upgrade_cost(bid) >= 0:
			var next := UIStyle.label(11, UIStyle.MUTED)
			next.text = "升级后每次消费  €%d → €%d" % [details["amount"], Game.income_breakdown(idx, int(b["level"]) + 1)["amount"]]
			next.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			_body.add_child(next)
	var cost := Game.upgrade_cost(bid)
	_btn_up.visible = true
	_btn_up.text = "已满级" if cost < 0 else "升级  €%s" % UIStyle.group(cost)
	_btn_up.disabled = cost < 0 or Game.money < cost
	_btn_up.tooltip_text = "已达到最高等级" if cost < 0 else "单次消费 €%d → €%d" % [details["amount"], Game.income_breakdown(idx, int(b["level"]) + 1)["amount"]]
	_btn_fix.visible = bool(b.get("damaged", false))
	_btn_fix.text = "修复  €%d" % Game.REPAIR_COST
	_btn_fix.disabled = Game.money < Game.REPAIR_COST
	_btn_del.visible = true
	_btn_move.visible = true
	_btn_rotate.visible = true
	_btn_hunt.visible = false
	_btn_job.visible = false

func _show_resident(rid: int) -> void:
	var r = Game.resident_by_id(rid)
	var stat_sum := int(r.stats["body"]) + int(r.stats["reflex"]) + int(r.stats["tech"]) \
		+ int(r.stats["intelligence"]) + int(r.stats["cool"])
	var im := str(r.implants)
	var sig := "r|%d|%d|%s|%s|%d|%d|%s|%s|%d|%d|%d" % [rid, r.level, r.job_id, r.status_text(Game.tick), stat_sum, int(_picker_open), r.weapon_id, im, Game.junk, Game.money, Game.star]
	if sig != _sig:
		_sig = sig
		var accent: Color = r.color
		add_theme_stylebox_override("panel", UIStyle.panel_box(accent))
		_clear_thumb()
		_thumb.add_child(UIStyle.portrait(host.portrait(String(r.job_id)), accent, 56.0))
		_title.text = String(r.rname)
		_sub.text = "%s · Lv%d" % [r.job_name, int(r.level)]
		_status.text = r.status_text(Game.tick)
		_status.add_theme_color_override("font_color", UIStyle.DANGER if r.injured(Game.tick) else UIStyle.CYAN)
		_clear_body()
		_section("五维")
		for pair in [["body", "体质"], ["reflex", "反应"], ["tech", "技术"], ["intelligence", "智力"], ["cool", "酷"]]:
			var sv := int(r.stats[String(pair[0])])
			_stat_row(String(pair[1]), sv, UIStyle.stat_color(sv))
		_section("战力")
		var powers := UIStyle.hbox(6)
		_body.add_child(powers)
		for pair in [["combat", "战斗"], ["hack", "黑客"], ["social", "社交"]]:
			powers.add_child(UIStyle.chip("%s %d" % [pair[1], Game.battle_power(r, String(pair[0]))], Color(0.75, 0.9, 1.0)))
		_section("需求")
		for pair in [["hunger", "饥饿"], ["fun", "娱乐"], ["health", "健康"]]:
			var key := String(pair[0])
			var v := float(r.needs[key])
			var line := UIStyle.hbox(6)
			_body.add_child(line)
			var name := UIStyle.label(12, UIStyle.MUTED)
			name.text = String(pair[1])
			name.custom_minimum_size = Vector2(32, 0)
			line.add_child(name)
			var bar := UIStyle.meter(100.0, UIStyle.need_color(v))
			bar.value = v
			line.add_child(bar)
			_need_bars[key] = bar
		var traits := UIStyle.hbox(6)
		var any := false
		for pid in r.passive_ids():
			traits.add_child(UIStyle.chip(String(PASSIVE_TEXT.get(String(pid), String(pid))), Color(0.62, 0.95, 0.72)))
			any = true
		if any:
			_body.add_child(traits)
		_section("武器")
		var wname := "无"
		if String(r.weapon_id) != "":
			var w: Dictionary = ConfigDB.weapons.get(String(r.weapon_id), {})
			wname = String(w.get("name", r.weapon_id))
		var wline := UIStyle.hbox(6)
		_body.add_child(wline)
		wline.add_child(UIStyle.chip("装备：%s" % wname, Color(0.9, 0.8, 0.55)))
		if String(r.weapon_id) != "":
			var off := UIStyle.make_button("卸下", UIStyle.DANGER, Vector2(64, 26))
			off.disabled = r.state == Resident.State.AWAY
			off.pressed.connect(func() -> void:
				Game.unequip_weapon(rid)
				_sig = ""
				refresh()
			)
			wline.add_child(off)
		for wid in Game.warehouse.keys():
			if int(Game.warehouse[wid]) <= 0 or not ConfigDB.weapons.has(String(wid)):
				continue
			var w2: Dictionary = ConfigDB.weapons.get(String(wid), {})
			var wbtn := UIStyle.make_button("装备 %s ×%d" % [
				String(w2.get("name", wid)), int(Game.warehouse[wid])], Color(0.7, 0.9, 1.0), Vector2(0, 26))
			wbtn.disabled = r.state == Resident.State.AWAY
			wbtn.pressed.connect(func() -> void:
				if Game.equip_weapon(rid, String(wid)):
					_sig = ""
					refresh()
			)
			_body.add_child(wbtn)
		_section("义体")
		for slot in ["neural", "body", "limbs"]:
			var line := UIStyle.hbox(6)
			_body.add_child(line)
			var rec: Dictionary = r.implants.get(slot, {})
			var name := "空槽" if rec.is_empty() else String(ConfigDB.cyberware[rec["id"]]["name"])
			line.add_child(UIStyle.chip("%s · %s" % [SLOT_TEXT[slot], name], Color(0.62, 0.95, 0.72)))
			if not rec.is_empty():
				var off := UIStyle.make_button("卸下", UIStyle.DANGER, Vector2(64, 26))
				off.disabled = r.state == Resident.State.AWAY
				off.pressed.connect(func() -> void:
					Game.unequip_implant(rid, slot)
					_sig = ""
					refresh()
				)
				line.add_child(off)
		for wid in Game.warehouse.keys():
			if int(Game.warehouse[wid]) <= 0 or not ConfigDB.cyberware.has(String(wid)):
				continue
			if not Game.can_install_implant(rid, String(wid)):
				continue
			var cw2: Dictionary = ConfigDB.cyberware[String(wid)]
			var ibtn := UIStyle.make_button("安装 %s（%s槽）" % [String(cw2["name"]), SLOT_TEXT.get(String(cw2["slot"]), String(cw2["slot"]))], Color(0.5, 0.9, 0.72), Vector2(0, 28))
			ibtn.pressed.connect(func() -> void:
				if Game.install_implant(rid, String(wid)):
					_sig = ""
					refresh()
			)
			_body.add_child(ibtn)
		var gift_row := UIStyle.hbox(6)
		_body.add_child(gift_row)
		var gift_btn := UIStyle.make_button("赠礼（赛博垃圾 ×%d）" % Game.junk, Color(0.8, 0.7, 0.95), Vector2(0, 28))
		gift_btn.disabled = Game.junk < 1
		gift_btn.pressed.connect(func() -> void:
			if Game.gift(rid):
				_sig = ""
				refresh()
		)
		gift_row.add_child(gift_btn)
		if r.injured(Game.tick):
			var hurt := UIStyle.label(12, UIStyle.DANGER)
			hurt.text = "受伤中，送去诊所，或者等一会儿。"
			hurt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			_body.add_child(hurt)
		if _picker_open:
			_section("选择新职业 · 保留等级和基础属性")
			var grid := GridContainer.new()
			grid.columns = 2
			_body.add_child(grid)
			for j: Dictionary in ConfigDB.job_list:
				var jid := String(j["id"])
				var ptext := String(PASSIVE_TEXT.get(String(j.get("passive", "")), ""))
				var btn := UIStyle.make_button(
					"%s%s" % [String(j["name"]), "" if ptext.is_empty() else "\n" + ptext],
					UIStyle.INK, Vector2(0, 44))
				btn.disabled = jid == String(r.job_id) or not Game.can_change_job(rid)
				btn.pressed.connect(_on_job_picked.bind(rid, jid))
				grid.add_child(btn)
	for k in _need_bars.keys():
		var bar: ProgressBar = _need_bars[k]
		if not is_instance_valid(bar):
			continue
		var v := float(r.needs[k])
		bar.value = v
		UIStyle.paint_meter(bar, UIStyle.need_color(v))
	_btn_up.visible = false
	_btn_fix.visible = false
	_btn_del.visible = false
	_btn_move.visible = false
	_btn_rotate.visible = false
	var can: bool = Game.can_intercept() and int(r.state) != Resident.State.AWAY and (not r.injured(Game.tick))
	_btn_hunt.visible = not Game.boss.is_empty()
	_btn_hunt.disabled = not can
	# 转职门槛与后端一致：三星、资金、城内且未受伤。
	_btn_job.visible = true
	_btn_job.text = "转职 €%s（需 %d 星）" % [UIStyle.group(Game.JOB_CHANGE_COST), Game.JOB_CHANGE_STAR]
	_btn_job.disabled = not Game.can_change_job(rid)

func _open_job_picker() -> void:
	_picker_open = not _picker_open
	_sig = ""
	refresh()

func _on_job_picked(rid: int, jid: String) -> void:
	if Game.change_job(rid, jid):
		_picker_open = false
		_sig = ""
		refresh()

func _section(text: String) -> void:
	var l := UIStyle.label(11, UIStyle.DIM)
	l.text = text
	_body.add_child(l)

func _stat_row(name: String, val: int, col: Color) -> void:
	var line := UIStyle.hbox(6)
	_body.add_child(line)
	var k := UIStyle.label(12, UIStyle.MUTED)
	k.text = name
	k.custom_minimum_size = Vector2(32, 0)
	line.add_child(k)
	var bar := UIStyle.meter(100.0, col)
	bar.value = float(val)
	line.add_child(bar)
	var n := UIStyle.label(12, col)
	n.text = str(val)
	n.custom_minimum_size = Vector2(24, 0)
	n.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	line.add_child(n)

func _near_text(b: Dictionary) -> String:
	var bits: PackedStringArray = []
	if String(b["theme"]) != "deco" and Game._near_fid(b, "biolum_tree", 2):
		bits.append("生物光树 +5% 收入")
	if Game._near_fid(b, "neon_mushroom", 2):
		bits.append("霓虹菇让客人多恢复一点")
	if Game._near_fid(b, "chrome_vine", 2):
		bits.append("铬藤挡住一部分破坏")
	return "，".join(bits)

func _data_row(caption: String, value: String) -> void:
	var row := UIStyle.hbox(10)
	_body.add_child(row)
	var name := UIStyle.label(12, UIStyle.MUTED)
	name.text = caption
	name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.add_child(name)
	var number := UIStyle.label(13, UIStyle.GOLD)
	number.text = value
	row.add_child(number)
