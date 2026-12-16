extends Node

const EconomyRules = preload("res://scripts/sim/economy_rules.gd")
const ResearchService = preload("res://scripts/sim/research_service.gd")
var navigation = preload("res://scripts/sim/navigation_service.gd").new()
const MissionRecord = preload("res://scripts/sim/mission_record.gd")
const BuildingRecord = preload("res://scripts/sim/building_record.gd")
const MissionService = preload("res://scripts/sim/mission_service.gd")
const LayoutGraph = preload("res://scripts/sim/layout_graph.gd")
var _graph
var _graph_revision := -1
## 模拟内核：时间、建造、居民、委托、赛博精神病。与渲染无关。

const GW := 20
const GH := 15
## 逻辑网格上限（阶段 9）：开局区 20×15，随星级向东/向南扩张。
const MAX_GW := 50
const MAX_GH := 40
## 废墟清理与铺路费用（阶段 9）。
const RUIN_CLEAR_COST := 200
const ROAD_COST := 50
const TICKS_PER_DAY := 480
const TICKS_PER_PERIOD := 120
const TICKS_PER_HOUR := 20
const TPS := 4.0
const REPAIR_COST := 180
const MAX_SQUAD := 4

## Boss 从降临到第一次动手的间隔（小时）。
## 教学 Boss 要等玩家打完第一单，并且给足一个整天再动手。
const BOSS_GRACE_HOURS := 12
const BOSS_INTRO_GRACE_HOURS := 24
const BOSS_INTRO_POWER := 200
const BOSS_INTERVAL := 3 * TICKS_PER_DAY

const PERIOD_NAMES: PackedStringArray = ["夜晚", "早晨", "下午", "傍晚"]
const PERIOD_ICONS: PackedStringArray = ["🌙", "🌅", "☀️", "🌆"]
const STAR_TITLES: PackedStringArray = [
	"", "街头混混", "地头蛇", "街区名人", "夜城掌门", "传说人物",
	"街头传奇", "企业合伙人", "地下之王", "夜之城传说", "来生之主",
]
const MAX_STAR := 10

## 精简养成：六职业、Lv10 上限；三星开放付费转职。
const MAX_RESIDENT_LEVEL := 10
const JOB_CHANGE_STAR := 3
const JOB_CHANGE_COST := 1500
const JUNK_SELL_PRICE := 50
const RESEARCH_RESIDENT_SPEED := 0.15
const RESEARCH_SERVER_SPEED := 0.2
## 压力与后果（阶段 A）：连续不满 3 天搬走；破产每天扣声望、第 3 天抵押建筑；
## 每 4 天检查一次口碑迁入（满意度 ≥60 且声望 ≥300）。
const UNHAPPY_LEAVE := 3
const BROKE_REP_PENALTY := 30
const BROKE_SELL_DAYS := 3
const IMMIGRATION_DAYS := 4
const IMMIGRATION_REP := 300
## 城市扩张系统（阶段 D）：地价 + 城区投资。
## 地价：基础 100，道路 +8、建筑 +5~+11、装饰再 +6、废墟 -12（半径 2 递减），钳制 20~240。
## 地价倍率：0.85 ~ 1.35，直接乘进建筑收入 → 后期布局有优化空间。
## 城区：16×12 格一块，最大地图 4×4 = 16 个城区；投资 1 级 → 区内收入 +6%、需求衰减 -4%，最高 3 级。
const LAND_BASE := 100
const LAND_MIN := 20
const LAND_MAX := 240
const DISTRICT_W := 16
const DISTRICT_H := 12
const DISTRICT_COLS := 4
const DISTRICT_ROWS := 4
const DISTRICT_MAX_LEVEL := 3
const DISTRICT_UPGRADE_COST := 800
const DISTRICT_BUILDINGS_PER_LEVEL := 4
const DISTRICT_INCOME_PER_LEVEL := 0.06
const DISTRICT_DECAY_PER_LEVEL := 0.04
## 意见气泡文案（阶段 12）。
const NEED_TEXT := {"hunger": "饿坏了", "fun": "闷得慌", "health": "要看病"}
const NEED_FAC_TEXT := {"hunger": "街上没吃的", "fun": "没地方玩", "health": "缺诊所"}

## 升星门槛。按星级升序，每项列出需要达成的条件与对玩家的说明。
## 加新星级只改这张表，_recalc_star() 和 next_goal() 都从这里派生。
const STAR_REQS: Array = [
	{
		"star": 2, "gigs": 1, "bosses": 0, "rep": 0, "buildings": 0,
		"text": "成功完成 1 次委托（部分成功不算）",
	},
	{
		"star": 3, "gigs": 2, "handled": 1, "rep": 0, "buildings": 0,
		"text": "累计成功委托 2 次，并处理 1 次威胁",
	},
	{
		"star": 4, "gigs": 25, "bosses": 5, "rep": 1500, "buildings": 10,
		"text": "完成 25 次委托 · 讨伐 5 次 · 声望 1500 · 街区 10 栋",
	},
	{
		"star": 5, "gigs": 60, "bosses": 12, "rep": 4500, "buildings": 14,
		"text": "完成 60 次委托 · 讨伐 12 次 · 声望 4500 · 街区 14 栋",
	},
	# 6–8 星沿用次数/声望/建筑条件，避免把已经能打到的 5 星突然改严。
	{
		"star": 6, "gigs": 90, "bosses": 18, "rep": 7000, "buildings": 18,
		"text": "完成 90 次委托 · 讨伐 18 次 · 声望 7000 · 街区 18 栋",
	},
	{
		"star": 7, "gigs": 130, "bosses": 26, "rep": 11000, "buildings": 22,
		"text": "完成 130 次委托 · 讨伐 26 次 · 声望 11000 · 街区 22 栋",
	},
	{
		"star": 8, "gigs": 180, "bosses": 36, "rep": 16000, "buildings": 26,
		"text": "完成 180 次委托 · 讨伐 36 次 · 声望 16000 · 街区 26 栋",
	},
	{
		"star": 9, "gigs": 240, "bosses": 50, "rep": 22000, "buildings": 30,
		"t5": 1, "maxed": 1,
		"text": "完成 240 次委托 · 讨伐 50 次 · 声望 22000 · 30 栋 · 完成过 T5 委托 · 一座设施满级",
	},
	{
		"star": 10, "gigs": 320, "bosses": 70, "rep": 30000, "buildings": 34,
		"resident_level": 10,
		"text": "完成 320 次委托 · 讨伐 70 次 · 声望 30000 · 34 栋 · 培养一名 Lv10 居民",
	},
]
const REGION_TIERS: Array = [
	{ "min": 10, "mult": 2.0, "name": "大型" },
	{ "min": 6, "mult": 1.5, "name": "中型" },
	{ "min": 3, "mult": 1.2, "name": "小型" },
	{ "min": 0, "mult": 1.0, "name": "萌芽" },
]
const RESIDENT_NAMES: PackedStringArray = [
	"V", "Judy", "Panam", "River", "Kerry", "Rogue", "Jackie", "Lucy",
]

## 随机事件表。加事件只改这里，`_roll_event()` 与 `event_mult()` 都从表派生。
##   mult     收入倍率
##   themes   只作用于这些主题（空 = 全街）
##   tags     只作用于这些 tag（空 = 不按 tag 过滤）
##   periods  持续几个时段（0 = 瞬时事件，走 instant 分支）
##   instant  瞬时效果标识
const EVENTS: Array = [
	# — 机遇 —
	{
		"kind": "festival", "name": "街头音乐节", "good": true,
		"mult": 2.0, "themes": ["street", "neon"], "tags": [], "periods": 2,
		"notice": "街头音乐节 · 街头和霓虹的店收入翻倍",
	},
	{
		"kind": "investor", "name": "投资人到访", "good": true,
		"mult": 1.5, "themes": [], "tags": [], "periods": 1,
		"rep": 15, "notice": "投资人到访 · 全街收入 ×1.5，声望 +15",
	},
	{
		"kind": "boom", "name": "人口涌入", "good": true,
		"mult": 1.0, "themes": [], "tags": [], "periods": 0,
		"instant": "spawn", "amount": 5, "notice": "人口涌入 · 新居民搬进了街区",
	},
	# — 危机 —
	{
		"kind": "corp_raid", "name": "企业突袭", "good": false,
		"mult": 0.5, "themes": ["corporate"], "tags": [], "periods": 2,
		"notice": "企业突袭 · 企业类建筑收入减半",
	},
	{
		"kind": "hacker_attack", "name": "黑客攻击", "good": false,
		"mult": 0.0, "themes": [], "tags": ["tech"], "periods": 1,
		"notice": "黑客攻击 · 科技类设施暂时瘫痪",
	},
	{
		"kind": "gang_war", "name": "帮派火拼", "good": false,
		"mult": 1.0, "themes": [], "tags": [], "periods": 0,
		"instant": "damage", "amount": 2, "notice": "帮派火拼 · 有店被砸了",
	},
	# — 灾难 —
	{
		"kind": "acid", "name": "酸雨", "good": false,
		"mult": 0.7, "themes": [], "tags": [], "periods": 1,
		"notice": "酸雨 · 所有店暂时少赚三成",
	},
	{
		"kind": "blackout", "name": "大停电", "good": false,
		"mult": 0.0, "themes": ["neon"], "tags": [], "periods": 1,
		"notice": "大停电 · 霓虹类设施完全停业",
	},
	{
		"kind": "data_storm", "name": "数据风暴", "good": false,
		"mult": 1.0, "themes": [], "tags": [], "periods": 1,
		"block_gigs": true, "notice": "数据风暴 · 委托暂停生成",
	},
]

var money: int = 5000
## 武器仓库：weapon_id → 持有数量（阶段 4）。义体共用（阶段 5）。
var warehouse: Dictionary = {}
## 赛博垃圾（阶段 5）：赠礼消耗 1 个；阶段 6 的黑客工作台继续用。
var junk: int = 0
## 进行中的研究：id -> {"left": ticks, "total": ticks, "rids": [rid]}。
var research: Dictionary = {}
## 已完成的研究 id。完成后对应设施提前 1 星可建。
var research_done: Array = []
## 已解锁矩形（阶段 9）：开局 20×15，偶数星向东 +4、奇数星向北 +4，上限 50×40。
var unlocked_w: int = GW
var unlocked_h: int = GH
## 废墟与道路（阶段 9）：cell -> true。废墟不可建不可走，€200/格清理；道路 €50/格。
var ruins: Dictionary = {}
var roads: Dictionary = {}
## T5（5 星及以上）委托成功完成次数（阶段 10 的 9 星门槛）。
var t5_gigs_done: int = 0
## 居民意见气泡缓存（阶段 12）：rid -> 短句，每 15 tick 刷新，最多 4 条。
var _complaints: Dictionary = {}
## 每种 Boss 是否已被首次讨伐过（阶段 12 报纸触发）。
var boss_kinds_killed: Dictionary = {}
var rep: int = 0
var star: int = 1
var tick: int = 0
var speed: int = 0
var at_menu := true
var session_started := false
var _pause_reasons: Dictionary = {}
var _pause_speed := 0
var intro_warning := false
var buildings: Array = []
var residents: Array = []
var occupancy: Dictionary = {}
var gig_board: Array = []
var missions: Array[MissionRecord] = []
var boss: Dictionary = {}
var event_kind: String = ""
var event_name: String = ""
var event_until: int = 0
var gigs_done: int = 0
var bosses_killed: int = 0
var threats_handled := 0
var last_threat_tick := 0
var combos_found: Dictionary = {}
var astar := AStarGrid2D.new()
var rng := RandomNumberGenerator.new()

var _accum: float = 0.0
var _next_rid: int = 0
var _next_bid: int = 1
var _next_gig_uid: int = 1
var _region_cache: Array = []
var _fids_cache: Array = []
var _region_dirty := true
var _combo_of: Dictionary = {}
## 当前布局下激活的相性 id → true（含全局效果，如武器折扣/Boss 加成）。
var _combo_flags: Dictionary = {}
## 激活相性的成员建筑索引：id -> {idx: true}（加成只给连通簇内的建筑）。
var _combo_members: Dictionary = {}
var _intro_boss_spawned := false
var _low_sat_day := 0
## 压力系统：破产连续天数（连续 3 天没钱 → 抵押最便宜的建筑）。
var _broke_days := 0
## 新手引导：已完成的目标 id（引导链路按 data/tutorial.json 顺序推进）。
var _tutorial_done: Dictionary = {}
## 成就统计（阶段 C）：累计收入 / 清理废墟 / 安装义体次数 + 已解锁成就。
var opening_cash := 5000
var history_start_day := 1
var lifetime_income: int = 0
var ruins_cleared: int = 0
var implants_installed: int = 0
var _ach_done: Dictionary = {}
## 城市扩张系统（阶段 D）：星级定土地上限，玩家花钱征地 → 新格是废墟 → 清完才能盖楼。
var expansions: int = 0
var buildings_moved: int = 0
var layout_revision := 0
var _announced_pending := Vector2i.ZERO

func _ready() -> void:
	rng.seed = 20770531
	_setup_astar()
	at_menu = true
	speed = 0

## 委托板容量随星级增长：名气越大，找上门的活越多。
## 高星玩家有 8 名居民能同时跑两队，固定 3 条会让他们闲着。
func board_capacity() -> int:
	var cap := 3 + (star - 1)
	return cap

## 每天 24 小时，四个六小时时段。
func day() -> int:
	return tick / TICKS_PER_DAY + 1

func period() -> int:
	return (tick % TICKS_PER_DAY) / TICKS_PER_PERIOD

func hour_of_day() -> int:
	return (tick % TICKS_PER_DAY) / TICKS_PER_HOUR

func clock_text() -> String:
	return "%s 第%d天 %02d:00" % [PERIOD_ICONS[period()], day(), hour_of_day()]

func set_speed(s: int) -> void:
	speed = 0 if has_modal_pause() else clampi(s, 0, 3)
	EventBus.speed_changed.emit(speed)

func has_modal_pause() -> bool:
	return not _pause_reasons.is_empty()

func pause_for(reason: String) -> void:
	if _pause_reasons.is_empty():
		_pause_speed = speed
	_pause_reasons[reason] = true
	set_speed(0)

func resume_from(reason: String) -> void:
	if not _pause_reasons.has(reason):
		return
	_pause_reasons.erase(reason)
	set_speed(_pause_speed if _pause_reasons.is_empty() else 0)

func _process(delta: float) -> void:
	if speed <= 0:
		return
	_accum += delta * TPS * float(speed)
	var guard := 0
	while speed > 0 and _accum >= 1.0 and guard < 64:
		_accum -= 1.0
		_tick()
		guard += 1

func _tick() -> void:
	tick += 1
	if tick % TICKS_PER_DAY == 0:
		opening_cash = money
		for b in buildings:
			b["yesterday_income"] = b["today_income"]
			b["yesterday_visits"] = b["today_visits"]
			b["today_income"] = 0
			b["today_visits"] = 0
	navigation.begin_tick()
	var context := {"decay": decay_scale(), "floor": need_floor(), "speed": resident_speed_bonus(), "limit_decisions": true}
	for r in residents:
		r.step(self, context)
	_tick_missions()
	_tick_boss()
	_tick_research()
	if tick % 15 == 0:
		_refresh_complaints()
		_check_tutorial()
		_check_achievements()
	# 创伤小队：每游戏小时治好伤员。
	if tick % TICKS_PER_HOUR == 0:
		_trauma_tick()
	# 企业办公室：每 2 游戏小时一笔固定收入。
	if tick % (2 * TICKS_PER_HOUR) == 0:
		_office_income()
	if tick % 40 == 0:
		_warn_satisfaction()
	if tick % TICKS_PER_PERIOD == 0:
		EventBus.time_changed.emit(day(), period())
		_on_period()

func _on_period() -> void:
	var p := period()
	if p == 1:
		# 压力系统：不满会搬走 · 破产有后果 · 口碑带来迁入。
		_morning_mood()
		_check_bankruptcy()
		_natural_immigration()
		if gigs_blocked():
			EventBus.notice.emit("数据风暴还没停，今天没有新委托")
		else:
			var before := gig_board.size()
			_fill_gigs(board_capacity())
			if gig_board.size() > before:
				EventBus.notice.emit("早晨，委托板上有新活")
				EventBus.board_changed.emit()
		_roll_event()
		# 来生俱乐部：每天早晨有概率招一名高属性居民。
		if _has_fid("afterlife_club") and rng.randf() < 0.6:
			_recruit_elite()
		if save_slot(true):
			EventBus.notice.emit("已自动存档")
	if p == 3:
		_try_intro_boss()
		# 傍晚额外补一条。板子已满或数据风暴期间不加。
		if not gigs_blocked() and gig_board.size() < board_capacity():
			var before_eve := gig_board.size()
			_fill_gigs(before_eve + 1)
			if gig_board.size() > before_eve:
				EventBus.notice.emit("傍晚，委托板上多了一条活")
				EventBus.board_changed.emit()
	if p == 0 and day() >= 3:
		_try_random_boss()

func next_goal() -> String:
	var req := _next_star_req()
	if req.is_empty():
		return "已是最高星 · 继续经营这条街"
	return "升到 %d 星：%s（%s）" % [int(req["star"]), String(req["text"]), _req_progress(req)]

## 下一级星级的门槛，已满级返回空字典。
func _next_star_req() -> Dictionary:
	for req: Dictionary in STAR_REQS:
		if int(req["star"]) == star + 1:
			return req
	return {}

## 把还差的项拼成进度文本，已达成的项不显示。
func _req_progress(req: Dictionary) -> String:
	var parts := PackedStringArray()
	if gigs_done < int(req.get("gigs", 0)):
		parts.append("成功委托 %d/%d" % [gigs_done, int(req["gigs"])])
	if threats_handled < int(req.get("handled", 0)):
		parts.append("处理威胁 %d/%d" % [threats_handled, int(req["handled"])])
	if bosses_killed < int(req.get("bosses", 0)):
		parts.append("讨伐 %d/%d" % [bosses_killed, int(req["bosses"])])
	if rep < int(req.get("rep", 0)):
		parts.append("声望 %d/%d" % [rep, int(req["rep"])])
	if buildings.size() < int(req.get("buildings", 0)):
		parts.append("建筑 %d/%d" % [buildings.size(), int(req["buildings"])])
	if t5_gigs_done < int(req.get("t5", 0)):
		parts.append("T5 委托 %d/%d" % [t5_gigs_done, int(req["t5"])])
	if maxed_building_count() < int(req.get("maxed", 0)):
		parts.append("满级设施 %d/%d" % [maxed_building_count(), int(req["maxed"])])
	if highest_resident_level() < int(req.get("resident_level", 0)):
		parts.append("居民等级 %d/%d" % [highest_resident_level(), int(req["resident_level"])])
	if parts.is_empty():
		return "条件已满足"
	return "、".join(parts)

func star_title() -> String:
	return STAR_TITLES[clampi(star, 1, MAX_STAR)]

func event_text() -> String:
	if event_kind == "" or tick >= event_until:
		return ""
	var left_h := ceili(float(event_until - tick) / float(TICKS_PER_HOUR))
	return "%s · 剩 %d 小时" % [event_name, left_h]

func hours_left(ticks_left: int) -> int:
	return maxi(0, ceili(float(ticks_left) / float(TICKS_PER_HOUR)))

# ---------------------------------------------------------------- 建造

func _setup_astar() -> void:
	astar.region = Rect2i(0, 0, MAX_GW, MAX_GH)
	astar.cell_size = Vector2(1, 1)
	astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_NEVER
	astar.update()

func in_bounds(gx: int, gy: int) -> bool:
	return gx >= 0 and gy >= 0 and gx < unlocked_w and gy < unlocked_h

## 建造实际扣费。公司人被动让企业主题建筑便宜 20%。
func facility_cost(f: Dictionary) -> int:
	return int(f["cost"])

func can_build(fid: String, gx: int, gy: int) -> bool:
	return placement_error(fid, gx, gy).is_empty()

## 搬迁不重复收费或重查解锁门槛；校验时只忽略自身占格。
func placement_error(fid: String, gx: int, gy: int, moving_bid: int = -1) -> String:
	var f: Dictionary = ConfigDB.get_facility(fid)
	if f.is_empty():
		return "建筑不存在"
	if moving_bid >= 0:
		var index := index_of_bid(moving_bid)
		if index < 0 or String(buildings[index]["fid"]) != fid:
			return "原建筑已不存在"
	elif star < building_star_req(fid):
		return "尚未解锁这栋建筑"
	# 传奇建筑：全图限 1 座，且对应主题要有大型区域（≥10 栋连通）。
	if moving_bid < 0 and _is_legendary(fid):
		if _has_fid(fid):
			return "同名传奇建筑只能建一座"
		if not _theme_has_large_region(String(f["theme"])):
			return "需要同主题大型区域（10 栋连通）"
	var s := int(f["size"])
	if gx < 0 or gy < 0 or gx + s > unlocked_w or gy + s > unlocked_h:
		return "超出已解锁地块"
	for y in range(gy, gy + s):
		for x in range(gx, gx + s):
			var cell := Vector2i(x, y)
			if ruins.has(cell):
				return "先清理目标位置的废墟"
			if occupancy.has(cell) and int(occupancy[cell]) != moving_bid:
				return "目标位置被其他建筑占用"
	if moving_bid < 0 and money < facility_cost(f):
		return "资金不足，需要 €%d" % facility_cost(f)
	return ""

func can_move_building(bid: int, gx: int, gy: int) -> bool:
	var index := index_of_bid(bid)
	return index >= 0 and placement_error(String(buildings[index]["fid"]), gx, gy, bid).is_empty()

func move_building(bid: int, gx: int, gy: int, rot: int = -1) -> bool:
	if not can_move_building(bid, gx, gy):
		return false
	var b: Dictionary = buildings[index_of_bid(bid)]
	var shifted := int(b["gx"]) != gx or int(b["gy"]) != gy
	var next_rot := int(b.get("rot", 0)) if rot < 0 else posmod(rot, 4)
	if not shifted and next_rot == int(b.get("rot", 0)):
		return true
	b["gx"] = gx
	b["gy"] = gy
	b["rot"] = next_rot
	for y in range(gy, gy + int(b["size"])):
		for x in range(gx, gx + int(b["size"])):
			roads.erase(Vector2i(x, y))
	_rebuild_walk_grid()
	# 避免居民在新建筑内部或继续朝旧入口行走、消费。
	for resident in residents:
		if resident.state == Resident.State.AWAY:
			continue
		var interrupted := int(resident.target_bid) == bid or not is_walkable(resident.cell)
		for cell in resident.path:
			if not is_walkable(cell):
				interrupted = true
		if interrupted:
			resident.cell = nearest_walkable(resident.cell)
			resident.pos = Vector2(resident.cell)
			resident.path.clear()
			resident.target_bid = -1
			resident.timer = 0
			resident.state = Resident.State.IDLE
	if shifted:
		buildings_moved += 1
	_region_dirty = true
	_scan_combos()
	_check_tutorial()
	EventBus.building_moved.emit(bid)
	return true

func build(fid: String, gx: int, gy: int, rot: int = 0) -> bool:
	if not can_build(fid, gx, gy):
		return false
	var f: Dictionary = ConfigDB.get_facility(fid)
	var s := int(f["size"])
	add_money(-facility_cost(f))
	# 建筑压在道路上时，道路被覆盖移除。
	for y in range(gy, gy + s):
		for x in range(gx, gx + s):
			roads.erase(Vector2i(x, y))
	var bid := _next_bid
	_next_bid += 1
	var b: Dictionary = BuildingRecord.create(f, bid, gx, gy, rot).to_state()
	buildings.append(b)
	for y in range(gy, gy + s):
		for x in range(gx, gx + s):
			occupancy[Vector2i(x, y)] = bid
			_set_walk_solid(Vector2i(x, y), true)
	_region_dirty = true
	_scan_combos()
	EventBus.building_placed.emit(buildings.size() - 1)
	_recalc_star()   # 4 星起把街区规模算进门槛
	return true

func remove_bid(bid: int, refund: bool = true, leave_ruin: bool = false) -> void:
	var idx := index_of_bid(bid)
	if idx < 0:
		return
	var b: Dictionary = buildings[idx]
	var s := int(b["size"])
	for y in range(int(b["gy"]), int(b["gy"]) + s):
		for x in range(int(b["gx"]), int(b["gx"]) + s):
			occupancy.erase(Vector2i(x, y))
			_set_walk_solid(Vector2i(x, y), false)
			# 拆除时可选留下废墟（阶段 9）：不可建不可走，€200/格清理。
			if leave_ruin:
				ruins[Vector2i(x, y)] = true
				_set_walk_solid(Vector2i(x, y), true)
	buildings.remove_at(idx)
	_reindex_occupancy()
	if refund:
		add_money(int(int(b["cost"]) * 0.5))
	_region_dirty = true
	_combo_of.erase(bid)
	_scan_combos()
	_retarget_boss()
	EventBus.building_removed.emit(idx)

func _rebuild_walk_grid() -> void:
	navigation.invalidate()
	for y in MAX_GH:
		for x in MAX_GW:
			var c := Vector2i(x, y)
			var solid := not in_bounds(x, y) or ruins.has(c)
			_set_walk_solid(c, solid)
	_reindex_occupancy()

# ---------------------------------------------------------------- 扩张/废墟/道路（阶段 9）

## 当前星级对应的解锁矩形：开局 20×15，偶数星向东 +4 列、奇数星向北 +4 行。
func _target_unlock() -> Vector2i:
	var w := GW
	var h := GH
	for s in range(2, star + 1):
		if s % 2 == 0:
			w += 4
		else:
			h += 4
	return Vector2i(mini(MAX_GW, w), mini(MAX_GH, h))

## 升星不再自动占地：只提示"可以征地了"，真正占地由玩家花钱扩张（expand_land）。
func _update_unlock_rect() -> void:
	var p := pending_land()
	if p.x <= _announced_pending.x and p.y <= _announced_pending.y:
		return
	_announced_pending = p
	EventBus.notice.emit("声望提升：可征地 %d 列 / %d 行（在「扩张」页花钱征地）" % [p.x, p.y])

func is_ruin(cell: Vector2i) -> bool:
	return ruins.has(cell)

func can_clear_ruin(cell: Vector2i) -> bool:
	return in_bounds(cell.x, cell.y) and ruins.has(cell) and money >= RUIN_CLEAR_COST

func clear_ruin(cell: Vector2i) -> bool:
	if not can_clear_ruin(cell):
		return false
	ruins.erase(cell)
	_set_walk_solid(cell, false)
	ruins_cleared += 1
	add_money(-RUIN_CLEAR_COST)
	return true

func is_road(cell: Vector2i) -> bool:
	return roads.has(cell)

func can_build_road(cell: Vector2i) -> bool:
	return in_bounds(cell.x, cell.y) and is_walkable(cell) \
		and not roads.has(cell) and money >= ROAD_COST

func build_road(cell: Vector2i) -> bool:
	if not can_build_road(cell):
		return false
	roads[cell] = true
	add_money(-ROAD_COST)
	return true

## 道路移速：正常 ×1.4；酸雨期间取消道路加成并整体 ×0.7。
func road_speed_mult(cell: Vector2i) -> float:
	if String(current_event().get("kind", "")) == "acid":
		return 0.7
	if roads.has(cell):
		return 1.4
	return 1.0

# ---------------------------------------------------------------- 未实装设施的效果（等图即上线）

## 五栋传奇建筑（阶段 3 收尾）：全图各限 1 座，且对应主题要有大型区域（≥10 栋）。
const LEGENDARY_FIDS: Array = [
	"mox_hideout", "trauma_team_hq", "afterlife_club", "arasaka_branch", "netwatch_hub",
]

func _is_legendary(fid: String) -> bool:
	return LEGENDARY_FIDS.has(fid)

## 主题的连通区域是否达到大型（≥10 栋）。
func _theme_has_large_region(theme: String) -> bool:
	for i in buildings.size():
		if String(buildings[i]["theme"]) != theme:
			continue
		if int(region_tier_for(i)["count"]) >= 10:
			return true
	return false

## 走私通道：每栋 +5% 居民移速，封顶 +15%。
func resident_speed_bonus() -> float:
	return minf(0.15, 0.05 * float(count_open_fid("smuggle_tunnel")))

## 莫克斯藏身处：居民四项需求不低于 60。
func need_floor() -> float:
	return 60.0 if _has_fid("mox_hideout") else 0.0

## 企业办公室：每 2 游戏小时一笔固定收入（×等级×区域倍率，不看客流）。
func _office_income() -> void:
	for b in buildings:
		if String(b["fid"]) != "corp_office" or is_hacked(b):
			continue
		var idx := index_of_bid(int(b["bid"]))
		var mult := level_mult(int(b["level"])) * region_mult_for(idx)
		var pay := int(round(float(b["base_income"]) * mult))
		if pay > 0:
			add_money(pay)
			b["today_income"] += pay
			b["income_acc"] = int(b.get("income_acc", 0)) + pay

## 创伤小队总部：每游戏小时治好所有受伤居民。
func _trauma_tick() -> void:
	if not _has_fid("trauma_team_hq"):
		return
	var healed := 0
	for r in residents:
		if r.injured(tick):
			r.injured_until = 0
			healed += 1
	if healed > 0:
		EventBus.notice.emit("创伤小队治好了 %d 名居民" % healed)

## 来生俱乐部：招一名属性更高的居民（+8 全属性）。
func _recruit_elite() -> void:
	if residents.size() >= resident_cap():
		return
	var before := residents.size()
	_spawn_residents(1)
	if residents.size() == before:
		return
	var r = residents[residents.size() - 1]
	for k in r.stats.keys():
		r.stats[k] = mini(100, int(r.stats[k]) + 8)
	EventBus.notice.emit("「%s」在来生俱乐部招来了一名高手" % String(r.rname))

## 武器购买渠道（阶段 4 收尾）：武器店卖 ★★ 及以下、黑市卖 ★★★、军火库卖更高。
## 三店都未实装时回退为纯星级解锁（美术冻结期过渡，保证武器可买）。
func weapon_shop_available(w: Dictionary) -> bool:
	if not (_has_fid("weapon_shop") or _has_fid("black_market") or _has_fid("underground_armory")):
		return true
	var s := int(w["star"])
	if s <= 2:
		return _has_fid("weapon_shop")
	if s == 3:
		return _has_fid("black_market")
	return _has_fid("underground_armory")

## 自检辅助：绕过传奇区域规则直接插入一栋传奇建筑（仅 selftest_buildings 用）。
func _facility_exists_for(need: String) -> bool:
	for b in buildings:
		var sat: Dictionary = b.get("satisfy", {})
		if float(sat.get(need, 0.0)) > 0.0:
			return true
	return false

## 刷新意见气泡：需求最低项 <30 或缺对应设施，最多 4 条。
func _refresh_complaints() -> void:
	_complaints.clear()
	var cands: Array = []
	for r in residents:
		if r.state == Resident.State.AWAY:
			continue
		var worst := "hunger"
		var worst_v := 999.0
		for k in ["hunger", "fun", "health"]:
			if float(r.needs[k]) < worst_v:
				worst_v = float(r.needs[k])
				worst = k
		if worst_v < 30.0:
			cands.append({"rid": int(r.id), "v": worst_v, "text": String(NEED_TEXT[worst])})
		elif not _facility_exists_for(worst):
			cands.append({"rid": int(r.id), "v": worst_v, "text": String(NEED_FAC_TEXT[worst])})
	cands.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["v"]) < float(b["v"]))
	for i in mini(4, cands.size()):
		_complaints[int(cands[i]["rid"])] = String(cands[i]["text"])

func complaint_text(rid: int) -> String:
	return String(_complaints.get(rid, ""))


func _reindex_occupancy() -> void:
	occupancy.clear()
	for b in buildings:
		var ss := int(b["size"])
		for y in range(int(b["gy"]), int(b["gy"]) + ss):
			for x in range(int(b["gx"]), int(b["gx"]) + ss):
				occupancy[Vector2i(x, y)] = int(b["bid"])
				_set_walk_solid(Vector2i(x, y), true)

func bid_at(cell: Vector2i) -> int:
	return int(occupancy.get(cell, -1))

func index_of_bid(bid: int) -> int:
	if bid < 0:
		return -1
	for i in buildings.size():
		if int(buildings[i]["bid"]) == bid:
			return i
	return -1

func is_walkable(cell: Vector2i) -> bool:
	return in_bounds(cell.x, cell.y) and not occupancy.has(cell) and not ruins.has(cell)

func is_hacked(b: Dictionary) -> bool:
	return tick < int(b.get("disabled_until", 0))

func nearest_walkable(from: Vector2i) -> Vector2i:
	if is_walkable(from):
		return from
	for radius in range(1, maxi(unlocked_w, unlocked_h)):
		for dy in range(-radius, radius + 1):
			for dx in range(-radius, radius + 1):
				if absi(dx) != radius and absi(dy) != radius:
					continue
				var c := from + Vector2i(dx, dy)
				if is_walkable(c):
					return c
	return random_walkable()

func random_walkable() -> Vector2i:
	for _i in 60:
		var c := Vector2i(rng.randi_range(1, unlocked_w - 2), rng.randi_range(1, unlocked_h - 2))
		if is_walkable(c):
			return c
	return Vector2i(unlocked_w / 2, unlocked_h / 2)

func upgrade_cost(bid: int) -> int:
	var idx := index_of_bid(bid)
	if idx < 0:
		return -1
	var b: Dictionary = buildings[idx]
	var max_lv := int(ConfigDB.get_facility(String(b["fid"])).get("max_level", 3))
	if int(b["level"]) >= max_lv:
		return -1
	return int(b["cost"]) * int(b["level"])

func upgrade(bid: int) -> bool:
	var cost := upgrade_cost(bid)
	if cost < 0 or money < cost:
		return false
	var b: Dictionary = buildings[index_of_bid(bid)]
	add_money(-cost)
	b["level"] = int(b["level"]) + 1
	layout_revision += 1
	_recalc_star()
	EventBus.notice.emit("「%s」升到 Lv%d" % [String(b["name"]), int(b["level"])])
	return true

func repair(bid: int) -> bool:
	var idx := index_of_bid(bid)
	if idx < 0:
		return false
	var b: Dictionary = buildings[idx]
	if not bool(b.get("damaged", false)):
		return false
	if money < REPAIR_COST:
		return false
	add_money(-REPAIR_COST)
	b["damaged"] = false
	layout_revision += 1
	EventBus.notice.emit("修好了「%s」" % String(b["name"]))
	return true

# ---------------------------------------------------------------- 区域与相性

func region_tier_for(idx: int) -> Dictionary:
	if _region_dirty:
		_rebuild_regions()
	if idx < 0 or idx >= _region_cache.size():
		return REGION_TIERS[REGION_TIERS.size() - 1]
	return _region_cache[idx]

func region_mult_for(idx: int) -> float:
	return float(region_tier_for(idx)["mult"])

func _rebuild_regions() -> void:
	var n := buildings.size()
	var parent: Array = []
	parent.resize(n)
	for i in n:
		parent[i] = i
	var graph = _layout_graph()
	for i in n:
		for j: int in graph.neighbors[i]:
			if j <= i or buildings[i]["theme"] != buildings[j]["theme"]:
				continue
			var ri := _find(parent, i)
			var rj := _find(parent, j)
			if ri != rj:
				parent[rj] = ri
	var counts := {}
	var groups := {}
	for i in n:
		var root: int = _find(parent, i)
		counts[root] = int(counts.get(root, 0)) + 1
		if not groups.has(root):
			groups[root] = {}
		groups[root][String(buildings[i]["fid"])] = true
	_region_cache.clear()
	_fids_cache.clear()
	for i in n:
		var root: int = _find(parent, i)
		var cnt: int = int(counts[root])
		var tier: Dictionary = REGION_TIERS[REGION_TIERS.size() - 1]
		for t in REGION_TIERS:
			if cnt >= int(t["min"]):
				tier = t
				break
		var entry := tier.duplicate()
		entry["count"] = cnt
		_region_cache.append(entry)
		_fids_cache.append(groups[root])
	_region_dirty = false
	EventBus.region_changed.emit(n)

func _find(parent: Array, i: int) -> int:
	while parent[i] != i:
		parent[i] = parent[parent[i]]
		i = parent[i]
	return i

func _footprints_touch(a: Dictionary, b: Dictionary) -> bool:
	# 上下左右贴边算连通，只碰一个角不算
	var gx := _axis_gap(int(a["gx"]), int(a["size"]), int(b["gx"]), int(b["size"]))
	var gy := _axis_gap(int(a["gy"]), int(a["size"]), int(b["gy"]), int(b["size"]))
	return (gx == 0 and gy < 0) or (gy == 0 and gx < 0) or (gx < 0 and gy < 0)

func _axis_gap(a0: int, asz: int, b0: int, bsz: int) -> int:
	if a0 + asz <= b0:
		return b0 - (a0 + asz)
	if b0 + bsz <= a0:
		return a0 - (b0 + bsz)
	return -1

func _scan_combos() -> void:
	layout_revision += 1
	if _region_dirty:
		_rebuild_regions()
	_combo_of.clear()
	_combo_flags.clear()
	_combo_members.clear()
	# 先算每个组合当前是否贴邻激活（成员足迹连通）。
	for c: Dictionary in ConfigDB.combos:
		var members := _combo_members_for(c)
		if not members.is_empty():
			_combo_flags[String(c["id"])] = true
			_combo_members[String(c["id"])] = members
	for i in buildings.size():
		_combo_of[int(buildings[i]["bid"])] = _calc_combo(i)

## 组合成员是否全部在场，且按足迹贴邻连通（BFS）。
## 同名建筑可能有多栋（如两间面馆），从每个成员各试一次起点，
## 收集每个覆盖全部所需 fid 的连通分量，所有有效街区都享受加成。
func _combo_members_for(combo: Dictionary, layout: Variant = null) -> Dictionary:
	return _layout_graph().combo_members(combo) if layout == null else LayoutGraph.new(layout).combo_members(combo)

func _combo_active(combo: Dictionary) -> bool:
	return not _combo_members_for(combo).is_empty()

## 只读的假想布局，不触发发现、奖励、暂停，也不改变寻路或存档。
func preview_placement(fid: String, gx: int, gy: int, moving_bid: int = -1) -> Dictionary:
	var error := placement_error(fid, gx, gy, moving_bid)
	var result := {"valid": error.is_empty(), "reason": error, "combos": [], "lost": [], "hints": [], "affected_bids": [], "income": 0, "before_income": 0}
	if not error.is_empty():
		return result
	var layout: Array = buildings.duplicate()
	var index := index_of_bid(moving_bid) if moving_bid >= 0 else layout.size()
	var candidate: Dictionary
	if moving_bid >= 0:
		candidate = buildings[index].duplicate(true)
		result["before_income"] = estimate_income(index)
	else:
		var f: Dictionary = ConfigDB.get_facility(fid)
		candidate = {"fid": fid, "bid": -1, "size": f["size"], "theme": f["theme"], "tag": f.get("tag", ""), "base_income": f["income"], "level": 1, "disabled_until": 0}
	candidate["gx"] = gx
	candidate["gy"] = gy
	if moving_bid >= 0:
		layout[index] = candidate
	else:
		layout.append(candidate)
	var graph = LayoutGraph.new(layout)
	var best := 1.0
	var affected := {}
	for combo: Dictionary in ConfigDB.combos:
		var members := graph.combo_members(combo)
		if members.has(index):
			best = maxf(best, float(combo.get("income_mult", 1.0)))
			result["combos"].append({"id": combo["id"], "name": combo["name"], "mult": float(combo.get("income_mult", 1.0)), "count": members.size(), "desc": combo.get("desc", "")})
			for member in members:
				if int(layout[member].get("bid", -1)) >= 0 and member != index:
					affected[int(layout[member]["bid"])] = true
		elif combo.get("fids", []).has(fid):
			var connected := graph.component(index, combo["fids"])
			var present := {}
			for member in connected:
				present[String(layout[member]["fid"])] = true
			var missing := PackedStringArray()
			for needed in combo["fids"]:
				if not present.has(needed):
					missing.append(String(ConfigDB.get_facility(String(needed)).get("name", needed)))
			result["hints"].append("%s：未连接 %s" % [combo["name"], "、".join(missing)])
		if moving_bid >= 0:
			var previous: Dictionary = _combo_members.get(String(combo["id"]), {})
			var lost := false
			for member in previous:
				if not members.has(member):
					lost = true
			if lost:
				result["lost"].append(String(combo["name"]))
	result["affected_bids"] = affected.keys()
	var region := graph.component(index, [], String(candidate["theme"]))
	var region_mult := 1.0
	for tier in REGION_TIERS:
		if region.size() >= int(tier["min"]):
			region_mult = float(tier["mult"])
			break
	result["income"] = _income_details(candidate, region_mult, best, layout)["amount"]
	return result

func _layout_component(layout: Array, start: int, fids: Array = [], theme: String = "") -> Dictionary:
	return LayoutGraph.new(layout).component(start, fids, theme)

func _calc_combo(i: int) -> float:
	if i < 0 or i >= buildings.size():
		return 1.0
	var self_fid := String(buildings[i]["fid"])
	var best := 1.0
	for c: Dictionary in ConfigDB.combos:
		var need: Array = c.get("fids", [])
		if not need.has(self_fid):
			continue
		if not _combo_flags.has(String(c["id"])):
			continue
		# 只有连通簇内的成员享受收入加成（同名但不相邻的不算）。
		if not _combo_members.get(String(c["id"]), {}).has(i):
			continue
		_discover(String(c["id"]), String(c["name"]))
		best = maxf(best, float(c.get("income_mult", 1.0)))
	return best

func _discover(id: String, title: String) -> void:
	if combos_found.has(id):
		return
	combos_found[id] = true
	EventBus.notice.emit("发现相性「%s」！这几栋贴在一起的店收入更高" % title)
	# 首次发现出报纸，由 HUD 排队展示并暂停。
	EventBus.news_paper.emit("发现相性「%s」" % title, "已收录进相性辞典")

func combo_mult_for(idx: int) -> float:
	if idx < 0 or idx >= buildings.size():
		return 1.0
	return float(_combo_of.get(int(buildings[idx]["bid"]), 1.0))

# ---------------------------------------------------------------- 区域职业加成（阶段 8）

## 居民站在对应主题区域里，两项属性各 +4（只进战力与检视，不加基础值）。
func _cell_near_footprint(cell: Vector2i, b: Dictionary, radius: int) -> bool:
	var s := int(b["size"])
	var dx := 0
	if cell.x < int(b["gx"]):
		dx = int(b["gx"]) - cell.x
	elif cell.x > int(b["gx"]) + s - 1:
		dx = cell.x - (int(b["gx"]) + s - 1)
	var dy := 0
	if cell.y < int(b["gy"]):
		dy = int(b["gy"]) - cell.y
	elif cell.y > int(b["gy"]) + s - 1:
		dy = cell.y - (int(b["gy"]) + s - 1)
	return maxi(dx, dy) <= radius

## 赛博秋叶原激活时，组合周边居民的娱乐衰减减半（只算连通簇成员）。
func fun_decay_scale(cell: Vector2i) -> float:
	if not _combo_flags.has("akihabara"):
		return 1.0
	for idx in _combo_members.get("akihabara", {}).keys():
		if _cell_near_footprint(cell, buildings[idx], 3):
			return 0.5
	return 1.0

## 法外狂徒激活时武器 -20%。
func weapon_price(wid: String) -> int:
	var w: Dictionary = ConfigDB.weapons.get(wid, {})
	var price := int(w.get("price", 0))
	if _combo_flags.has("outlaw"):
		var c := _combo_by_id("outlaw")
		price = int(round(float(price) * (1.0 - float(c.get("weapon_discount", 0.0)))))
	return price

## 黑客帝国激活时科技类委托耗时倍率。
func tech_gig_time_mult() -> float:
	if _combo_flags.has("matrix"):
		var c := _combo_by_id("matrix")
		return 1.0 - float(c.get("tech_gig_faster", 0.0))
	return 1.0

func _combo_by_id(cid: String) -> Dictionary:
	for c: Dictionary in ConfigDB.combos:
		if String(c["id"]) == cid:
			return c
	return {}

# ---------------------------------------------------------------- 存档

const _Save := preload("res://scripts/core/save_game.gd")

func has_save() -> bool:
	return _Save.exists()

func save_slot(quiet: bool = false) -> bool:
	var ok := _Save.write_state(to_state())
	if not ok:
		EventBus.notice.emit("存档失败：" + _Save.last_error)
	elif not quiet:
		EventBus.notice.emit("已存档")
	return ok

func load_slot(quiet: bool = false) -> bool:
	var data := _Save.read_state()
	if data.is_empty():
		return false
	if not from_state(data):
		return false
	if not quiet:
		EventBus.notice.emit("读档 · 第%d天" % day())
	return true

func new_game() -> void:
	_reset_play()
	# 起始布局由 start_town.json 配置；当前为空地开局，保留建造教学。
	money = 100000
	_setup_start_town()
	money = 5000
	_spawn_residents(8)
	_fill_gigs(board_capacity())
	_emit_world()
	session_started = true
	save_slot(true)
	EventBus.notice.emit("新游戏")

## 按 data/start_town.json 铺开局城镇（占格不重叠，留出走道）。
func _setup_start_town() -> void:
	for e: Dictionary in ConfigDB.start_town:
		build(String(e["fid"]), int(e["gx"]), int(e["gy"]))
	_scan_combos()

func to_state() -> Dictionary:
	var people: Array = []
	for r in residents:
		people.append(_resident_state(r))
	return {
		"v": _Save.CURRENT_VERSION,
		"rules": _Save.RULES,
		"money": money,
		"opening_cash": opening_cash,
		"history_start_day": history_start_day,
		"rep": rep,
		"star": star,
		"tick": tick,
		"speed": speed,
		"gigs_done": gigs_done,
		"bosses_killed": bosses_killed,
		"threats_handled": threats_handled,
		"last_threat_tick": last_threat_tick,
		"event_kind": event_kind,
		"event_name": event_name,
		"event_until": event_until,
		"next_rid": _next_rid,
		"next_bid": _next_bid,
		"next_gig_uid": _next_gig_uid,
		"intro_boss": _intro_boss_spawned,
		"low_sat_day": _low_sat_day,
		"rng_seed": str(rng.seed),
		"rng_state": str(rng.state),
		"combos_found": combos_found.duplicate(),
		"warehouse": warehouse.duplicate(),
		"junk": junk,
		"research": research.duplicate(true),
		"research_done": research_done.duplicate(),
		"unlocked_w": unlocked_w,
		"unlocked_h": unlocked_h,
		"t5_gigs_done": t5_gigs_done,
		"broke_days": _broke_days,
		"tutorial": _tutorial_done.duplicate(),
		"lifetime_income": lifetime_income,
		"ruins_cleared": ruins_cleared,
		"implants_installed": implants_installed,
		"achievements": _ach_done.duplicate(),
		"expansions": expansions,
		"buildings_moved": buildings_moved,
		"boss_kinds": boss_kinds_killed.duplicate(),
		"ruins": ruins.keys().map(func(c: Vector2i) -> Array: return [c.x, c.y]),
		"roads": roads.keys().map(func(c: Vector2i) -> Array: return [c.x, c.y]),
		"buildings": buildings.duplicate(true),
		"gig_board": gig_board.duplicate(true),
		"missions": missions.map(func(m: MissionRecord) -> Dictionary: return m.to_state()),
		"boss": boss.duplicate(true),
		"residents": people,
	}

func from_state(data: Dictionary) -> bool:
	var validated := _Save.migrate(data)
	if validated.is_empty():
		return false
	data = validated
	_reset_play()
	money = int(data.get("money", 5000))
	rep = int(data.get("rep", 0))
	star = clampi(int(data.get("star", 1)), 1, MAX_STAR)
	tick = int(data.get("tick", 0))
	opening_cash = int(data.get("opening_cash", money))
	history_start_day = int(data.get("history_start_day", day() + 1))
	speed = clampi(int(data.get("speed", 1)), 0, 3)
	gigs_done = int(data.get("gigs_done", 0))
	bosses_killed = int(data.get("bosses_killed", 0))
	threats_handled = maxi(bosses_killed, int(data.get("threats_handled", 0)))
	last_threat_tick = int(data.get("last_threat_tick", 0))
	event_kind = String(data.get("event_kind", ""))
	event_name = String(data.get("event_name", ""))
	event_until = int(data.get("event_until", 0))
	_next_rid = int(data.get("next_rid", 0))
	_next_bid = int(data.get("next_bid", 1))
	_next_gig_uid = int(data.get("next_gig_uid", 1))
	_intro_boss_spawned = bool(data.get("intro_boss", false))
	_low_sat_day = int(data.get("low_sat_day", 0))
	combos_found = data.get("combos_found", {}).duplicate()
	var raw_wh: Dictionary = data.get("warehouse", {})
	for wk in raw_wh.keys():
		warehouse[String(wk)] = int(raw_wh[wk])
	junk = int(data.get("junk", 0))
	for rk in data.get("research", {}).keys():
		var rr: Dictionary = data["research"][rk]
		var rids: Array = []
		for ridv in rr.get("rids", []):
			rids.append(int(ridv))
		research[String(rk)] = {"left": int(rr.get("left", 0)), "total": int(rr.get("total", 0)), "rids": rids}
	for dn in data.get("research_done", []):
		research_done.append(String(dn))
	unlocked_w = clampi(int(data.get("unlocked_w", GW)), GW, MAX_GW)
	unlocked_h = clampi(int(data.get("unlocked_h", GH)), GH, MAX_GH)
	t5_gigs_done = int(data.get("t5_gigs_done", 0))
	_broke_days = int(data.get("broke_days", 0))
	_tutorial_done.clear()
	for gid in data.get("tutorial", {}).keys():
		for goal in ConfigDB.tutorial_steps:
			if String(goal["id"]) == String(gid):
				_tutorial_done[String(gid)] = true
	lifetime_income = int(data.get("lifetime_income", 0))
	ruins_cleared = int(data.get("ruins_cleared", 0))
	implants_installed = int(data.get("implants_installed", 0))
	_ach_done.clear()
	for aid in data.get("achievements", {}).keys():
		_ach_done[String(aid)] = true
	expansions = int(data.get("expansions", 0))
	buildings_moved = int(data.get("buildings_moved", 0))
	_announced_pending = Vector2i.ZERO
	for bk in data.get("boss_kinds", {}).keys():
		boss_kinds_killed[String(bk)] = true
	for raw_c in data.get("ruins", []):
		ruins[Vector2i(int(raw_c[0]), int(raw_c[1]))] = true
	for raw_c in data.get("roads", []):
		roads[Vector2i(int(raw_c[0]), int(raw_c[1]))] = true
	for raw in data.get("buildings", []):
		if raw is Dictionary:
			buildings.append(_coerce_building(raw))
	for raw_g in data.get("gig_board", []):
		if raw_g is Dictionary:
			gig_board.append(raw_g.duplicate(true))
	for raw_m in data.get("missions", []):
		if raw_m is Dictionary:
			missions.append(MissionRecord.new(raw_m))
	var raw_boss = data.get("boss", {})
	if raw_boss is Dictionary:
		boss = raw_boss.duplicate(true)
		# 旧版会在攻击后重置倒计时，已造成损失的来袭不能再打一次。
		if not boss.is_empty() and not data.has("last_threat_tick"):
			var elapsed := maxi(0, int(boss["stay"]) - int(boss["left"]))
			last_threat_tick = maxi(0, tick - elapsed)
			var old_warning := 24 if boss.get("intro", false) else 3
			if _has_fid("netwatch_hub"):
				old_warning += 4
			if int(boss.get("intro_hits", 0)) > 0 or elapsed >= old_warning * TICKS_PER_HOUR:
				boss = {}
				threats_handled += 1
			else:
				boss["left"] = mini(int(boss["left"]), int(boss["attack_in"]))
				boss["attack_in"] = boss["left"]
				boss["stay"] = elapsed + int(boss["left"])
	for raw_r in data.get("residents", []):
		if raw_r is Dictionary:
			residents.append(_resident_from(raw_r))
	var seed_text := String(data.get("rng_seed", "20770531"))
	var state_text := String(data.get("rng_state", ""))
	rng.seed = int(seed_text) if seed_text.is_valid_int() else 20770531
	if state_text.is_valid_int():
		rng.state = int(state_text)
	_rebuild_walk_grid()
	for r in residents:
		if r.state != Resident.State.AWAY and r.target_bid >= 0 and index_of_bid(r.target_bid) < 0:
			r.target_bid = -1
			r.path.clear()
			r.state = Resident.State.IDLE
	_region_dirty = true
	_scan_combos()
	session_started = true
	_emit_world()
	return true

func _reset_play() -> void:
	_pause_reasons.clear()
	_pause_speed = 0
	EventBus.session_reset.emit()
	buildings.clear()
	residents.clear()
	gig_board.clear()
	missions.clear()
	boss = {}
	occupancy.clear()
	combos_found.clear()
	_combo_of.clear()
	warehouse.clear()
	junk = 0
	research.clear()
	research_done.clear()
	unlocked_w = GW
	unlocked_h = GH
	ruins.clear()
	roads.clear()
	t5_gigs_done = 0
	_complaints.clear()
	boss_kinds_killed.clear()
	money = 5000
	rep = 0
	star = 1
	tick = 0
	speed = 1
	gigs_done = 0
	bosses_killed = 0
	threats_handled = 0
	last_threat_tick = 0
	event_kind = ""
	event_name = ""
	event_until = 0
	_next_rid = 0
	_next_bid = 1
	_next_gig_uid = 1
	_intro_boss_spawned = false
	_low_sat_day = 0
	_broke_days = 0
	_tutorial_done.clear()
	lifetime_income = 0
	opening_cash = 5000
	history_start_day = 1
	ruins_cleared = 0
	implants_installed = 0
	_ach_done.clear()
	expansions = 0
	buildings_moved = 0
	_announced_pending = Vector2i.ZERO
	_accum = 0.0
	_region_dirty = true
	_graph = null
	_rebuild_walk_grid()

func _emit_world() -> void:
	EventBus.money_changed.emit(money)
	EventBus.rep_changed.emit(rep, star)
	EventBus.speed_changed.emit(speed)
	EventBus.board_changed.emit()
	EventBus.boss_changed.emit()
	EventBus.time_changed.emit(day(), period())

func _coerce_building(raw: Dictionary) -> Dictionary:
	return BuildingRecord.new(raw).to_state()

func _resident_state(r) -> Dictionary:
	var path_out: Array = []
	for c in r.path:
		path_out.append([int(c.x), int(c.y)])
	return {
		"id": int(r.id),
		"rname": String(r.rname),
		"job_id": String(r.job_id),
		"job_name": String(r.job_name),
		"power_key": String(r.power_key),
		"color": r.color.to_html(false),
		"pos": [r.pos.x, r.pos.y],
		"cell": [int(r.cell.x), int(r.cell.y)],
		"path": path_out,
		"state": int(r.state),
		"timer": int(r.timer),
		"target_bid": int(r.target_bid),
		"needs": r.needs.duplicate(),
		"stats": r.stats.duplicate(),
		"level": int(r.level),
		"xp": int(r.xp),
		"injured_until": int(r.injured_until),
		"weapon_id": String(r.weapon_id),
		"implants": r.implants.duplicate(true),
		"boss_acc": int(r.boss_acc),
		"unhappy_days": int(r.unhappy_days),
	}

func _resident_from(d: Dictionary):
	var r := Resident.new()
	r.id = int(d.get("id", 0))
	r.rname = String(d.get("rname", "?"))
	r.job_id = String(d.get("job_id", ""))
	r.job_name = String(d.get("job_name", ""))
	r.power_key = String(d.get("power_key", "combat"))
	r.color = Color.from_string("#" + String(d.get("color", "ffffff")).trim_prefix("#"), Color.WHITE)
	var pos: Array = d.get("pos", [0, 0])
	r.pos = Vector2(float(pos[0]), float(pos[1]))
	var cell: Array = d.get("cell", [0, 0])
	r.cell = Vector2i(int(cell[0]), int(cell[1]))
	r.path.clear()
	for step in d.get("path", []):
		r.path.append(Vector2i(int(step[0]), int(step[1])))
	r.state = int(d.get("state", Resident.State.IDLE))
	r.timer = int(d.get("timer", 0))
	r.target_bid = int(d.get("target_bid", -1))
	var needs: Dictionary = d.get("needs", {})
	for k in r.needs.keys():
		r.needs[k] = float(needs.get(k, r.needs[k]))
	var stats: Dictionary = d.get("stats", {})
	for k2 in r.stats.keys():
		r.stats[k2] = int(stats.get(k2, r.stats[k2]))
	r.level = int(d.get("level", 1))
	r.xp = int(d.get("xp", 0))
	r.injured_until = int(d.get("injured_until", 0))
	r.weapon_id = String(d.get("weapon_id", ""))
	r.implants = {}
	var raw_im: Dictionary = d.get("implants", {})
	for slot in raw_im.keys():
		var rec: Dictionary = raw_im[slot]
		if rec is Dictionary:
			r.implants[String(slot)] = {"id": String(rec.get("id", ""))}
	r.boss_acc = int(d.get("boss_acc", 0))
	r.unhappy_days = int(d.get("unhappy_days", 0))
	_refresh_passive_state(r)
	return r

# ---------------------------------------------------------------- 经济

func add_money(v: int) -> void:
	money += v
	if v > 0:
		lifetime_income += v
	EventBus.money_changed.emit(money)

func add_rep(v: int) -> void:
	rep = maxi(0, rep + v)
	EventBus.rep_changed.emit(rep, star)
	# 4 星起把声望也算进门槛，所以涨声望时要重新判定。
	if v > 0:
		_recalc_star()

func period_mult(theme: String, tag: String) -> float:
	return EconomyRules.period_mult(self, theme, tag)

func event_mult(theme: String, tag: String = "") -> float:
	return EconomyRules.event_mult(self, theme, tag)

func level_mult(level: int) -> float:
	return EconomyRules.level_mult(self, level)

func estimate_income(idx: int) -> int:
	return int(income_breakdown(idx).get("amount", 0))

func income_breakdown(idx: int, level_override: int = -1) -> Dictionary:
	if idx < 0 or idx >= buildings.size():
		return {}
	var b: Dictionary = buildings[idx]
	if level_override > 0:
		b = b.duplicate()
		b["level"] = level_override
	return _income_details(b, region_mult_for(idx), combo_mult_for(idx), buildings)

## 显示、预览和真实消费共用这一套倍率，避免解释与结算不一致。
func _income_details(b: Dictionary, region: float, combo: float, layout: Array) -> Dictionary:
	return EconomyRules._income_details(self, b, region, combo, layout)

func payout(r, idx: int) -> int:
	var amount := estimate_income(idx)
	# 地下赌场：单次消费收入在 0.3–3 倍之间随机。
	if String(buildings[idx]["fid"]) == "underground_casino" and amount > 0:
		amount = int(round(float(amount) * rng.randf_range(0.3, 3.0)))
	if amount > 0:
		add_money(amount)
	var b: Dictionary = buildings[idx]
	b["today_visits"] += 1
	b["today_income"] += amount
	b["visits"] = int(b["visits"]) + 1
	b["income_acc"] = int(b.get("income_acc", 0)) + amount
	var sat: Dictionary = b.get("satisfy", {})
	var bonus := 6.0 if _near_fid(b, "neon_mushroom", 2) else 0.0
	for k in sat.keys():
		if r.needs.has(k):
			r.needs[k] = minf(100.0, float(r.needs[k]) + Resident.RESTORE * float(sat[k]) + bonus)
	if amount > 0:
		EventBus.payout.emit(Vector2(int(b["gx"]) + int(b["size"]) * 0.5, int(b["gy"]) + int(b["size"]) * 0.5), amount)
	if int(b["visits"]) % 12 == 0:
		add_rep(apply_rep_mult(1, graffiti_rep_mult()))
	return amount

func _aura_mult(b: Dictionary) -> float:
	if String(b["theme"]) == "deco":
		return 1.0
	return 1.05 if _near_fid(b, "biolum_tree", 2) else 1.0

func _near_fid(b: Dictionary, fid: String, radius: int, layout: Variant = null) -> bool:
	return EconomyRules._near_fid(self, b, fid, radius, layout)

func _chebyshev(a: Dictionary, b: Dictionary) -> int:
	return EconomyRules._chebyshev(self, a, b)

func _has_fid(fid: String) -> bool:
	for b in buildings:
		if String(b["fid"]) == fid:
			return true
	return false

## 正常营业的某类建筑数量。被黑入或受损的不算。
func count_open_fid(fid: String) -> int:
	var n := 0
	for b in buildings:
		if String(b.get("fid", "")) != fid:
			continue
		if is_hacked(b) or bool(b.get("damaged", false)):
			continue
		n += 1
	return n

## 数据交易所：每栋让委托战力 +5%，最多 +15%。
func intel_power_mult() -> float:
	return 1.0 + minf(0.15, 0.05 * float(count_open_fid("data_broker")))

## 涂鸦墙：每栋让获得的声望 +2%，最多 +10%。
func graffiti_rep_mult() -> float:
	return 1.0 + minf(0.10, 0.02 * float(count_open_fid("graffiti_wall")))

## 正数声望乘倍率。有涂鸦墙时向上取整，一栋墙也能让结算数字变大。
func apply_rep_mult(base: int, mult: float) -> int:
	if base <= 0:
		return int(round(float(base) * mult))
	var scaled := float(base) * mult
	if graffiti_rep_mult() > 1.001:
		return int(ceil(scaled - 0.0001))
	return int(round(scaled))

## 统计带某个 tag 且正常营业的建筑数量。
func count_tag(tag: String) -> int:
	var n := 0
	for b in buildings:
		if String(b.get("tag", "")) != tag:
			continue
		if is_hacked(b) or bool(b.get("damaged", false)):
			continue
		n += 1
	return n

## 住所让居民需求衰减变慢。每栋 -12%，最多减到 55%。
## 对应豪华公寓「居民满意度提升」的设计。
func decay_scale() -> float:
	return maxf(0.55, 1.0 - 0.12 * float(count_tag("rest")))

# ---------------------------------------------------------------- 居民

func _spawn_residents(count: int) -> void:
	# 人数上限（阶段 10）：min(100, 8 + (星级 - 1) × 10)。
	count = mini(count, maxi(0, resident_cap() - residents.size()))
	if count <= 0:
		EventBus.notice.emit("街区人口到上限了，得先升星")
		return
	for i in count:
		var r := Resident.new()
		var seq := _next_rid   # 用全局序号而非局部 i，否则人口涌入会生成同名同职业的重复居民
		r.id = _next_rid
		_next_rid += 1
		r.rname = RESIDENT_NAMES[seq % RESIDENT_NAMES.size()]
		if seq >= RESIDENT_NAMES.size():
			r.rname += "·%d" % (seq / RESIDENT_NAMES.size() + 1)
		var job: Dictionary = ConfigDB.job_list[seq % ConfigDB.job_list.size()]
		r.job_id = String(job["id"])
		r.job_name = String(job["name"])
		r.power_key = String(job["power"])
		var bias: Dictionary = job.get("bias", {})
		for k in r.stats.keys():
			r.stats[k] = clampi(rng.randi_range(14, 24) + int(bias.get(k, 0)), 1, 100)
		r.color = Color.from_string(String(job.get("color", "#ffffff")), Color.WHITE)
		r.color = r.color.lightened(0.08 * float(seq % 3))
		_refresh_passive_state(r)
		r.cell = random_walkable()
		r.pos = Vector2(r.cell)
		for k in r.needs.keys():
			r.needs[k] = rng.randf_range(55.0, 92.0)
		residents.append(r)

func resident_by_id(rid: int):
	for r in residents:
		if int(r.id) == rid:
			return r
	return null

func resident_path(from: Vector2i, to: Vector2i) -> Array:
	if not in_bounds(from.x, from.y) or not is_walkable(to):
		return []
	return astar.get_id_path(from, to)

func approach_cell(idx: int, from: Vector2i) -> Vector2i:
	var route := approach_path(idx, from)
	return Vector2i(route[-1]) if not route.is_empty() else Vector2i(-1, -1)

## 按实际可达路径选择入口；直线最近的入口可能隔着一堵建筑墙。
func approach_path(idx: int, from: Vector2i) -> Array:
	if idx < 0 or idx >= buildings.size():
		return []
	return navigation.approach(self, buildings[idx], from)

func approach_distance(idx: int, origin: Vector2i) -> int:
	if idx < 0 or idx >= buildings.size():
		return 0
	return navigation.distance(self, buildings[idx], origin)

func _set_walk_solid(cell: Vector2i, solid: bool) -> void:
	if astar.is_point_solid(cell) != solid:
		astar.set_point_solid(cell, solid)
		navigation.invalidate()

func dist_to_building(from: Vector2i, idx: int) -> int:
	var b: Dictionary = buildings[idx]
	var s := int(b["size"])
	var best := 99999
	for y in range(int(b["gy"]), int(b["gy"]) + s):
		for x in range(int(b["gx"]), int(b["gx"]) + s):
			best = mini(best, absi(x - from.x) + absi(y - from.y))
	return best

func battle_power(r, key: String, _vs_boss: bool = false) -> int:
	return r.power(key) + r.weapon_power(key)

func _team_has_passive(rids: Array, pid: String) -> bool:
	for rid in rids:
		var r = resident_by_id(int(rid))
		if r != null and r.has_passive(pid):
			return true
	return false

func _grant_xp(r, amount: int) -> void:
	if r.level >= MAX_RESIDENT_LEVEL:
		r.xp = 0
		return
	r.xp += maxi(0, amount)
	while r.level < MAX_RESIDENT_LEVEL and r.xp >= 30 * r.level:
		r.xp -= 30 * r.level
		r.level += 1
		var growth: Dictionary = ConfigDB.jobs[r.job_id]["growth"]
		for stat in growth:
			r.stats[stat] = mini(100, int(r.stats[stat]) + int(growth[stat]))
		EventBus.notice.emit("%s 升到 Lv%d" % [r.rname, r.level])
	if r.level == MAX_RESIDENT_LEVEL:
		r.xp = 0

func _refresh_passive_state(r) -> void:
	r.speed_mult = 1.0

func can_change_job(rid: int) -> bool:
	var r = resident_by_id(rid)
	return r != null and star >= JOB_CHANGE_STAR and money >= JOB_CHANGE_COST \
		and r.state != Resident.State.AWAY and not r.injured(tick)

func change_job(rid: int, new_job_id: String) -> bool:
	if not can_change_job(rid):
		return false
	var r = resident_by_id(rid)
	var job: Dictionary = ConfigDB.jobs.get(new_job_id, {})
	if job.is_empty() or new_job_id == r.job_id:
		return false
	add_money(-JOB_CHANGE_COST)
	r.job_id = new_job_id
	r.job_name = String(job["name"])
	r.power_key = String(job["power"])
	r.color = Color.from_string(String(job["color"]), Color.WHITE)
	_refresh_passive_state(r)
	EventBus.notice.emit("%s 转职成了「%s」" % [r.rname, r.job_name])
	return true

func can_buy_weapon(wid: String) -> bool:
	var w: Dictionary = ConfigDB.weapons.get(wid, {})
	if w.is_empty() or star < int(w["star"]):
		return false
	if not weapon_shop_available(w):
		return false
	return money >= weapon_price(wid)

func buy_weapon(wid: String) -> bool:
	if not can_buy_weapon(wid):
		return false
	var w: Dictionary = ConfigDB.weapons[wid]
	add_money(-weapon_price(wid))
	warehouse[wid] = int(warehouse.get(wid, 0)) + 1
	EventBus.notice.emit("购入「%s」，已入库" % String(w["name"]))
	return true

## 装备：仓库 -1；旧武器退回仓库。每人 1 件。
func equip_weapon(rid: int, wid: String) -> bool:
	var r = resident_by_id(rid)
	if r == null or r.state == Resident.State.AWAY or not ConfigDB.weapons.has(wid) or int(warehouse.get(wid, 0)) <= 0:
		return false
	if String(r.weapon_id) != "":
		warehouse[String(r.weapon_id)] = int(warehouse.get(String(r.weapon_id), 0)) + 1
	warehouse[wid] = int(warehouse.get(wid, 0)) - 1
	r.weapon_id = wid
	EventBus.notice.emit("%s 装备了「%s」" % [String(r.rname), String(ConfigDB.weapons[wid]["name"])])
	return true

func unequip_weapon(rid: int) -> bool:
	var r = resident_by_id(rid)
	if r == null or r.state == Resident.State.AWAY or String(r.weapon_id) == "":
		return false
	warehouse[String(r.weapon_id)] = int(warehouse.get(String(r.weapon_id), 0)) + 1
	var nm := String(ConfigDB.weapons[String(r.weapon_id)].get("name", ""))
	r.weapon_id = ""
	EventBus.notice.emit("%s 卸下了「%s」" % [String(r.rname), nm])
	return true

# ---------------------------------------------------------------- 义体（阶段 5）

## 购买渠道：义体改装店（任意稀有度）或二手义体摊（仅 ★★ 及以下）。
func can_buy_implant(wid: String) -> bool:
	var cw: Dictionary = ConfigDB.cyberware.get(wid, {})
	if cw.is_empty() or star < int(cw["star"]):
		return false
	if not _has_fid("cyberware_shop") and not _has_fid("used_cyber_stall"):
		return false
	if not _has_fid("cyberware_shop") and int(cw["rarity"]) > 2:
		return false
	return money >= int(cw["price"])

func buy_implant(wid: String) -> bool:
	if not can_buy_implant(wid):
		return false
	var cw: Dictionary = ConfigDB.cyberware[wid]
	add_money(-int(cw["price"]))
	warehouse[wid] = int(warehouse.get(wid, 0)) + 1
	EventBus.notice.emit("购入义体「%s」，已入库" % String(cw["name"]))
	return true

## 三槽义体免费安装与替换，替换件返回仓库。
func can_install_implant(rid: int, wid: String) -> bool:
	var r = resident_by_id(rid)
	var cw: Dictionary = ConfigDB.cyberware.get(wid, {})
	return r != null and not cw.is_empty() and r.state != Resident.State.AWAY \
		and int(warehouse.get(wid, 0)) > 0

func install_implant(rid: int, wid: String) -> bool:
	if not can_install_implant(rid, wid):
		return false
	var r = resident_by_id(rid)
	var slot := String(ConfigDB.cyberware[wid]["slot"])
	if r.implants.has(slot):
		var previous := String(r.implants[slot]["id"])
		warehouse[previous] = int(warehouse.get(previous, 0)) + 1
	warehouse[wid] = int(warehouse[wid]) - 1
	r.implants[slot] = {"id": wid}
	implants_installed += 1
	EventBus.notice.emit("%s 安装了「%s」" % [r.rname, ConfigDB.cyberware[wid]["name"]])
	return true

func unequip_implant(rid: int, slot: String) -> bool:
	var r = resident_by_id(rid)
	if r == null or r.state == Resident.State.AWAY or not r.implants.has(slot):
		return false
	var wid := String(r.implants[slot]["id"])
	warehouse[wid] = int(warehouse.get(wid, 0)) + 1
	r.implants.erase(slot)
	return true

func _award_implant_drop() -> void:
	var pool: Array = []
	for cw: Dictionary in ConfigDB.cyberware_list:
		if star >= int(cw["star"]):
			pool.append(cw)
	if pool.is_empty():
		return
	var cw: Dictionary = pool[rng.randi_range(0, pool.size() - 1)]
	var wid := String(cw["id"])
	warehouse[wid] = int(warehouse.get(wid, 0)) + 1
	EventBus.notice.emit("缴获义体「%s」，已入库" % String(cw["name"]))

func _award_junk(n: int) -> void:
	junk += n

## 赠礼：1 个赛博垃圾，抬高该居民三项需求。
func gift(rid: int) -> bool:
	var r = resident_by_id(rid)
	if r == null or junk < 1:
		return false
	junk -= 1
	for k in r.needs.keys():
		r.needs[k] = minf(100.0, float(r.needs[k]) + 25.0)
	EventBus.notice.emit("送了一份赛博垃圾给 %s，街坊心情好了点" % String(r.rname))
	return true

func _warn_satisfaction() -> void:
	if residents.is_empty() or _low_sat_day == day():
		return
	if _avg_satisfaction() < 40.0:
		_low_sat_day = day()
		EventBus.notice.emit("居民在抱怨，缺吃的、缺玩的，或者该去诊所了")

# ---------------------------------------------------------------- 压力与后果（阶段 A）

## 平均满意度（0–100）。
func _avg_satisfaction() -> float:
	if residents.is_empty():
		return 0.0
	var s := 0.0
	for r in residents:
		s += r.satisfaction()
	return s / float(residents.size())

## 居民情绪结算：满意度 <35 累加不满天数，≥45 清零；满 3 天搬走。
## 开局前 5 天是宽限期，别让新玩家还没学会就被搬空。
func _morning_mood() -> void:
	if day() <= 5:
		return
	var leaving: Array = []
	for r in residents:
		if r.state == Resident.State.AWAY:
			continue
		var sat: float = r.satisfaction()
		if sat < 35.0:
			r.unhappy_days = int(r.unhappy_days) + 1
		elif sat >= 45.0:
			r.unhappy_days = 0
		if int(r.unhappy_days) == UNHAPPY_LEAVE - 1:
			EventBus.notice.emit("%s 在收拾行李：街区缺吃缺玩，再不改善就要搬走了" % String(r.rname))
		elif int(r.unhappy_days) >= UNHAPPY_LEAVE:
			leaving.append(int(r.id))
	for rid in leaving:
		var rr = resident_by_id(int(rid))
		if rr == null or rr.state == Resident.State.AWAY:
			continue
		residents.erase(rr)
		EventBus.notice.emit("%s 搬离了街区（长期不满）· 人口 -1" % String(rr.rname))
		EventBus.news_paper.emit("有人走了", "%s 收拾行李离开了 · 把吃的玩的补上才留得住人" % String(rr.rname))
	_refresh_complaints()

## 破产：声望流失，连续 3 天没钱就抵押最便宜的建筑还债。
func _check_bankruptcy() -> void:
	if money > 0:
		_broke_days = 0
		return
	_broke_days += 1
	add_rep(-BROKE_REP_PENALTY)
	if _broke_days >= BROKE_SELL_DAYS:
		_broke_days = 0
		_seize_cheapest_building()
	else:
		EventBus.news_paper.emit("资金见底",
			"声望 -%d · 再 %d 天还不上钱，就得拿建筑抵债" % [BROKE_REP_PENALTY, BROKE_SELL_DAYS - _broke_days])

## 抵押最便宜的建筑（收入最低那栋），返还半价现金。
func _seize_cheapest_building() -> void:
	if buildings.is_empty():
		return
	var pick := -1
	var lowest := 1 << 30
	for i in buildings.size():
		var inc := int(buildings[i].get("base_income", 0))
		if inc < lowest:
			lowest = inc
			pick = i
	if pick < 0:
		return
	var b: Dictionary = buildings[pick]
	var refund := maxi(50, int(float(ConfigDB.get_facility(String(b["fid"])).get("cost", 0)) * 0.5))
	var nm := String(b["name"])
	remove_bid(int(b["bid"]), false, false)
	add_money(refund)
	EventBus.news_paper.emit("抵押「%s」" % nm, "还不上钱只能拿它抵债 · 回收 €%d" % refund)

## 口碑迁入：每 4 天一次，满意度与声望够高就有人主动搬来（补上"做好就有回报"的正循环）。
func _natural_immigration() -> void:
	if residents.is_empty() and resident_cap() > 0:
		_spawn_residents(1)
		EventBus.notice.emit("新居民搬进了空街区，可以重新营业了")
		return
	if day() <= 1 or day() % IMMIGRATION_DAYS != 0:
		return
	if residents.size() >= resident_cap():
		return
	if _avg_satisfaction() < 60.0 or rep < IMMIGRATION_REP:
		return
	var before := residents.size()
	_spawn_residents(1)
	if residents.size() > before:
		EventBus.notice.emit("街区口碑传开了，有人主动搬进来（人口 +1）")

# ---------------------------------------------------------------- 委托

# ---------------------------------------------------------------- 新手引导（阶段 B）

## 目标判定值：data/tutorial.json 的 check 字段 → 当前进度。
func _goal_value(check: String) -> float:
	match check:
		"buildings":
			return float(buildings.size())
		"visits":
			var best := 0
			for b in buildings:
				best = maxi(best, int(b.get("visits", 0)))
			return float(best)
		"combos":
			return float(combos_found.size())
		"gigs":
			return float(gigs_done)
		"street_supper", "night_market":
			return 1.0 if _combo_flags.has(check) else 0.0
		"moves":
			return float(buildings_moved)
		"food_buildings", "health_buildings":
			var need := "hunger" if check == "food_buildings" else "health"
			var count := 0
			for b in buildings:
				if float(b.get("satisfy", {}).get(need, 0.0)) > 0.0 and not is_hacked(b):
					count += 1
			return float(count)
		"satisfaction":
			return _avg_satisfaction()
		"handled":
			return float(threats_handled)
		"bosses":
			return float(bosses_killed)
		"star":
			return float(star)
		"residents":
			return float(residents.size())
		"expansions":
			return float(expansions)
		_:
			return 0.0

## 当前目标（第一个未完成项）；全部完成返回空字典。
func current_goal() -> Dictionary:
	for st in ConfigDB.tutorial_steps:
		if not _tutorial_done.has(String(st["id"])):
			return st
	return {}

## 引导进度（已完成, 总数）。
func goal_progress() -> Vector2i:
	return Vector2i(_tutorial_done.size(), ConfigDB.tutorial_steps.size())

## 顺序推进：当前目标达成才继续检查下一个（可连锁，例如一口气建满 3 栋）。
func _check_tutorial() -> void:
	var st := current_goal()
	if st.is_empty():
		return
	if _goal_value(String(st.get("check", ""))) >= float(st.get("n", 1)):
		_tutorial_done[String(st["id"])] = true
		EventBus.notice.emit("✓ 目标完成：%s" % String(st["text"]))
		EventBus.goal_changed.emit()
		_check_tutorial()

# ---------------------------------------------------------------- 成就（阶段 C）

## 成就判定值：data/achievements.json 的 check 字段 → 当前进度。
func _ach_value(check: String) -> float:
	match check:
		"lifetime_income":
			return float(lifetime_income)
		"buildings":
			return float(buildings.size())
		"combos":
			return float(combos_found.size())
		"bosses":
			return float(bosses_killed)
		"legends":
			var n := 0
			for fid in LEGENDARY_FIDS:
				if _has_fid(String(fid)):
					n += 1
			return float(n)
		"residents":
			return float(residents.size())
		"star":
			return float(star)
		"research":
			return float(research_done.size())
		"implants":
			return float(implants_installed)
		"gigs":
			return float(gigs_done)
		"money":
			return float(money)
		"maxed":
			return float(maxed_building_count())
		"ruins":
			return float(ruins_cleared)
		"expansions":
			return float(expansions)
		_:
			return 0.0

## 成就进度（当前, 目标），给成就页显示用。
func achievement_progress(a: Dictionary) -> Vector2:
	var need := maxf(1.0, float(a.get("n", 1)))
	return Vector2(minf(_ach_value(String(a.get("check", ""))), need), need)

func achievement_unlocked(id: String) -> bool:
	return _ach_done.has(id)

func achievement_unlocked_count() -> int:
	return _ach_done.size()

## 全部成就都检查（不像引导那样按顺序）。
func _check_achievements() -> void:
	for a in ConfigDB.achievements:
		var aid := String(a["id"])
		if _ach_done.has(aid):
			continue
		if _ach_value(String(a.get("check", ""))) < float(a.get("n", 1)):
			continue
		_ach_done[aid] = true
		var pay := int(a.get("money", 0))
		var rp := int(a.get("rep", 0))
		if pay > 0:
			add_money(pay)
		if rp > 0:
			add_rep(rp)
		EventBus.achievement_unlocked.emit(aid, String(a["name"]), String(a["desc"]), pay, rp)
		EventBus.notice.emit("🏆 成就达成「%s」· %s" % [String(a["name"]), String(a["desc"])])

# ---------------------------------------------------------------- 城市扩张：征地（阶段 D）

## 星级决定"土地上限"，但不再自动占地：玩家要在「扩张」页花钱征地，
## 新征到的格子全是废墟，清完才能盖楼 —— 扩张的产出就是"可放置建筑物的格子变多"。
const EXPAND_STEP := 2
const EXPAND_COST_BASE := 1200
const EXPAND_COST_GROWTH := 1.35

## 土地上限（由星级决定：开局 20×15，偶数星 +4 列、奇数星 +4 行）。
func land_cap() -> Vector2i:
	return _target_unlock()

## 还能征多少格（列 / 行）。
func pending_land() -> Vector2i:
	var cap := _target_unlock()
	return Vector2i(maxi(0, cap.x - unlocked_w), maxi(0, cap.y - unlocked_h))

## 下一次征地价格（每征一次涨 35%）。
func expand_cost() -> int:
	return int(round(float(EXPAND_COST_BASE) * pow(EXPAND_COST_GROWTH, float(expansions))))

## 本次征地能拿到几格（受上限约束）。
func expand_step_size(axis: String) -> int:
	if axis not in ["x", "y"]:
		return 0
	var p := pending_land()
	return mini(EXPAND_STEP, p.x if axis == "x" else p.y)

func expand_area(axis: String) -> int:
	return expand_step_size(axis) * (unlocked_h if axis == "x" else unlocked_w)

func can_expand(axis: String) -> bool:
	return expand_step_size(axis) > 0 and money >= expand_cost()

## 征地：增加可放置格数（新格子是废墟，需清理）。
func expand_land(axis: String) -> bool:
	var step := expand_step_size(axis)
	if step <= 0 or money < expand_cost():
		return false
	var cost := expand_cost()
	var old_w := unlocked_w
	var old_h := unlocked_h
	if axis == "x":
		unlocked_w = mini(MAX_GW, unlocked_w + step)
	else:
		unlocked_h = mini(MAX_GH, unlocked_h + step)
	var gained := 0
	for y in unlocked_h:
		for x in unlocked_w:
			if x < old_w and y < old_h:
				continue
			ruins[Vector2i(x, y)] = true
			gained += 1
	_rebuild_walk_grid()
	_reindex_occupancy()
	_region_dirty = true
	_scan_combos()
	expansions += 1
	_announced_pending = pending_land()
	add_money(-cost)
	EventBus.notice.emit("征得 %d 格土地（%s）· 全是废墟，清完才能盖楼" % [
		gained, "东扩" if axis == "x" else "南扩"])
	EventBus.region_changed.emit(expansions)
	return true

## 土地账本：给「扩张」页显示用。
func land_stats() -> Dictionary:
	var free_cells := 0
	var blockers := 0
	for y in unlocked_h:
		for x in unlocked_w:
			var c := Vector2i(x, y)
			if bid_at(c) >= 0 or ruins.has(c) or roads.has(c):
				blockers += 1
			else:
				free_cells += 1
	var cap := _target_unlock()
	return {
		"unlocked": unlocked_w * unlocked_h,
		"free": free_cells,
		"blockers": blockers,
		"ruins": ruins.size(),
		"cap": cap.x * cap.y,
		"cap_w": cap.x, "cap_h": cap.y,
		"pending": pending_land(),
		"expansions": expansions,
	}

## 一次清完全部废墟（钱够多少清多少），返回清理格数。
func clear_all_ruins() -> int:
	if ruins.is_empty() or money < RUIN_CLEAR_COST:
		return 0
	var cells: Array = ruins.keys()
	var cleared := 0
	for c in cells:
		if money < RUIN_CLEAR_COST:
			break
		if clear_ruin(c):
			cleared += 1
	_region_dirty = true
	_scan_combos()
	return cleared

func _fill_gigs(target: int) -> void:
	MissionService._fill_gigs(self, target)

func can_send(rid: int) -> bool:
	return MissionService.can_send(self, rid)

func _clean_team(rids: Array) -> Array:
	return MissionService._clean_team(self, rids)

func team_power(rids: Array, key: String, vs_boss: bool = false) -> int:
	return MissionService.team_power(self, rids, key, vs_boss)

func gig_team_power(rids: Array, key: String) -> int:
	return MissionService.gig_team_power(self, rids, key)

func team_names(rids: Array) -> String:
	return MissionService.team_names(self, rids)

func team_reward_mult(rids: Array) -> float:
	return MissionService.team_reward_mult(self, rids)

func team_rep_mult(rids: Array) -> float:
	return MissionService.team_rep_mult(self, rids)

func _grant_team_xp(rids: Array, amount: int) -> void:
	MissionService._grant_team_xp(self, rids, amount)

func grade_text(ratio: float) -> String:
	return MissionService.grade_text(self, ratio)

func dispatch_gig(uid: int, rids: Array) -> bool:
	return MissionService.dispatch_gig(self, uid, rids)

func _tick_missions() -> void:
	MissionService._tick_missions(self)

func _resolve_mission(m: MissionRecord) -> void:
	MissionService._resolve_mission(self, m)

func _resolve_gig(rids: Array, gig: Dictionary) -> void:
	MissionService._resolve_gig(self, rids, gig)

func _hurt_team(rids: Array, chance: float, ticks: int, with_job_passive: bool = true) -> void:
	MissionService._hurt_team(self, rids, chance, ticks, with_job_passive)

func building_star_req(fid: String) -> int:
	var base := ConfigDB.star_requirement(fid)
	for rid2 in research_done:
		var line: Dictionary = ConfigDB.research_lines.get(String(rid2), {})
		if String(line.get("unlocks", "")) == fid:
			return maxi(1, base - 1)
	return base

## 研究槽：研究实验室 ×2（正式规则）+ 秘密服务器 ×1（美术冻结期间的过渡，见注释）。
func research_slots() -> int:
	return ResearchService.research_slots(self)

func research_speed_mult() -> float:
	return ResearchService.research_speed_mult(self)

func active_research_count() -> int:
	return ResearchService.active_research_count(self)

func _free_tech_residents(max: int) -> Array:
	return ResearchService._free_tech_residents(self, max)

func can_start_research(line_id: String) -> bool:
	return ResearchService.can_start_research(self, line_id)

func start_research(line_id: String) -> bool:
	return ResearchService.start_research(self, line_id)

func _tick_research() -> void:
	ResearchService._tick_research(self)

func can_recycle_junk() -> bool:
	return _has_fid("hack_bench") and junk >= 1

func recycle_junk() -> bool:
	if not can_recycle_junk():
		return false
	junk -= 1
	add_money(JUNK_SELL_PRICE)
	EventBus.notice.emit("出售赛博废品 · €%d" % JUNK_SELL_PRICE)
	return true

func boss_busy() -> bool:
	for m in missions:
		if String(m["kind"]) == "boss":
			return true
	return false

func _try_intro_boss() -> void:
	if _intro_boss_spawned or not boss.is_empty() or boss_busy():
		return
	if buildings.is_empty():
		return
	if gigs_done < 1 or ConfigDB.bosses.is_empty():
		return
	_intro_boss_spawned = true
	_spawn_boss(ConfigDB.bosses[0], BOSS_INTRO_GRACE_HOURS, true)

func _try_random_boss() -> void:
	if not _intro_boss_spawned or gigs_done < 1 or buildings.is_empty() or tick - last_threat_tick < BOSS_INTERVAL:
		return
	if not boss.is_empty() or boss_busy() or ConfigDB.bosses.is_empty():
		return
	if rng.randf() > 0.5:
		return
	_spawn_boss(ConfigDB.bosses[rng.randi_range(0, ConfigDB.bosses.size() - 1)])

func _spawn_boss(src: Dictionary, grace_hours: int = BOSS_GRACE_HOURS, intro: bool = false) -> void:
	boss = src.duplicate(true)
	last_threat_tick = tick
	if _has_fid("netwatch_hub"):
		grace_hours += 4
	boss["attack_in"] = grace_hours * TICKS_PER_HOUR
	boss["left"] = boss["attack_in"]
	boss["stay"] = boss["left"]
	boss["target_bid"] = _random_building_bid()
	if intro:
		boss["intro"] = true
		boss["power"] = BOSS_INTRO_POWER
	var kind := String(boss.get("kind", ""))
	# 故障体战力开局随机，玩家看到的是区间而非真值 → 只能保守派最强队。
	# 记下基准值，boss_power_text() 要用它算区间（不能用随机后的结果）。
	if kind == "glitch":
		var base := int(boss["power"])
		boss["power_base"] = base
		boss["power"] = int(round(float(base) * rng.randf_range(0.6, 1.5)))
	if intro:
		intro_warning = true
		pause_for("intro")
		EventBus.intro_boss.emit(String(boss["name"]), grace_hours, int(boss["power"]))
	else:
		EventBus.notice.emit("赛博精神病「%s」闯进街区了，%d 小时后动手 · 去威胁栏派人" % [
			String(boss["name"]), grace_hours])
	EventBus.boss_changed.emit()

func can_intercept() -> bool:
	return not boss.is_empty() and not boss_busy() and int(boss.get("attack_in", 0)) >= TICKS_PER_HOUR

func boss_team_power(rids: Array) -> int:
	var power := team_power(rids, boss_power_key(), true)
	if _combo_flags.has("outlaw"):
		power = roundi(power * float(_combo_by_id("outlaw").get("boss_power_mult", 1.0)))
	return power

func boss_effect() -> String:
	return "一家店停业 4 小时" if boss.get("intro", false) or boss.get("kind") == "hack" else "一栋建筑受损，收入减半"

## 讨伐该 Boss 该看哪路战力。
##   hack    黑客 —— 要网络对抗
##   stealth 潜行者 —— 靠社交/反应去逮
##   其他    正面硬碰
func boss_power_key() -> String:
	match String(boss.get("kind", "")):
		"hack":
			return "hack"
		"stealth":
			return "social"
		_:
			return "combat"

## 玩家看到的战力。故障体只给区间，逼玩家做保守决策。
func boss_power_text() -> String:
	if boss.is_empty():
		return ""
	if String(boss.get("kind", "")) == "glitch":
		# 必须用 power_base 算区间；boss["power"] 已经随机化过了。
		var base := int(boss.get("power_base", boss["power"]))
		return "?? (%d-%d)" % [int(round(base * 0.6)), int(round(base * 1.5))]
	return str(int(boss["power"]))

func _tick_boss() -> void:
	if boss.is_empty():
		return
	boss["attack_in"] = int(boss["attack_in"]) - 1
	boss["left"] = boss["attack_in"]
	if int(boss["attack_in"]) <= 0:
		var result := _boss_attack()
		finish_threat()
		EventBus.notice.emit(result + " · 威胁已离开")

func finish_threat() -> void:
	boss = {}
	threats_handled += 1
	EventBus.boss_changed.emit()
	_check_tutorial()
	_recalc_star()

func _boss_attack() -> String:
	var idx := index_of_bid(int(boss.get("target_bid", -1)))
	if idx < 0:
		return "没有可攻击的目标"
	var b: Dictionary = buildings[idx]
	var name := String(b["name"])
	if _resisted(b):
		return "「%s」抵挡了袭击" % name
	if boss.get("intro", false) or boss.get("kind") == "hack":
		b["disabled_until"] = maxi(int(b.get("disabled_until", 0)), tick + 4 * TICKS_PER_HOUR)
		layout_revision += 1
		return "「%s」停业 4 小时" % name
	if b.get("damaged", false):
		return "「%s」已受损，没有额外损失" % name
	b["damaged"] = true
	layout_revision += 1
	return "「%s」受损，收入减半 · €%d 可修复" % [name, REPAIR_COST]

func _resisted(b: Dictionary) -> bool:
	var chance := 0.0
	if _near_fid(b, "chrome_vine", 2):
		chance += 0.45
	if _has_fid("gang_safehouse"):
		chance += 0.30
	return chance > 0.0 and rng.randf() < chance

func _retarget_boss() -> void:
	if boss.is_empty():
		return
	boss["target_bid"] = _random_building_bid()

func _random_building_bid() -> int:
	if buildings.is_empty():
		return -1
	return int(buildings[rng.randi_range(0, buildings.size() - 1)]["bid"])

## 随机挑一栋还没受损的建筑，全都受损则返回 -1。
func _undamaged_building_bid() -> int:
	var pool: Array = []
	for b in buildings:
		if not bool(b.get("damaged", false)):
			pool.append(int(b["bid"]))
	if pool.is_empty():
		return -1
	return int(pool[rng.randi_range(0, pool.size() - 1)])

func dispatch_boss(rids: Array) -> bool:
	return MissionService.dispatch_boss(self, rids)

func _resolve_boss(rids: Array, m: MissionRecord) -> void:
	MissionService._resolve_boss(self, rids, m)

func _roll_event() -> void:
	if tick < event_until or day() < 2:
		return
	if rng.randf() > 0.45:
		return
	# 开局前几天只给好事，别让新手一上来就吃灾难。
	var pool: Array = []
	for e: Dictionary in EVENTS:
		if day() < 4 and not bool(e.get("good", false)):
			continue
		pool.append(e)
	if pool.is_empty():
		return
	_fire_event(pool[rng.randi_range(0, pool.size() - 1)])

func _fire_event(e: Dictionary) -> void:
	var periods := int(e.get("periods", 1))
	if periods > 0:
		event_kind = String(e["kind"])
		event_name = String(e["name"])
		event_until = tick + periods * TICKS_PER_PERIOD
	if int(e.get("rep", 0)) != 0:
		add_rep(int(e["rep"]))
	match String(e.get("instant", "")):
		"spawn":
			_spawn_residents(int(e.get("amount", 1)))
		"damage":
			_damage_random(int(e.get("amount", 1)))
	EventBus.notice.emit(String(e["notice"]))

## 随机砸坏若干栋（帮派火拼）。已受损的跳过，全受损则不再叠加。
func _damage_random(count: int) -> void:
	for _i in count:
		var bid := _undamaged_building_bid()
		if bid < 0:
			return
		var idx := index_of_bid(bid)
		if idx < 0:
			return
		buildings[idx]["damaged"] = true

func current_event() -> Dictionary:
	if event_kind == "" or tick >= event_until:
		return {}
	for e: Dictionary in EVENTS:
		if String(e["kind"]) == event_kind:
			return e
	return {}

## 数据风暴期间不刷新委托。
func gigs_blocked() -> bool:
	return bool(current_event().get("block_gigs", false))

## 按 STAR_REQS 逐级判定。条件全部满足才继续往上，中间断一级就停。
func _recalc_star() -> void:
	var next := 1
	for req: Dictionary in STAR_REQS:
		if int(req["star"]) != next + 1:
			continue
		if not _meets_req(req):
			break
		next = int(req["star"])
	if next <= star:
		return
	# 可能一次跨多级（例如补建到 10 栋时同时满足 4、5 星）
	while star < next:
		star += 1
		EventBus.rep_changed.emit(rep, star)
		EventBus.star_up.emit(star, star_title())
		# 升星报纸 + 暂停（阶段 12）。
		set_speed(0)
		EventBus.news_paper.emit("号外 · %d 星「%s」" % [star, star_title()], next_goal())
	_update_unlock_rect()
	# 升星会解锁更高星委托、也会扩容委托板，立刻补上不用等到次日早晨。
	_fill_gigs(board_capacity())
	EventBus.board_changed.emit()

func _meets_req(req: Dictionary) -> bool:
	return gigs_done >= int(req.get("gigs", 0)) \
		and threats_handled >= int(req.get("handled", 0)) \
		and bosses_killed >= int(req.get("bosses", 0)) \
		and rep >= int(req.get("rep", 0)) \
		and buildings.size() >= int(req.get("buildings", 0)) \
		and t5_gigs_done >= int(req.get("t5", 0)) \
		and maxed_building_count() >= int(req.get("maxed", 0)) \
		and highest_resident_level() >= int(req.get("resident_level", 0))

## 满级设施数量（阶段 10 的 9 星门槛）。
func maxed_building_count() -> int:
	var n := 0
	for b in buildings:
		var max_lv := int(ConfigDB.get_facility(String(b["fid"])).get("max_level", 3))
		if max_lv > 1 and b["theme"] != "deco" and int(b["level"]) >= max_lv:
			n += 1
	return n

## 现有十星流程保留至步骤 2；已去除精通门槛。
func resident_cap() -> int:
	return mini(100, 8 + (star - 1) * 10)

func _layout_graph():
	if _graph == null or _graph_revision != layout_revision :
		_graph = LayoutGraph.new(buildings)
		_graph_revision = layout_revision
	return _graph

func highest_resident_level() -> int:
	var best := 0
	for r in residents:
		best = maxi(best, r.level)
	return best

func rotate_building(bid: int) -> bool:
	var index := index_of_bid(bid)
	if index < 0:
		return false
	var building: Dictionary = buildings[index]
	building["rot"] = (int(building.get("rot", 0)) + 1) % 4
	layout_revision += 1
	EventBus.building_moved.emit(bid)
	return true
