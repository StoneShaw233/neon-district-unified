extends Control
## 远景固定在屏幕上；近处地基与排水设施属于世界，随相机移动。
const MENU := preload("res://assets/environment/menu_background.png")
const DISTRICT := preload("res://assets/environment/district_background.png")
var world: Node2D
var _state: Array = []

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	get_viewport().size_changed.connect(queue_redraw)

func _process(_delta: float) -> void:
	var state := [Game.at_menu, world.grounding_enabled]
	if state != _state:
		_state = state
		queue_redraw()

func _draw() -> void:
	var bounds := get_viewport_rect()
	if not Game.at_menu and not world.grounding_enabled:
		draw_rect(bounds, Color(0.043, 0.039, 0.078, 1))
		return
	var tex: Texture2D = MENU if Game.at_menu else DISTRICT
	var factor := maxf(bounds.size.x / tex.get_width(), bounds.size.y / tex.get_height())
	var target := tex.get_size() * factor
	# 游戏远景贴顶，宽屏裁切不切掉天际线；主页保持居中构图。
	var at := Vector2((bounds.size.x - target.x) * 0.5, (bounds.size.y - target.y) * 0.5 if Game.at_menu else 0.0)
	draw_texture_rect(tex, Rect2(at, target), false)
