extends Node
## 原创立体声配乐：界面与昼夜选曲、平滑交叉淡化、位置记忆和暂停降音量。

const FADE := 1.8
const CONTEXT_SETTLE := 0.55
const MIN_HOLD := 3.0
const TRACKS := {
	"menu": "res://assets/audio/menu.ogg",
	"district_day": "res://assets/audio/district_day.ogg",
	"district_night": "res://assets/audio/district_night.ogg",
	"residents": "res://assets/audio/residents.ogg",
	"contracts": "res://assets/audio/contracts.ogg",
	"market": "res://assets/audio/market.ogg",
	"technology": "res://assets/audio/technology.ogg",
	"milestones": "res://assets/audio/milestones.ogg",
	"boss": "res://assets/audio/boss.ogg",
}
const TITLES := {
	"menu": "雨幕中的霓虹", "district_day": "街角开张", "district_night": "午夜营业",
	"residents": "万家微光", "contracts": "中间人专线", "market": "铬金交易",
	"technology": "幽灵协议", "milestones": "城市的天际线", "boss": "红线戒备",
}

var _a: AudioStreamPlayer
var _b: AudioStreamPlayer
var _front: AudioStreamPlayer
var _back: AudioStreamPlayer
var _current := ""
var _context := "build"
var _candidate := ""
var _candidate_age := 0.0
var _held := 0.0
var _fade_left := 0.0
var _duck_db := 0.0
var _positions: Dictionary = {}
var _cache: Dictionary = {}


static func track_for_state(at_menu: bool, boss_active: bool, period: int, context: String) -> String:
	if at_menu:
		return "menu"
	if context == "result":
		return "milestones"
	if boss_active:
		return "boss"
	match context:
		"people":
			return "residents"
		"gig", "threat":
			return "contracts"
		"armory":
			return "market"
		"cyber", "research":
			return "technology"
		"combos", "ach":
			return "milestones"
	return "district_night" if period == 0 or period == 3 else "district_day"


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		set_process(false)
		return
	# 使用单独音乐总线，设置中的 Master 音量仍控制整体输出。
	if AudioServer.get_bus_index("Music") < 0:
		AudioServer.add_bus()
		var index := AudioServer.bus_count - 1
		AudioServer.set_bus_name(index, "Music")
		AudioServer.set_bus_send(index, "Master")
	_a = AudioStreamPlayer.new()
	_b = AudioStreamPlayer.new()
	for player in [_a, _b]:
		player.bus = "Music"
		add_child(player)
	_front = _a
	_back = _b
	EventBus.music_context_changed.connect(_on_context)
	_apply_saved_volume()
	play("menu")


func _on_context(context: String) -> void:
	_context = context


func _process(delta: float) -> void:
	var want := track_for_state(Game.at_menu, not Game.boss.is_empty(), Game.period(), _context)
	if want != _candidate:
		_candidate = want
		_candidate_age = 0.0
	_candidate_age += delta
	_held += delta
	var urgent := want == "boss" or want == "menu" or _context == "result"
	if want != _current and _fade_left <= 0.0:
		if urgent or (_candidate_age >= CONTEXT_SETTLE and _held >= MIN_HOLD):
			play(want)
	# 暂停和报纸保持音乐连续，只柔和降低音量；倍速不改变音乐速度。
	var duck_target := -7.0 if not Game.at_menu and Game.speed <= 0 else 0.0
	_duck_db = move_toward(_duck_db, duck_target, delta * 7.0)
	_tick_fade(delta)


func play(id: String) -> void:
	if id == _current or not TRACKS.has(id) or not is_instance_valid(_front):
		return
	var stream := _stream(String(TRACKS[id]))
	if stream == null:
		return
	if _current != "" and _front.playing:
		_positions[_current] = _front.get_playback_position()
	var resume_at := fmod(float(_positions.get(id, 0.0)), maxf(stream.get_length(), 0.01))
	_current = id
	_held = 0.0
	if not _front.playing:
		_front.stream = stream
		_front.volume_db = _duck_db
		_front.play(resume_at)
		_back.stop()
		_fade_left = 0.0
		return
	_back.stop()
	_back.stream = stream
	_back.volume_db = -60.0
	_back.play(resume_at)
	var previous := _front
	_front = _back
	_back = previous
	_fade_left = FADE


func _tick_fade(delta: float) -> void:
	if _fade_left <= 0.0:
		_front.volume_db = _duck_db
		return
	_fade_left = maxf(0.0, _fade_left - delta)
	var progress := 1.0 - _fade_left / FADE
	# 等功率淡化，避免中点明显变小声。
	_front.volume_db = linear_to_db(maxf(sin(progress * PI * 0.5), 0.001)) + _duck_db
	_back.volume_db = linear_to_db(maxf(cos(progress * PI * 0.5), 0.001)) + _duck_db
	if _fade_left <= 0.0:
		_back.stop()
		_back.stream = null
		_front.volume_db = _duck_db


func _stream(path: String) -> AudioStream:
	if _cache.has(path):
		return _cache[path]
	if not ResourceLoader.exists(path):
		return null
	var stream := load(path) as AudioStream
	if stream is AudioStreamOggVorbis:
		stream.loop = true
		stream.loop_offset = 0.0
	_cache[path] = stream
	return stream


func _exit_tree() -> void:
	for player in [_a, _b]:
		if is_instance_valid(player):
			player.stop()
			player.stream = null
	_cache.clear()


func _apply_saved_volume() -> void:
	var cf := ConfigFile.new()
	if cf.load("user://settings.cfg") != OK:
		return
	var pct := clampi(int(cf.get_value("audio", "volume", 80)), 0, 100)
	var bus := AudioServer.get_bus_index("Master")
	if bus < 0:
		return
	AudioServer.set_bus_mute(bus, pct <= 0)
	if pct > 0:
		AudioServer.set_bus_volume_db(bus, linear_to_db(float(pct) / 100.0))
