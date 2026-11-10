extends RefCounted
## 贴图、幽灵预览和视口剔除共用几何；元数据只描述原图接地点，不改变逻辑占格。

static func _iso(cell: Vector2, tw: float, th: float) -> Vector2:
	return Vector2((cell.x - cell.y) * tw * 0.5, (cell.x + cell.y) * th * 0.5)

static func placement(building: Dictionary, texture: Texture2D, tw: float, th: float, enabled := true) -> Dictionary:
	var size := float(building["size"])
	var start := Vector2(building["gx"], building["gy"])
	var foot := _iso(start + Vector2.ONE * size, tw, th)
	var width := size * tw * (0.62 if size == 1 else 1.05)
	if size == 1:
		foot = _iso(start + Vector2.ONE * 0.5, tw, th) + Vector2(0, 3)
	var source_size := texture.get_size()
	var scale_value := width / source_size.x
	var anchor := Vector2(source_size.x * 0.5, source_size.y)
	var metadata: Dictionary = ConfigDB.facilities.get(building["fid"], {}).get("grounding", {}).get(str(posmod(int(building.get("rot", 0)), 4)), {})
	var calibrated := enabled and not metadata.is_empty() and source_size == Vector2(metadata["image_size"][0], metadata["image_size"][1])
	if calibrated:
		anchor = Vector2(metadata["contact"][0], metadata["contact"][1])
		scale_value = size * tw / float(metadata["east"][0] - metadata["west"][0])
	var position := foot - anchor * scale_value
	var edge := PackedVector2Array()
	if calibrated:
		for key in ["west", "contact", "east"]:
			edge.append(position + Vector2(metadata[key][0], metadata[key][1]) * scale_value)
	return {"rect": Rect2(position, source_size * scale_value), "foot": foot, "edge": edge, "calibrated": calibrated}
