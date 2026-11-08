extends RefCounted
## 运行时任务有固定字段；只在存档边界转换成 JSON 字典。
var kind: String
var rids: Array[int] = []
var left: int
var gig: Dictionary = {}
var boss_id := ""
var stat := ""
var gain := 0

func _init(raw: Dictionary) -> void:
	kind = String(raw["kind"])
	left = int(raw["left"])
	for rid in raw["rids"]:
		rids.append(int(rid))
	match kind:
		"gig": gig = raw["gig"].duplicate(true)
		"boss": boss_id = String(raw["boss_id"])
		"train":
			stat = String(raw["stat"])
			gain = int(raw["gain"])

func to_state() -> Dictionary:
	var raw := {"kind": kind, "rids": rids.duplicate(), "left": left}
	match kind:
		"gig": raw["gig"] = gig.duplicate(true)
		"boss": raw["boss_id"] = boss_id
		"train":
			raw["stat"] = stat
			raw["gain"] = gain
	return raw
