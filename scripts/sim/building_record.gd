extends RefCounted
## 建筑的创建与存档转换共享有类型的边界；布局算法使用字典快照。
var bid: int
var fid: String
var gx: int
var gy: int
var size: int
var rot: int
var level: int
var cost: int
var base_income: int
var visits: int
var today_income: int
var today_visits: int
var yesterday_income: int
var yesterday_visits: int
var income_acc: int
var disabled_until: int
var damaged: bool
var name: String
var theme: String
var tag: String
var satisfy: Dictionary

func _init(raw: Dictionary) -> void:
	for key in ["bid", "gx", "gy", "size", "rot", "level", "cost", "base_income", "visits", "income_acc", "today_income", "today_visits", "yesterday_income", "yesterday_visits", "disabled_until"]:
		set(key, int(raw.get(key, 1 if key == "level" else 0)))
	for key in ["fid", "name", "theme", "tag"]:
		set(key, String(raw.get(key, "")))
	damaged = bool(raw.get("damaged", false))
	satisfy = raw.get("satisfy", {}).duplicate()

func to_state() -> Dictionary:
	var out := {}
	for key in ["bid", "fid", "gx", "gy", "size", "rot", "level", "cost", "base_income", "visits", "income_acc", "today_income", "today_visits", "yesterday_income", "yesterday_visits", "disabled_until", "damaged", "name", "theme", "tag"]:
		out[key] = get(key)
	out["satisfy"] = satisfy.duplicate()
	return out

static func create(definition: Dictionary, id: int, x: int, y: int, rotation: int):
	return new({"bid": id, "fid": definition["id"], "gx": x, "gy": y, "size": definition["size"], "rot": posmod(rotation, 4), "level": 1, "cost": definition["cost"], "base_income": definition["income"], "name": definition["name"], "theme": definition["theme"], "tag": definition.get("tag", ""), "satisfy": definition.get("satisfy", {})})
