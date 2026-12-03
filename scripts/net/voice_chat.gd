class_name VoiceChat
extends Node
## Positional voice chat. Microphone is captured at the engine mix rate, downsampled
## to 16 kHz PCM16, sent on an unreliable sequenced channel, and rendered through a
## per-peer 3D player with occlusion filtering and room-dependent reverb.

signal speaking(peer_id: int, level: float)

const VOICE_RATE := 16000
const FRAME_SAMPLES := 320  # 20 ms
const MAX_QUEUED_PACKETS := 14

var local_peer_id := 1
var is_local := false
var enabled := true
var ptt_active := false

var _mic_player: AudioStreamPlayer
var _capture: AudioEffectCapture
var _capture_bus := "MicCapture"
var _input_rate := 48000.0
var _accum: PackedFloat32Array = PackedFloat32Array()
var _seq := 0
var _send_timer := 0.0
var _remote: Dictionary = {}  # peer_id -> {player, playback, queue, started, level}
var _acoustic_timer := 0.0
var _world: WorldGenerator


func setup(peer_id: int, local: bool, world: WorldGenerator) -> void:
	local_peer_id = peer_id
	is_local = local
	_world = world
	_input_rate = AudioServer.get_mix_rate()
	if is_local and not _is_headless():
		_setup_microphone()
	Net.voice_received.connect(_on_voice_received)
	Net.peer_left.connect(_on_peer_left)


func _is_headless() -> bool:
	return DisplayServer.get_name() == "headless" or OS.has_feature("dedicated_server")


func _setup_microphone() -> void:
	var idx := AudioServer.get_bus_index(_capture_bus)
	if idx < 0:
		idx = AudioServer.bus_count
		AudioServer.add_bus(idx)
		AudioServer.set_bus_name(idx, _capture_bus)
		AudioServer.set_bus_send(idx, "Master")
		AudioServer.set_bus_volume_db(idx, -80.0)
	while AudioServer.get_bus_effect_count(idx) > 0:
		AudioServer.remove_bus_effect(idx, 0)
	_capture = AudioEffectCapture.new()
	_capture.buffer_length = 0.12
	AudioServer.add_bus_effect(idx, _capture)
	_mic_player = AudioStreamPlayer.new()
	_mic_player.stream = AudioStreamMicrophone.new()
	_mic_player.bus = _capture_bus
	add_child(_mic_player)
	_mic_player.play()


func _process(delta: float) -> void:
	if is_local:
		_capture_microphone(delta)
	_update_remote_playback()
	_acoustic_timer -= delta
	if _acoustic_timer <= 0.0:
		_acoustic_timer = 0.1
		_update_acoustics()


func _capture_microphone(delta: float) -> void:
	if _capture == null or not enabled:
		return
	var transmit := not Game.push_to_talk or ptt_active or Game.open_mic
	var frames := _capture.get_frames_available()
	if frames <= 0:
		return
	var buffer := _capture.get_buffer(frames)
	# Linear resample with a cheap 3-tap average. Input is almost always 48 kHz.
	var ratio := _input_rate / float(VOICE_RATE)
	var i := 0
	while i < buffer.size():
		var start := int(float(i) * ratio)
		var end := int(float(i + 1) * ratio)
		end = maxi(end, start + 1)
		if end > buffer.size():
			break
		var sum := 0.0
		for j in range(start, end):
			sum += (buffer[j].x + buffer[j].y) * 0.5
		_accum.append(sum / float(end - start))
		i += 1
	while _accum.size() >= FRAME_SAMPLES:
		var frame := PackedFloat32Array()
		frame.resize(FRAME_SAMPLES)
		var energy := 0.0
		for k in range(FRAME_SAMPLES):
			frame[k] = _accum[k]
			energy += _accum[k] * _accum[k]
		for k in range(FRAME_SAMPLES - 1, -1, -1):
			_accum.remove_at(k)
		_send_timer += FRAME_SAMPLES / float(VOICE_RATE)
		var rms := sqrt(energy / FRAME_SAMPLES)
		var gate_open := rms > 0.012
		if transmit and gate_open and Net.is_online():
			Net.send_voice_frame(_seq, _encode_pcm16(frame))
			speaking.emit(local_peer_id, rms)
		_seq = (_seq + 1) & 0xffff
		if _accum.size() > FRAME_SAMPLES * 6:
			_accum = _accum.slice(_accum.size() - FRAME_SAMPLES * 2)


func _encode_pcm16(frame: PackedFloat32Array) -> PackedByteArray:
	var bytes := PackedByteArray()
	bytes.resize(frame.size() * 2)
	for i in range(frame.size()):
		var v := clampi(int(round(clampf(frame[i], -1.0, 1.0) * 32767.0)), -32768, 32767)
		bytes.encode_s16(i * 2, v)
	return bytes


func _decode_pcm16(bytes: PackedByteArray) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(bytes.size() / 2)
	for i in range(out.size()):
		out[i] = float(bytes.decode_s16(i * 2)) / 32768.0
	return out


func _on_voice_received(peer_id: int, seq: int, bytes: PackedByteArray) -> void:
	if peer_id == local_peer_id or not is_local:
		return
	if not _remote.has(peer_id):
		_create_remote_voice(peer_id)
	var r: Dictionary = _remote[peer_id]
	r["last_seq"] = seq
	if r["queue"].size() >= MAX_QUEUED_PACKETS:
		r["queue"].pop_front()
	r["queue"].append(bytes)
	r["level"] = 0.2


func _create_remote_voice(peer_id: int) -> void:
	var parent := get_parent().get_parent() if get_parent() and get_parent().get_parent() else null
	var target: Node3D = null
	if parent:
		target = parent.get_node_or_null(str(peer_id))
	if target == null:
		target = get_parent()
	var player := AudioStreamPlayer3D.new()
	player.name = "Voice"
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = VOICE_RATE
	gen.buffer_length = 0.16
	player.stream = gen
	player.bus = Sfx.ensure_voice_bus(peer_id)
	player.unit_size = 3.5
	player.max_distance = 60.0
	player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	player.attenuation_filter_cutoff_hz = 18000.0
	player.attenuation_filter_db = -6.0
	player.panning_strength = 1.25
	player.position = Vector3(0, 1.55, 0)
	target.add_child(player)
	player.play()
	var playback := player.get_stream_playback() as AudioStreamGeneratorPlayback
	_remote[peer_id] = {
		"player": player,
		"playback": playback,
		"queue": [],
		"started": false,
		"level": 0.0,
		"last_seq": -1,
	}


func _update_remote_playback() -> void:
	for peer_id in _remote:
		var r: Dictionary = _remote[peer_id]
		var playback: AudioStreamGeneratorPlayback = r["playback"]
		if playback == null:
			var pl: AudioStreamPlayer3D = r["player"]
			if is_instance_valid(pl):
				playback = pl.get_stream_playback() as AudioStreamGeneratorPlayback
				r["playback"] = playback
		if playback == null:
			continue
		var queue: Array = r["queue"]
		if not r["started"] and queue.size() >= 3:
			r["started"] = true
		if not r["started"]:
			continue
		while not queue.is_empty() and playback.get_frames_available() >= FRAME_SAMPLES:
			var bytes: PackedByteArray = queue.pop_front()
			var pcm := _decode_pcm16(bytes)
			for v in pcm:
				playback.push_frame(Vector2(v, v))
		r["level"] = maxf(0.0, float(r["level"]) - get_process_delta_time() * 2.5)
		if float(r["level"]) > 0.02:
			speaking.emit(peer_id, r["level"])


func _update_acoustics() -> void:
	if not is_local:
		return
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var space: PhysicsDirectSpaceState3D = null
	if get_parent() is Node3D:
		space = (get_parent() as Node3D).get_world_3d().direct_space_state
	if space == null:
		return
	# Estimate local room volume with a small ray fan. This drives reverb send,
	# while a direct ray controls obstruction and low-pass filtering.
	var origin := camera.global_position
	var avg_dist := 0.0
	var open_count := 0
	for i in range(12):
		var dir := Vector3(cos(float(i) * TAU / 12.0), sin(float(i * 3) * 0.7) * 0.55, sin(float(i) * TAU / 12.0)).normalized()
		var q := PhysicsRayQueryParameters3D.create(origin, origin + dir * 22.0, 1)
		q.hit_from_inside = true
		var hit: Dictionary = space.intersect_ray(q)
		if hit.is_empty():
			avg_dist += 22.0
			open_count += 1
		else:
			avg_dist += origin.distance_to(hit["position"])
	avg_dist /= 12.0
	var openness := float(open_count) / 12.0
	var room_size := clampf(avg_dist / 22.0 * 0.8 + openness * 0.35, 0.18, 0.95)
	var wet := clampf(0.12 + room_size * 0.42 + openness * 0.2, 0.1, 0.62)
	var predelay := clampf(avg_dist * 2.4, 12.0, 80.0)
	for peer_id in _remote:
		var r: Dictionary = _remote[peer_id]
		var p: AudioStreamPlayer3D = r["player"]
		if not is_instance_valid(p):
			continue
		var target_pos := p.global_position
		var q2 := PhysicsRayQueryParameters3D.create(origin, target_pos, 1)
		q2.hit_from_inside = true
		var block: Dictionary = space.intersect_ray(q2)
		var occluded: bool = not block.is_empty() and origin.distance_to(block["position"]) < origin.distance_to(target_pos) - 0.5
		var cutoff := 850.0 if occluded else 16000.0
		var vol := -15.0 if occluded else 0.0
		var extra_wet := 0.12 if occluded else 0.0
		Sfx.set_voice_acoustics(peer_id, cutoff, clampf(wet + extra_wet, 0.0, 0.7), room_size, predelay, vol)


func _on_peer_left(peer_id: int) -> void:
	if _remote.has(peer_id):
		var r: Dictionary = _remote[peer_id]
		if is_instance_valid(r["player"]):
			r["player"].queue_free()
		_remote.erase(peer_id)
		Sfx.remove_voice_bus(peer_id)


func set_ptt(active: bool) -> void:
	ptt_active = active


func shutdown() -> void:
	if _mic_player:
		_mic_player.stop()
	for peer_id in _remote:
		Sfx.remove_voice_bus(peer_id)
	_remote.clear()