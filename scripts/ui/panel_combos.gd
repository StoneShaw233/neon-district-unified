extends Control
## 相性辞典页（阶段 8）：未发现为剪影，发现后显示成员与效果。

const UIStyle := preload("res://scripts/ui/ui_style.gd")

var host
var _sig := ""
var _body: VBoxContainer

func _ready() -> void:
	var sc := ScrollContainer.new()
	sc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(sc)
	_body = UIStyle.vbox(8)
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(_body)

func invalidate() -> void:
	_sig = ""

func refresh() -> void:
	var sig := "%d" % Game.combos_found.size()
	for c: Dictionary in ConfigDB.combos:
		if Game._combo_flags.has(String(c["id"])):
			sig += ":" + String(c["id"])
	if sig == _sig:
		return
	_sig = sig
	_rebuild()

func _rebuild() -> void:
	for c in _body.get_children():
		c.queue_free()
	var head := UIStyle.label(13, UIStyle.MUTED)
	head.text = "把特定建筑贴邻摆放即可激活相性 · 已发现 %d/%d" % [
		Game.combos_found.size(), ConfigDB.combos.size()]
	_body.add_child(head)
	for c: Dictionary in ConfigDB.combos:
		_body.add_child(_card(c))

func _card(c: Dictionary) -> PanelContainer:
	var cid := String(c["id"])
	var found: bool = Game.combos_found.has(cid)
	var active: bool = Game._combo_flags.has(cid)
	var accent := UIStyle.GOLD if found else Color(0.5, 0.55, 0.7)
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(0, 68)
	card.add_theme_stylebox_override("panel", UIStyle.card_box(accent, active))
	var row := UIStyle.hbox(10)
	card.add_child(row)
	var col := UIStyle.vbox(3)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(col)
	var name := UIStyle.label(14, UIStyle.INK if found else UIStyle.DIM)
	name.text = String(c["name"]) if found else "？？？（尚未发现）"
	col.add_child(name)
	if found:
		var bits := PackedStringArray()
		for fid in c.get("fids", []):
			bits.append(String(ConfigDB.get_facility(String(fid)).get("name", fid)))
		var sub := UIStyle.label(12, UIStyle.INK)
		sub.text = "成员：%s" % " + ".join(bits)
		col.add_child(sub)
		var desc := UIStyle.label(11, UIStyle.MUTED)
		desc.text = String(c.get("desc", ""))
		col.add_child(desc)
	else:
		var hint := UIStyle.label(11, UIStyle.DIM)
		hint.text = "剪影：把相关的店贴邻试试"
		col.add_child(hint)
	if active:
		row.add_child(UIStyle.chip("生效中", Color(0.62, 0.95, 0.72)))
	elif found:
		row.add_child(UIStyle.chip("已收录", UIStyle.DIM))
	return card
