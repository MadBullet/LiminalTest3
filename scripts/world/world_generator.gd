class_name WorldGenerator
extends Node3D
## Streams a deterministic, effectively infinite library around all players.

signal first_chunks_ready
signal zone_changed(zone: int, zone_name: String, subtitle: String)

const WorldChunkScript := preload("res://scripts/world/chunk.gd")

var world_seed := 0
var chunks: Dictionary = {}
var variants: Dictionary = {}
var _queue: Array[Vector2i] = []
var _queued: Dictionary = {}
var _stream_timer := 0.0
var _light_timer := 0.0
var _shift_timer := 28.0
var _initial_ready := false
var _environment: Environment
var _world_env: WorldEnvironment
var _current_zone := -1
var _target_fog := Color.BLACK
var _target_ambient := Color.GRAY
var _target_ambient_energy := 0.3
var _target_fog_density := 0.02
var _players_root: Node3D
var _reflection_probe: ReflectionProbe
var _probe_chunk := Vector2i(999999, 999999)


func setup(p_seed: int, players_root: Node3D) -> void:
	world_seed = p_seed
	_players_root = players_root
	ZoneLibrary.configure(world_seed)
	_build_environment()
	_update_streaming(true)


func _ready() -> void:
	add_to_group("world")
	Game.quality_changed.connect(_apply_quality)


func _exit_tree() -> void:
	if Game.quality_changed.is_connected(_apply_quality):
		Game.quality_changed.disconnect(_apply_quality)


func _build_environment() -> void:
	_environment = Environment.new()
	_environment.background_mode = Environment.BG_COLOR
	_environment.background_color = Color(0.006, 0.008, 0.009)
	_environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_environment.ambient_light_color = Color(0.4, 0.43, 0.4)
	_environment.ambient_light_energy = 0.3
	_environment.reflected_light_source = Environment.REFLECTION_SOURCE_BG
	_environment.tonemap_mode = Environment.TONE_MAPPER_ACES
	_environment.tonemap_exposure = 1.0
	_environment.tonemap_white = 1.15
	_environment.ssao_enabled = true
	_environment.ssao_radius = 1.3
	_environment.ssao_intensity = 1.4
	_environment.ssao_power = 1.5
	_environment.ssil_enabled = true
	_environment.ssil_radius = 2.0
	_environment.ssil_intensity = 0.7
	_environment.ssr_enabled = true
	_environment.ssr_max_steps = 48
	_environment.ssr_fade_in = 0.15
	_environment.ssr_fade_out = 2.0
	_environment.ssr_depth_tolerance = 0.25
	_environment.glow_enabled = true
	_environment.glow_intensity = 0.35
	_environment.glow_strength = 0.7
	_environment.glow_bloom = 0.06
	_environment.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	_environment.glow_hdr_threshold = 1.15
	_environment.fog_enabled = true
	_environment.fog_light_color = Color(0.3, 0.34, 0.33)
	_environment.fog_density = 0.02
	_environment.fog_aerial_perspective = 0.35
	_environment.fog_sky_affect = 0.0
	_environment.volumetric_fog_enabled = true
	_environment.volumetric_fog_density = 0.024
	_environment.volumetric_fog_albedo = Color(0.63, 0.67, 0.64)
	_environment.volumetric_fog_emission = Color(0.015, 0.017, 0.016)
	_environment.volumetric_fog_anisotropy = 0.35
	_environment.volumetric_fog_length = 110.0
	_environment.volumetric_fog_detail_spread = 2.0
	_environment.adjustment_enabled = true
	_environment.adjustment_contrast = 1.06
	_environment.adjustment_saturation = 0.9
	_world_env = WorldEnvironment.new()
	_world_env.environment = _environment
	add_child(_world_env)
	_reflection_probe = ReflectionProbe.new()
	_reflection_probe.size = Vector3(30, 16, 30)
	_reflection_probe.origin_offset = Vector3(0, 2.0, 0)
	_reflection_probe.box_projection = true
	_reflection_probe.update_mode = ReflectionProbe.UPDATE_ONCE
	_reflection_probe.ambient_mode = ReflectionProbe.AMBIENT_ENVIRONMENT
	_reflection_probe.intensity = 0.75
	_reflection_probe.max_distance = 70.0
	_reflection_probe.cull_mask = 1
	add_child(_reflection_probe)
	_apply_quality(Game.quality)


func _apply_quality(level: int) -> void:
	if _environment == null:
		return
	var viewport := get_viewport()
	_environment.ssao_enabled = level >= Game.Quality.MEDIUM
	_environment.ssil_enabled = level >= Game.Quality.HIGH
	_environment.ssr_enabled = level >= Game.Quality.HIGH
	_environment.volumetric_fog_enabled = level >= Game.Quality.MEDIUM
	_environment.glow_enabled = level >= Game.Quality.LOW
	_environment.sdfgi_enabled = level >= Game.Quality.ULTRA
	if _environment.sdfgi_enabled:
		_environment.sdfgi_cascades = 4
		_environment.sdfgi_min_cell_size = 0.22
		_environment.sdfgi_use_occlusion = true
	if viewport:
		viewport.scaling_3d_scale = [0.72, 0.85, 1.0, 1.0][level]
		viewport.use_taa = level >= Game.Quality.HIGH
		viewport.msaa_3d = Viewport.MSAA_DISABLED
		if level == Game.Quality.LOW:
			viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR
		else:
			viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR


func _process(delta: float) -> void:
	_stream_timer -= delta
	_light_timer -= delta
	if _stream_timer <= 0.0:
		_stream_timer = 0.35
		_update_streaming(false)
	if _light_timer <= 0.0:
		_light_timer = 0.25
		_update_lighting()
	if not _queue.is_empty():
		var coord: Vector2i = _queue.pop_front()
		_queued.erase(coord)
		if not chunks.has(coord):
			_build_chunk(coord)
	_update_atmosphere(delta)
	_update_world_shift(delta)
	_update_zone_label()


func _update_streaming(initial: bool) -> void:
	var centers := _player_positions()
	if centers.is_empty():
		centers.append(Vector3.ZERO)
	var radius := Game.view_distance_chunks
	var needed: Dictionary = {}
	for center in centers:
		var cc := world_to_chunk(center)
		for dz in range(-radius, radius + 1):
			for dx in range(-radius, radius + 1):
				var c := cc + Vector2i(dx, dz)
				if Vector2(dx, dz).length() <= float(radius) + 0.5:
					needed[c] = true
	# Remove distant chunks. The hysteresis prevents load/unload thrash.
	for c in chunks.keys():
		if not needed.has(c):
			var far := true
			for center in centers:
				if Vector2(c - world_to_chunk(center)).length() <= radius + 1.6:
					far = false
					break
			if far:
				var ch: WorldChunk = chunks[c]
				chunks.erase(c)
				ch.queue_free()
	# Queue missing chunks nearest-first.
	var missing: Array[Vector2i] = []
	for c in needed:
		if not chunks.has(c) and not _queued.has(c):
			missing.append(c)
	missing.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return _nearest_distance(a, centers) < _nearest_distance(b, centers))
	for c in missing:
		_queued[c] = true
		_queue.append(c)
	if initial:
		# Build the immediate neighbourhood synchronously to avoid falling through the world.
		for c in missing:
			if Vector2(c - world_to_chunk(centers[0])).length() <= 1.5:
				_queue.erase(c)
				_queued.erase(c)
				_build_chunk(c)
		if not _initial_ready:
			_initial_ready = true
			first_chunks_ready.emit()


func _nearest_distance(c: Vector2i, centers: Array) -> float:
	var best := INF
	for center in centers:
		best = minf(best, Vector2(c - world_to_chunk(center)).length())
	return best


func _build_chunk(coord: Vector2i) -> void:
	var chunk: WorldChunk = WorldChunkScript.new()
	chunk.build(world_seed, coord, int(variants.get(coord, 0)))
	add_child(chunk)
	chunks[coord] = chunk


func _update_lighting() -> void:
	var centers := _player_positions()
	if centers.is_empty():
		return
	var shadow_candidates: Array[Dictionary] = []
	for c in chunks:
		var chunk: WorldChunk = chunks[c]
		var d := sqrt(_nearest_distance(c, centers)) * WorldChunkScript.SIZE
		chunk.update_lighting(d, false)
		if d < 34.0:
			for light in chunk.lights:
				if light.visible:
					shadow_candidates.append({"light": light, "d": light.global_position.distance_to(centers[0])})
	shadow_candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["d"] < b["d"])
	var max_shadows: int = [0, 1, 2, 4][Game.quality]
	for i in range(mini(max_shadows, shadow_candidates.size())):
		var light: OmniLight3D = shadow_candidates[i]["light"]
		light.shadow_enabled = true


func _update_atmosphere(delta: float) -> void:
	if _environment == null:
		return
	var centers := _player_positions()
	if centers.is_empty():
		return
	if _reflection_probe:
		_reflection_probe.global_position = centers[0] + Vector3(0, 2.5, 0)
		var pc := world_to_chunk(centers[0])
		if pc != _probe_chunk:
			_probe_chunk = pc
			_reflection_probe.update_mode = ReflectionProbe.UPDATE_ONCE
	var zone := ZoneLibrary.zone_at(centers[0].x, centers[0].z)
	var zd := ZoneLibrary.data(zone)
	_target_fog = zd["fog"]
	_target_fog_density = zd["fog_density"]
	_target_ambient = zd["ambient"]
	_target_ambient_energy = zd["ambient_energy"]
	var t := 1.0 - exp(-delta * 0.7)
	_environment.fog_light_color = _environment.fog_light_color.lerp(_target_fog, t)
	_environment.fog_density = lerpf(_environment.fog_density, _target_fog_density, t)
	_environment.ambient_light_color = _environment.ambient_light_color.lerp(_target_ambient, t)
	_environment.ambient_light_energy = lerpf(_environment.ambient_light_energy, _target_ambient_energy, t)
	_environment.volumetric_fog_albedo = _environment.fog_light_color.lerp(Color(0.72, 0.74, 0.71), 0.35)
	var water_mat := MatLib.get_material("water") as StandardMaterial3D
	if water_mat:
		water_mat.uv1_offset = Vector3(Game.world_time * 0.006, Game.world_time * 0.004, 0.0)


func _update_zone_label() -> void:
	var centers := _player_positions()
	if centers.is_empty():
		return
	var zone := ZoneLibrary.zone_at(centers[0].x, centers[0].z)
	if zone != _current_zone:
		_current_zone = zone
		var zd := ZoneLibrary.data(zone)
		zone_changed.emit(zone, zd["name"], zd["subtitle"])


func _update_world_shift(delta: float) -> void:
	if not Net.is_server():
		return
	_shift_timer -= delta
	if _shift_timer > 0.0:
		return
	_shift_timer = randf_range(38.0, 75.0)
	var centers := _player_positions()
	var candidates: Array[Vector2i] = []
	for c in chunks:
		if sqrt(_nearest_distance(c, centers)) > 2.4:
			candidates.append(c)
	if candidates.is_empty():
		return
	var c: Vector2i = candidates[randi() % candidates.size()]
	var v := int(variants.get(c, 0)) + 1
	apply_shift(c, v)
	if Net.is_online():
		Net.broadcast_world_shift(c, v)


func apply_shift(coord: Vector2i, new_variant: int) -> void:
	variants[coord] = new_variant
	if chunks.has(coord):
		var chunk: WorldChunk = chunks[coord]
		chunk.set_variant(new_variant)


func _player_positions() -> Array:
	var result: Array = []
	if _players_root:
		for p in _players_root.get_children():
			if p is Node3D:
				result.append((p as Node3D).global_position)
	return result


func world_to_chunk(p: Vector3) -> Vector2i:
	return Vector2i(floori((p.x + WorldChunk.HALF) / WorldChunk.SIZE), floori((p.z + WorldChunk.HALF) / WorldChunk.SIZE))


func chunk_to_world(c: Vector2i) -> Vector3:
	return Vector3(c.x * WorldChunk.SIZE, 0, c.y * WorldChunk.SIZE)


func get_spawn_position(index: int = 0) -> Vector3:
	var offsets := [Vector3(0, 0.05, 7.0), Vector3(2.0, 0.05, 7.0), Vector3(-2.0, 0.05, 7.0), Vector3(0, 0.05, 9.0)]
	return offsets[index % offsets.size()]


func floor_material_at(p: Vector3) -> String:
	var zone := ZoneLibrary.zone_at(p.x, p.z)
	match zone:
		ZoneLibrary.Zone.CISTERN:
			return "water"
		ZoneLibrary.Zone.MAINTENANCE, ZoneLibrary.Zone.VOID:
			return "concrete"
		ZoneLibrary.Zone.STACKS, ZoneLibrary.Zone.READING_ROOM, ZoneLibrary.Zone.GRAND_HALL:
			return "carpet"
	return "concrete"


func debug_force_chunk(coord: Vector2i) -> void:
	if not chunks.has(coord):
		_build_chunk(coord)