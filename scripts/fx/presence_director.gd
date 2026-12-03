class_name PresenceDirector
extends Node
## The "presence" is never spawned as a creature. It only borrows the building:
## a light gives up, a book falls, air moves behind the player, a corridor answers.

var world: WorldGenerator
var player: PlayerController
var tension := 0.15
var _event_timer := 9.0
var _cooldown := 12.0
var _recent: Array[int] = []


func setup(p_world: WorldGenerator, p_player: PlayerController) -> void:
	world = p_world
	player = p_player


func _process(delta: float) -> void:
	if player == null or world == null or player._dead:
		return
	_cooldown = maxf(0.0, _cooldown - delta)
	_event_timer -= delta
	var zone := ZoneLibrary.zone_at(player.global_position.x, player.global_position.z)
	var alone := _nearest_other_player() > 16.0
	var dark_zone := zone in [ZoneLibrary.Zone.VOID, ZoneLibrary.Zone.CISTERN, ZoneLibrary.Zone.STACKS]
	tension += delta * (0.012 if alone else -0.018)
	tension += delta * (0.015 if dark_zone else -0.008)
	tension = clampf(tension, 0.05, 1.0)
	if _event_timer > 0.0 or _cooldown > 0.0:
		return
	_event_timer = randf_range(5.0, 11.0)
	var chance := 0.24 + tension * 0.55
	if randf() > chance:
		return
	_fire_event(zone)


func _nearest_other_player() -> float:
	var best := 999.0
	for p in get_tree().get_nodes_in_group("players"):
		if p == player or not (p is Node3D):
			continue
		best = minf(best, player.global_position.distance_to((p as Node3D).global_position))
	return best


func _fire_event(zone: int) -> void:
	var choices := [0, 1, 2, 3, 4]
	if zone == ZoneLibrary.Zone.CISTERN:
		choices = [1, 2, 3, 4, 4]
	elif zone == ZoneLibrary.Zone.VOID:
		choices = [2, 3, 4, 5, 5]
	elif zone == ZoneLibrary.Zone.STACKS:
		choices = [0, 1, 1, 2, 3]
	var event: int = choices[randi() % choices.size()]
	for i in range(5):
		if not _recent.has(event):
			break
		event = choices[randi() % choices.size()]
	_recent.append(event)
	if _recent.size() > 3:
		_recent.pop_front()
	_cooldown = randf_range(14.0, 28.0) * (1.15 - tension * 0.4)
	match event:
		0:
			_whisper()
		1:
			_book_falls()
		2:
			_lights_fail()
		3:
			_distant_answer(zone)
		4:
			_close_air()
		5:
			_structure_groans()
	tension = maxf(0.08, tension - 0.24)


func _camera_pos() -> Vector3:
	return player.camera.global_position if player.camera else player.global_position + Vector3.UP * 1.6


func _behind_position(distance: float) -> Vector3:
	var fwd := -player.camera.global_transform.basis.z if player.camera else -player.global_transform.basis.z
	fwd.y = 0
	fwd = fwd.normalized()
	var right := fwd.cross(Vector3.UP).normalized()
	return _camera_pos() - fwd * distance + right * randf_range(-2.5, 2.5) + Vector3.UP * randf_range(-0.5, 0.8)


func _whisper() -> void:
	var at := _behind_position(randf_range(2.0, 4.5))
	Sfx.play_3d("whisper", at, randf_range(-12.0, -7.0), randf_range(0.9, 1.06))
	Game.say_caption("…шёпот, совсем рядом", at)
	player.shake = maxf(player.shake, 0.08)


func _book_falls() -> void:
	var fwd := -player.global_transform.basis.z
	fwd.y = 0
	var at := player.global_position + fwd.normalized() * randf_range(4.0, 9.0)
	at.x += randf_range(-3.0, 3.0)
	at.z += randf_range(-3.0, 3.0)
	at.y = 0.05
	var book := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.24, 0.055, 0.34)
	book.mesh = mesh
	book.material_override = MatLib.get_material("book_spines")
	book.position = at + Vector3.UP * randf_range(2.0, 3.4)
	book.rotation = Vector3(randf_range(-0.4, 0.4), randf_range(0, TAU), randf_range(-0.4, 0.4))
	world.add_child(book)
	var tween := create_tween()
	tween.tween_property(book, "position:y", 0.06, 0.52).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.parallel().tween_property(book, "rotation:x", book.rotation.x + randf_range(1.0, 3.0), 0.52)
	tween.tween_callback(func():
		Sfx.play_3d("book_drop", at, randf_range(-12.0, -7.0), randf_range(0.9, 1.1))
		Game.say_caption("где-то падает книга", at))
	tween.tween_interval(8.0)
	tween.tween_callback(book.queue_free)


func _lights_fail() -> void:
	var center := world.world_to_chunk(player.global_position)
	var candidates: Array[WorldChunk] = []
	for c in world.chunks:
		if Vector2(c - center).length() <= 2.2:
			candidates.append(world.chunks[c])
	if candidates.is_empty():
		return
	var chunk: WorldChunk = candidates[randi() % candidates.size()]
	chunk.trigger_blackout(randf_range(1.8, 4.5))
	Sfx.play_3d("light_fail", chunk.global_position + Vector3.UP * 3.0, randf_range(-16.0, -10.0), randf_range(0.9, 1.1))
	Game.say_caption("свет гаснет в соседнем пролёте", chunk.global_position)
	tension += 0.05


func _distant_answer(zone: int) -> void:
	var angle := randf_range(0, TAU)
	var at := player.global_position + Vector3(cos(angle), 0, sin(angle)) * randf_range(24.0, 52.0)
	at.y += randf_range(-4.0, 10.0)
	var id := "deep_boom" if zone != ZoneLibrary.Zone.CISTERN else "water_boom"
	Sfx.play_3d(id, at, randf_range(-15.0, -9.0), randf_range(0.75, 1.0))
	Game.say_caption("издалека доносится низкий удар", at)
	player.shake = maxf(player.shake, 0.12)


func _close_air() -> void:
	Sfx.play_2d("breath_presence", randf_range(-18.0, -12.0), randf_range(0.85, 1.05))
	Game.say_caption("воздух за спиной становится холоднее")
	player.shake = maxf(player.shake, 0.15)
	player.neck_pitch += randf_range(-0.04, 0.04)


func _structure_groans() -> void:
	var at := player.global_position + Vector3(randf_range(-20, 20), randf_range(4, 18), randf_range(-20, 20))
	Sfx.play_3d("metal_groan", at, randf_range(-13.0, -7.0), randf_range(0.7, 1.0))
	Game.say_caption("мегаструктура отвечает протяжным стоном", at)
	player.shake = maxf(player.shake, 0.2)