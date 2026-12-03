extends Node
## Lightweight pooled 3D one-shots and owner of the audio-bus layout.

const POOL_SIZE := 28
const AUDIO_ROOT := "res://assets/audio"

var _pool: Array[AudioStreamPlayer3D] = []
var _next := 0
var _cache: Dictionary = {}
var _voice_buses: Dictionary = {}


func _ready() -> void:
	_ensure_bus("Ambient", 0.8)
	_ensure_bus("SFX", 0.9)
	_ensure_bus("Voice", 1.0)
	var sfx_idx := AudioServer.get_bus_index("SFX")
	if sfx_idx >= 0 and AudioServer.get_bus_effect_count(sfx_idx) == 0:
		var verb := AudioEffectReverb.new()
		verb.room_size = 0.55
		verb.damping = 0.55
		verb.spread = 0.75
		verb.hipass = 0.12
		verb.dry = 1.0
		verb.wet = 0.16
		verb.predelay_msec = 28.0
		verb.predelay_feedback = 0.22
		AudioServer.add_bus_effect(sfx_idx, verb)
	# Warm the bank during loading instead of hitching on the first footstep.
	for id in ["jump_cloth", "land_soft", "land_hard", "vault", "vault_anticipation", "mantle", "push_off", "wall_kick", "wallrun_start", "slide_cloth", "cloth_turn", "whisper", "book_drop", "light_fail", "deep_boom", "water_boom", "breath_presence", "metal_groan", "amb_amber", "amb_warm", "amb_cold", "amb_void"]:
		stream(id)
	for surface in ["carpet", "concrete", "water", "wet"]:
		for i in range(4):
			stream("step_%s_%d" % [surface, i])
	for i in range(POOL_SIZE):
		var p := AudioStreamPlayer3D.new()
		p.bus = "SFX"
		p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		p.unit_size = 3.5
		p.max_distance = 85.0
		p.max_db = 2.0
		p.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_IDLE_STEP
		add_child(p)
		_pool.append(p)


func _ensure_bus(bus_name: String, volume: float) -> int:
	var idx := AudioServer.get_bus_index(bus_name)
	if idx < 0:
		idx = AudioServer.bus_count
		AudioServer.add_bus(idx)
		AudioServer.set_bus_name(idx, bus_name)
		AudioServer.set_bus_send(idx, "Master")
	AudioServer.set_bus_volume_db(idx, linear_to_db(maxf(volume, 0.001)))
	return idx


func stream(id: String) -> AudioStream:
	if _cache.has(id):
		return _cache[id]
	var path := "%s/%s.wav" % [AUDIO_ROOT, id]
	if not ResourceLoader.exists(path):
		push_warning("Missing audio: " + path)
		return null
	var s: AudioStream = load(path)
	_cache[id] = s
	return s


func play_3d(id: String, at: Vector3, volume_db: float = 0.0, pitch: float = 1.0, bus: String = "SFX") -> void:
	var s := stream(id)
	if s == null:
		return
	var p := _pool[_next]
	_next = (_next + 1) % POOL_SIZE
	p.stop()
	p.stream = s
	p.bus = bus
	p.global_position = at
	p.volume_db = volume_db
	p.pitch_scale = pitch
	p.play()


func play_2d(id: String, volume_db: float = 0.0, pitch: float = 1.0, bus: String = "SFX") -> void:
	var s := stream(id)
	if s == null:
		return
	var p := AudioStreamPlayer.new()
	p.stream = s
	p.bus = bus
	p.volume_db = volume_db
	p.pitch_scale = pitch
	add_child(p)
	p.finished.connect(p.queue_free)
	p.play()


func play_footstep(surface: String, at: Vector3, speed: float, wet: bool = false) -> void:
	var key := "step_" + surface
	if surface == "water":
		key = "step_water"
	elif wet:
		key = "step_wet"
	var idx := randi() % 4
	var vol := lerpf(-15.0, -7.0, clampf(speed / 10.0, 0.0, 1.0))
	play_3d("%s_%d" % [key, idx], at, vol, randf_range(0.93, 1.07))


func ensure_voice_bus(peer_id: int) -> String:
	if _voice_buses.has(peer_id):
		return _voice_buses[peer_id]
	var bus_name := "VoicePeer%d" % peer_id
	var idx := _ensure_bus(bus_name, 1.0)
	var low := AudioEffectLowPassFilter.new()
	low.cutoff_hz = 16000.0
	low.resonance = 0.35
	AudioServer.add_bus_effect(idx, low)
	var verb := AudioEffectReverb.new()
	verb.room_size = 0.45
	verb.damping = 0.6
	verb.spread = 0.8
	verb.hipass = 0.08
	verb.dry = 1.0
	verb.wet = 0.18
	verb.predelay_msec = 24.0
	verb.predelay_feedback = 0.18
	AudioServer.add_bus_effect(idx, verb)
	_voice_buses[peer_id] = bus_name
	return bus_name


func set_voice_acoustics(peer_id: int, cutoff_hz: float, wet: float, room_size: float, predelay_ms: float, volume_db: float) -> void:
	var bus_name: String = _voice_buses.get(peer_id, "")
	if bus_name.is_empty():
		return
	var idx := AudioServer.get_bus_index(bus_name)
	if idx < 0:
		return
	AudioServer.set_bus_volume_db(idx, volume_db + linear_to_db(clampf(Game.voice_volume, 0.001, 2.0)))
	for i in range(AudioServer.get_bus_effect_count(idx)):
		var fx := AudioServer.get_bus_effect(idx, i)
		if fx is AudioEffectLowPassFilter:
			(fx as AudioEffectLowPassFilter).cutoff_hz = cutoff_hz
		elif fx is AudioEffectReverb:
			var r := fx as AudioEffectReverb
			r.wet = wet
			r.room_size = room_size
			r.predelay_msec = predelay_ms


func remove_voice_bus(peer_id: int) -> void:
	if not _voice_buses.has(peer_id):
		return
	var bus_name: String = _voice_buses[peer_id]
	var idx := AudioServer.get_bus_index(bus_name)
	if idx >= 0:
		AudioServer.remove_bus(idx)
	_voice_buses.erase(peer_id)