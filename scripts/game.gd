extends Node
## Global game state, persistent settings and small shared helpers.

signal quality_changed(level: int)
signal caption(text: String, world_position: Vector3)

const SETTINGS_PATH := "user://settings.cfg"
const DEFAULT_PORT := 24567
const GRAVITY := 20.0

enum Quality { LOW, MEDIUM, HIGH, ULTRA }

var quality: int = Quality.HIGH
var mouse_sensitivity := 0.0021
var master_volume := 0.9
var voice_volume := 1.0
var push_to_talk := true
var open_mic := false
var player_name := "Reader"
var captions_enabled := true
var view_distance_chunks := 4
var world_seed: int = 0
var world_time := 0.0
var in_game := false

var _settings := ConfigFile.new()


func _ready() -> void:
	load_settings()
	apply_audio()
	Engine.max_fps = 0


func _process(delta: float) -> void:
	if in_game:
		world_time += delta


func load_settings() -> void:
	if _settings.load(SETTINGS_PATH) != OK:
		return
	quality = clampi(int(_settings.get_value("video", "quality", quality)), 0, 3)
	view_distance_chunks = clampi(int(_settings.get_value("video", "view_distance", view_distance_chunks)), 2, 6)
	mouse_sensitivity = clampf(float(_settings.get_value("input", "sensitivity", mouse_sensitivity)), 0.0005, 0.008)
	master_volume = clampf(float(_settings.get_value("audio", "master", master_volume)), 0.0, 1.0)
	voice_volume = clampf(float(_settings.get_value("audio", "voice", voice_volume)), 0.0, 2.0)
	push_to_talk = bool(_settings.get_value("audio", "push_to_talk", push_to_talk))
	open_mic = not push_to_talk
	player_name = str(_settings.get_value("player", "name", player_name)).left(24)
	captions_enabled = bool(_settings.get_value("game", "captions", captions_enabled))


func save_settings() -> void:
	_settings.set_value("video", "quality", quality)
	_settings.set_value("video", "view_distance", view_distance_chunks)
	_settings.set_value("input", "sensitivity", mouse_sensitivity)
	_settings.set_value("audio", "master", master_volume)
	_settings.set_value("audio", "voice", voice_volume)
	_settings.set_value("audio", "push_to_talk", push_to_talk)
	_settings.set_value("player", "name", player_name)
	_settings.set_value("game", "captions", captions_enabled)
	_settings.save(SETTINGS_PATH)
	apply_audio()
	quality_changed.emit(quality)


func apply_audio() -> void:
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(master_volume, 0.0001)))


func quality_name() -> String:
	return ["Low", "Medium", "High", "Ultra"][quality]


func say_caption(text: String, at: Vector3 = Vector3.ZERO) -> void:
	if captions_enabled:
		caption.emit(text, at)


static func hash_u32(x: int) -> int:
	x = (x ^ (x >> 16)) * 0x7feb352d
	x = (x ^ (x >> 15)) * 0x846ca68b
	x = x ^ (x >> 16)
	return x & 0x7fffffff


static func seed_for(base: int, a: int, b: int = 0, c: int = 0) -> int:
	var h := base & 0x7fffffff
	h = hash_u32(h + a * 0x1f123bb5)
	h = hash_u32(h + b * 0x5f356495)
	h = hash_u32(h + c * 0x6c8e9cf5)
	return h


static func fmt_time(seconds: float) -> String:
	var m := int(seconds) / 60
	var s := int(seconds) % 60
	return "%02d:%02d" % [m, s]