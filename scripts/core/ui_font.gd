class_name UIFont
extends RefCounted
## 随包携带 Noto Sans CJK SC，避免系统缺少中文字体时显示方框。

static var _font: FontFile = null

static func get_font() -> FontFile:
	if _font == null:
		_font = load("res://assets/fonts/NotoSansCJKsc-Regular.otf") as FontFile
	return _font

static func build_theme() -> Theme:
	var t := Theme.new()
	t.default_font = get_font()
	t.default_font_size = 15
	var divider := StyleBoxLine.new()
	divider.color = Color("394457")
	divider.thickness = 1
	t.set_stylebox("separator", "HSeparator", divider)
	var vertical := divider.duplicate() as StyleBoxLine
	vertical.vertical = true
	t.set_stylebox("separator", "VSeparator", vertical)
	return t
