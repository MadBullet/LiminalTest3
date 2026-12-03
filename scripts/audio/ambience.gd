class_name Ambience
extends Node
## Zone-aware ambient bed and sparse diegetic one-shots.

var _a: AudioStreamPlayer
var _b: AudioStreamPlayer
var _active_a := true
var _zone := -1
var _one_shot_timer := 5.0
var _world: WorldGenerator
var _player: Node3D


func setup(world: WorldGenerator, player: Node3D) -> void:
	_world = world
	_player = player
	_a = AudioStreamPlayer.new()
	_b = AudioStreamPlayer.new()
	_a.bus = "Ambient"
	_b.bus = "Ambient"
	_a.volume_db = -12.0
	_b.volume_db = -40.0
	add_child(_a)
	add_child(_b)
	set_zone(ZoneLibrary.zone_at(player.global_position.x, player.global_position.z))


func _loop(id: String) -> AudioStream:
	var s := Sfx.stream(id)
	if s is AudioStreamWAV:
		var w := s as AudioStreamWAV
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = int(w.data.size() / 2)
		return w
	return s


func set_zone(zone: int) -> void:
	if zone == _zone:
		return
	_zone = zone
	var key := "amber"
	match zone:
		ZoneLibrary.Zone.STACKS, ZoneLibrary.Zone.READING_ROOM:
			key = "warm"
		ZoneLibrary.Zone.MAINTENANCE, ZoneLibrary.Zone.CISTERN:
			key = "cold"
		ZoneLibrary.Zone.VOID:
			key = "void"
	var stream := _loop("amb_" + key)
	if stream == null:
		return
	var incoming := _b if _active_a else _a
	var outgoing := _a if _active_a else _b
	incoming.stream = stream
	incoming.volume_db = -36.0
	incoming.play()
	_active_a = not _active_a
	var tween := create_tween()
	tween.set_parallel(true)
	tween.tween_property(incoming, "volume_db", -12.0, 3.0)
	tween.tween_property(outgoing, "volume_db", -40.0, 3.0)


func _process(delta: float) -> void:
	if _player == null or _world == null:
		return
	var zone := ZoneLibrary.zone_at(_player.global_position.x, _player.global_position.z)
	set_zone(zone)
	_one_shot_timer -= delta
	if _one_shot_timer > 0.0:
		return
	_one_shot_timer = randf_range(6.0, 17.0)
	var origin := _player.global_position
	var angle := randf_range(0, TAU)
	var dist := randf_range(9.0, 34.0)
	var at := origin + Vector3(cos(angle) * dist, randf_range(-2.0, 5.0), sin(angle) * dist)
	match zone:
		ZoneLibrary.Zone.CISTERN:
			Sfx.play_3d("drip_%d" % (randi() % 4), at, randf_range(-14.0, -6.0), randf_range(0.9, 1.1))
		ZoneLibrary.Zone.MAINTENANCE:
			Sfx.play_3d("metal_tick_%d" % (randi() % 3), at, randf_range(-17.0, -9.0), randf_range(0.85, 1.1))
		ZoneLibrary.Zone.VOID:
			Sfx.play_3d("deep_air", at, randf_range(-15.0, -8.0), randf_range(0.8, 1.05))
		_:
			if randf() < 0.55:
				Sfx.play_3d("wood_creak_%d" % (randi() % 3), at, randf_range(-19.0, -11.0), randf_range(0.85, 1.1))
			else:
				Sfx.play_3d("light_buzz", at, randf_range(-22.0, -14.0), randf_range(0.9, 1.1))