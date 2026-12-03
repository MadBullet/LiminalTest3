class_name PlayerController
extends CharacterBody3D
## First-person momentum parkour controller.
## Inspired by Mirror's Edge: no sprint button, speed is earned by keeping flow.

signal landed(impact_speed: float)
signal wallrun_started(vertical: bool)
signal vault_performed
signal fell

@export var peer_id := 1
@export var is_local := true
@export var display_name := "Reader"

var world: WorldGenerator
var camera: Camera3D
var camera_rig: Node3D
var body_visual: Node3D
var collision_shape: CollisionShape3D
var voice: VoiceChat
var flashlight: SpotLight3D
var flashlight_on := true

var view_yaw := 0.0
var pitch := 0.0
var speed_build := 0.0
var grounded := false
var was_grounded := false
var air_time := 0.0
var jump_buffer := 0.0
var coyote := 0.0
var vault_cooldown := 0.0
var push_cooldown := 0.0
var wall_cooldown := 0.0
var wall_run_speed := 0.0
var vault_pending := 0.0
var push_pending := 0.0
var pending_normal := Vector3.ZERO
var wallrun := 0  # 0 none, 1 horizontal, 2 vertical
var wall_side := 0
var wall_normal := Vector3.ZERO
var wall_tangent := Vector3.ZERO
var wall_time := 0.0
var turn_requested := false
var push_requested := false
var turn_remaining := 0.0
var landing_roll_time := 0.0
var forward_boost_time := 0.0
var sliding := false
var mantle_time := 0.0
var mantle_duration := 0.3
var mantle_start := Vector3.ZERO
var mantle_target := Vector3.ZERO
var camera_height := 1.62
var bob_phase := 0.0
var step_accum := 0.0
var roll := 0.0
var neck_yaw := 0.0
var neck_pitch := 0.0
var land_dip := 0.0
var fov_kick := 0.0
var shake := 0.0
var _leg_l: Node3D
var _leg_r: Node3D
var _body_mat: StandardMaterial3D
var _net_timer := 0.0
var _last_sent_pos := Vector3.ZERO
var _spawn_index := 0
var _dead := false

const EYE_HEIGHT := 1.62
const CROUCH_HEIGHT := 0.92
const RADIUS := 0.34
const MAX_RUN := 7.4
const JUMP_VELOCITY := 6.9


func _ready() -> void:
	add_to_group("players")
	collision_layer = 2
	collision_mask = 1
	floor_snap_length = 0.45
	floor_max_angle = deg_to_rad(50.0)
	floor_block_on_wall = false
	safe_margin = 0.02
	_build_body()
	_build_camera()
	if is_local:
		add_to_group("local_player")
		Game.quality_changed.connect(_on_quality_changed)
		camera.current = true
		Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
		voice = VoiceChat.new()
		voice.name = "VoiceChat"
		add_child(voice)
		voice.setup(peer_id, true, world)
	else:
		set_physics_process(false)


func setup_network(id: int, local: bool, p_name: String, spawn_index: int = 0) -> void:
	peer_id = id
	is_local = local
	display_name = p_name
	_spawn_index = spawn_index
	name = str(id)


func _build_body() -> void:
	collision_shape = CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = RADIUS
	capsule.height = 1.78
	collision_shape.shape = capsule
	collision_shape.position.y = 0.89
	add_child(collision_shape)

	body_visual = Node3D.new()
	body_visual.name = "Body"
	body_visual.visible = false
	add_child(body_visual)
	_body_mat = StandardMaterial3D.new()
	_body_mat.albedo_color = Color(0.11, 0.125, 0.13)
	_body_mat.roughness = 0.92
	_body_mat.metallic = 0.0
	var skin := StandardMaterial3D.new()
	skin.albedo_color = Color(0.23, 0.2, 0.18)
	skin.roughness = 0.95
	var torso := _capsule_part(Vector3(0, 1.08, 0), 0.23, 0.62, _body_mat)
	torso.rotation_degrees.x = -8.0
	_leg_l = _limb(Vector3(-0.13, 0.62, 0), 0.085, 0.62, _body_mat)
	_leg_r = _limb(Vector3(0.13, 0.62, 0), 0.085, 0.62, _body_mat)
	_limb(Vector3(-0.29, 1.15, 0), 0.06, 0.56, _body_mat).rotation_degrees.z = -10.0
	_limb(Vector3(0.29, 1.15, 0), 0.06, 0.56, _body_mat).rotation_degrees.z = 10.0
	# Hands read against dark walls and give wall-runs a little life.
	_limb(Vector3(-0.32, 0.83, -0.04), 0.065, 0.16, skin)
	_limb(Vector3(0.32, 0.83, -0.04), 0.065, 0.16, skin)


func _capsule_part(pos: Vector3, radius: float, height: float, mat: Material) -> MeshInstance3D:
	return _limb(pos, radius, height, mat)


func _limb(pos: Vector3, radius: float, height: float, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := CapsuleMesh.new()
	mesh.radius = radius
	mesh.height = height
	mesh.radial_segments = 8
	mesh.rings = 4
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	body_visual.add_child(mi)
	return mi


func _build_camera() -> void:
	camera_rig = Node3D.new()
	camera_rig.name = "CameraRig"
	camera_rig.position.y = EYE_HEIGHT
	add_child(camera_rig)
	camera = Camera3D.new()
	camera.name = "Camera"
	camera.fov = 79.0
	camera.near = 0.045
	camera.far = 240.0
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	camera_rig.add_child(camera)
	flashlight = SpotLight3D.new()
	flashlight.name = "Flashlight"
	flashlight.light_color = Color(1.0, 0.94, 0.84)
	flashlight.light_energy = 3.1
	flashlight.spot_range = 38.0
	flashlight.spot_angle = 42.0
	flashlight.spot_attenuation = 1.1
	flashlight.light_specular = 0.55
	flashlight.light_volumetric_fog_energy = 0.45
	flashlight.shadow_enabled = Game.quality >= Game.Quality.MEDIUM
	flashlight.shadow_bias = 0.025
	flashlight.position = Vector3(0.09, -0.09, -0.03)
	camera.add_child(flashlight)
	_set_flashlight(true)
	var attributes := CameraAttributesPractical.new()
	attributes.dof_blur_far_enabled = false
	attributes.auto_exposure_enabled = false
	camera.attributes = attributes


func _unhandled_input(event: InputEvent) -> void:
	if not is_local or _dead:
		return
	if event is InputEventMouseMotion and Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
		view_yaw -= event.relative.x * Game.mouse_sensitivity
		pitch = clampf(pitch - event.relative.y * Game.mouse_sensitivity, deg_to_rad(-86.0), deg_to_rad(86.0))
		rotation.y = view_yaw
	elif event.is_action_pressed("turn_180"):
		turn_requested = true
	elif event.is_action_pressed("push_off"):
		push_requested = true
	elif event.is_action_pressed("flashlight"):
		_set_flashlight(not flashlight_on)
	elif event.is_action_pressed("voice_ptt"):
		if voice:
			voice.set_ptt(true)
	elif event.is_action_released("voice_ptt"):
		if voice:
			voice.set_ptt(false)


func _physics_process(delta: float) -> void:
	if not is_local or _dead:
		return
	_tick_timers(delta)
	if absf(turn_remaining) > 0.001:
		var turn_step := signf(turn_remaining) * minf(absf(turn_remaining), PI * delta / 0.42)
		view_yaw += turn_step
		turn_remaining -= turn_step
		rotation.y = view_yaw
		pitch = move_toward(pitch, clampf(pitch, -0.45, 0.45), delta * 1.5)
	if mantle_time > 0.0:
		_process_mantle(delta)
		_post_move(delta)
		return

	was_grounded = grounded
	grounded = is_on_floor()
	var input_vec := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var wish := (global_transform.basis * Vector3(input_vec.x, 0, input_vec.y))
	wish.y = 0
	wish = wish.normalized() if wish.length_squared() > 0.01 else Vector3.ZERO
	var hvel := Vector3(velocity.x, 0, velocity.z)
	var speed := hvel.length()

	if Input.is_action_just_pressed("jump") and not sliding:
		jump_buffer = 0.17
	if sliding:
		jump_buffer = 0.0
	if grounded:
		coyote = 0.14
		air_time = 0.0
	else:
		coyote = maxf(0.0, coyote - delta)
		air_time += delta

	# Smooth, automatic acceleration. Letting go of input is the only brake.
	if grounded and wallrun == 0:
		if input_vec.y < -0.1:
			speed_build = minf(1.0, speed_build + delta * 1.35 * -input_vec.y)
		else:
			speed_build = maxf(0.0, speed_build - delta * 2.4)
	else:
		speed_build = maxf(speed_build, 0.55)

	var crouching := Input.is_action_pressed("crouch") or Input.is_key_pressed(KEY_CTRL)
	if grounded and crouching and speed > 5.2 and not sliding:
		sliding = true
		Sfx.play_3d("slide_cloth", global_position, -8.0, randf_range(0.95, 1.05))
	if sliding and (not crouching or speed < 2.2):
		sliding = false
	if sliding:
		jump_buffer = 0.0
	_update_capsule(crouching or sliding)

	if grounded and wallrun == 0:
		var forward_amount := maxf(0.0, -input_vec.y)
		var forward_speed := lerpf(3.0, MAX_RUN, speed_build)
		var target_speed := lerpf(2.8, forward_speed, forward_amount) * input_vec.length()
		if crouching:
			target_speed *= 0.45
		if sliding:
			target_speed = maxf(speed - delta * 2.0, 0.0)
		var accel := 36.0 if speed <= target_speed + 0.2 else 32.0
		if sliding:
			accel = 1.2
		var desired := wish * target_speed
		hvel = hvel.move_toward(desired, accel * delta)
		if wish.length_squared() < 0.01 and not sliding:
			hvel = hvel.move_toward(Vector3.ZERO, 17.0 * delta)
		velocity.y = minf(velocity.y, 0.0)
	else:
		# Air control is intentionally weak but not absent.
		var air_accel := 5.0 if wallrun == 0 else 0.9
		hvel += wish * air_accel * delta * maxf(speed, 4.0) * 0.22
		var air_limit := 12.5 if forward_boost_time > 0.0 else MAX_RUN + 2.0
		if hvel.length() > air_limit:
			hvel = hvel.normalized() * air_limit

	velocity.x = hvel.x
	velocity.z = hvel.z
	if turn_requested:
		hvel = _handle_turn(hvel)
		velocity.x = hvel.x
		velocity.z = hvel.z
	turn_requested = false

	# Wall-run state machine.
	if wallrun != 0:
		_update_wallrun(delta, wish)
	elif not grounded and wall_cooldown <= 0.0 and air_time > 0.08:
		_try_start_wallrun(hvel, speed)

	if wallrun == 0:
		if grounded or air_time > 0.0:
			velocity.y -= Game.GRAVITY * delta
		if grounded and velocity.y < 0.0:
			velocity.y = -1.0

	# Hold either control throughout preparation; losing the surface cancels it.
	if vault_pending > 0.0:
		if not Input.is_action_pressed("jump") or sliding or not _has_low_surface():
			vault_pending = 0.0
		else:
			vault_pending -= delta
			if vault_pending <= 0.0:
				_apply_vault()
	if push_pending > 0.0:
		if not Input.is_action_pressed("push_off") or sliding or not _has_low_surface():
			push_pending = 0.0
		else:
			push_pending -= delta
			if push_pending <= 0.0:
				_apply_push()
	if not sliding and wallrun == 0:
		if push_pending <= 0.0 and vault_pending <= 0.0 and push_cooldown <= 0.0 and Input.is_action_pressed("push_off"):
			_try_push()
		elif vault_pending <= 0.0 and push_pending <= 0.0 and vault_cooldown <= 0.0 and Input.is_action_pressed("jump"):
			_try_vault(wish)
	push_requested = false

	if jump_buffer > 0.0:
		if wallrun == 1:
			_wall_jump(hvel)
		elif wallrun == 2:
			_vertical_jump()
		elif coyote > 0.0 and not sliding and vault_pending <= 0.0 and push_pending <= 0.0:
			velocity.y = JUMP_VELOCITY
			grounded = false
			coyote = 0.0
			jump_buffer = 0.0
			sliding = false
			land_dip = -0.04
			Sfx.play_3d("jump_cloth", global_position, -9.0, randf_range(0.96, 1.04))
			_spawn_dust(0.35)


	var impact := velocity.y
	move_and_slide()
	hvel = Vector3(velocity.x, 0, velocity.z)

	if not was_grounded and is_on_floor():
		_on_land(impact)
	if is_on_floor() and wallrun != 0:
		_end_wallrun()
	_update_steps(hvel, delta)
	_post_move(delta)


func _tick_timers(delta: float) -> void:
	jump_buffer = maxf(0.0, jump_buffer - delta)
	vault_cooldown = maxf(0.0, vault_cooldown - delta)
	push_cooldown = maxf(0.0, push_cooldown - delta)
	wall_cooldown = maxf(0.0, wall_cooldown - delta)
	landing_roll_time = maxf(0.0, landing_roll_time - delta)
	forward_boost_time = maxf(0.0, forward_boost_time - delta)
	shake = maxf(0.0, shake - delta * 1.8)
	land_dip = lerpf(land_dip, 0.0, 1.0 - exp(-delta * 9.0))
	fov_kick = lerpf(fov_kick, 0.0, 1.0 - exp(-delta * 5.0))
	neck_yaw = lerpf(neck_yaw, 0.0, 1.0 - exp(-delta * 7.5))
	neck_pitch = lerpf(neck_pitch, 0.0, 1.0 - exp(-delta * 6.0))


func _update_capsule(crouched: bool) -> void:
	var capsule: CapsuleShape3D = collision_shape.shape
	var target_h := 1.05 if crouched else 1.78
	capsule.height = lerpf(capsule.height, target_h, 0.35)
	collision_shape.position.y = capsule.height * 0.5
	camera_height = CROUCH_HEIGHT if crouched else EYE_HEIGHT


func _handle_turn(hvel: Vector3) -> Vector3:
	if wallrun == 1:
		var side := wall_side
		view_yaw += side * PI * 0.5
		rotation.y = view_yaw
		var away := (-wall_normal * 0.9 + wall_tangent * 0.3).normalized()
		var turn_speed := maxf(Vector2(hvel.x, hvel.z).length(), 6.0)
		hvel = away * turn_speed
		neck_yaw = -side * 0.45
		roll = side * 0.35
		_end_wallrun()
		Sfx.play_3d("wall_kick", global_position, -7.0)
	elif wallrun == 2:
		turn_remaining = PI
		hvel = wall_normal * 5.0
		velocity.y = clampf(velocity.y, -1.0, 1.2)
		neck_yaw = 0.0
		roll = 0.0
		_end_wallrun()
		Sfx.play_3d("wall_kick", global_position, -6.0)
	elif grounded:
		view_yaw += PI
		rotation.y = view_yaw
		neck_yaw = 0.35
		Sfx.play_3d("cloth_turn", global_position, -14.0)
	return hvel


func _wall_ahead() -> Dictionary:
	var fwd := -global_transform.basis.z
	fwd.y = 0.0
	if fwd.length_squared() < 0.001:
		return {}
	fwd = fwd.normalized()
	var best: Dictionary = {}
	var best_dist := INF
	for height in [0.45, 1.0, 1.5]:
		var from := global_position + Vector3.UP * float(height)
		var hit := _ray(from, from + fwd * 1.15)
		if hit.is_empty():
			continue
		var n: Vector3 = hit["normal"]
		if absf(n.y) > 0.35:
			continue
		var d := from.distance_to(hit["position"])
		if d < best_dist:
			best_dist = d
			best = hit
	return best


func _try_start_wallrun(hvel: Vector3, speed: float) -> void:
	if speed < 3.0 or velocity.y < -9.0:
		return
	var origin := global_position + Vector3.UP * 1.05
	var right := global_transform.basis.x
	var left_hit := _ray(origin, origin - right * 1.15)
	var right_hit := _ray(origin, origin + right * 1.15)
	# Holding Space checks the wall ahead every physics tick. Looking up is no
	# longer required; only the surface, some forward speed and not looking down.
	var front_hit := _wall_ahead()
	if not front_hit.is_empty() and Input.is_action_pressed("jump") and speed > 3.2 and hvel.dot(-Vector3(front_hit["normal"])) > 2.5:
		var n: Vector3 = front_hit["normal"]
		wallrun = 2
		wall_normal = n
		wall_time = 0.0
		velocity.y = maxf(velocity.y, 5.8 + minf(speed, MAX_RUN) * 0.25)
		jump_buffer = 0.0
		wall_cooldown = 0.4
		neck_pitch = -0.16
		fov_kick = 5.0
		Sfx.play_3d("wallrun_start", global_position, -8.0)
		wallrun_started.emit(true)
		return
	var hit: Dictionary = {}
	var side := 0
	if not left_hit.is_empty():
		hit = left_hit
		side = -1
	elif not right_hit.is_empty():
		hit = right_hit
		side = 1
	if hit.is_empty():
		return
	var n2: Vector3 = hit["normal"]
	if absf(n2.y) > 0.25:
		return
	if hvel.dot(n2) > 1.0:
		return
	var entry_tangent := n2.cross(Vector3.UP).normalized()
	var entry_speed := absf(hvel.dot(entry_tangent))
	if entry_speed < 2.8:
		return
	wallrun = 1
	wall_run_speed = entry_speed
	velocity.y = clampf(velocity.y, 1.2, 2.2)
	jump_buffer = 0.0
	wall_side = side
	wall_normal = n2
	wall_tangent = n2.cross(Vector3.UP).normalized()
	if wall_tangent.dot(hvel) < 0.0:
		wall_tangent = -wall_tangent
	wall_time = 0.0
	neck_yaw = side * 0.14
	Sfx.play_3d("wallrun_start", global_position, -8.0)
	wallrun_started.emit(false)


func _update_wallrun(delta: float, wish: Vector3) -> void:
	wall_time += delta
	if wallrun == 1:
		var check := _ray(global_position + Vector3.UP, global_position + Vector3.UP - wall_normal * 1.35)
		if check.is_empty() and wall_time > 0.18:
			_end_wallrun()
			return
		if not check.is_empty():
			wall_normal = check["normal"]
		wall_run_speed = maxf(0.0, wall_run_speed - delta * 0.9)
		var new_tangent := wall_normal.cross(Vector3.UP).normalized()
		if new_tangent.dot(wall_tangent) < 0.0:
			new_tangent = -new_tangent
		wall_tangent = new_tangent
		var along := wall_tangent * wall_run_speed
		velocity.x = along.x - wall_normal.x * 0.7
		velocity.z = along.z - wall_normal.z * 0.7
		velocity.y -= delta * 4.2
		if wall_time > 1.65:
			_end_wallrun()
	else:
		var check2 := _ray(global_position + Vector3.UP * 1.1, global_position + Vector3.UP * 1.1 - wall_normal * 1.1)
		if check2.is_empty():
			_end_wallrun()
			return
		wall_normal = check2["normal"]
		velocity.y -= Game.GRAVITY * 0.65 * delta
		var into := -wall_normal * 1.2
		velocity.x = into.x + wish.x * 0.4
		velocity.z = into.z + wish.z * 0.4
		# The lip is caught automatically if the player keeps pushing upward.
		if wall_time > 0.32 and Input.is_action_pressed("jump"):
			if _try_ledge_mantle():
				return
		if wall_time > 1.2 or velocity.y <= 0.0:
			_end_wallrun()


func _end_wallrun() -> void:
	if wallrun != 0:
		wall_cooldown = 0.28
		wallrun = 0
		wall_time = 0.0
		roll = -roll * 0.4


func _wall_jump(hvel: Vector3) -> void:
	var speed2 := maxf(hvel.length(), 5.5)
	var out := wall_normal * 5.4 + wall_tangent * speed2 * 0.72 + Vector3.UP * 5.1
	velocity = out
	jump_buffer = 0.0
	neck_yaw = -wall_side * 0.3
	roll = wall_side * 0.3
	_end_wallrun()
	Sfx.play_3d("wall_kick", global_position, -6.0)
	_spawn_dust(0.5)


func _vertical_jump() -> void:
	velocity = wall_normal * 5.0 + Vector3.UP * 5.5
	jump_buffer = 0.0
	neck_pitch = 0.12
	_end_wallrun()
	Sfx.play_3d("wall_kick", global_position, -6.0)


func _has_low_surface() -> bool:
	var fwd := -global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var low := _ray(global_position + Vector3.UP * 0.48, global_position + Vector3.UP * 0.48 + fwd * 1.0)
	if low.is_empty():
		return false
	var probe: Vector3 = low["position"] + fwd * 0.10
	probe.y = global_position.y
	var top := _ray(probe + Vector3.UP * 0.89, probe + Vector3.UP * 0.12)
	if top.is_empty() or Vector3(top["normal"]).y < 0.9:
		return false
	var top_height: float = top["position"].y - global_position.y
	return top_height >= 0.15 and top_height <= 0.89


func _try_vault(_wish: Vector3) -> void:
	if vault_pending > 0.0 or wallrun != 0 or not _has_low_surface():
		return
	vault_pending = 0.32
	jump_buffer = 0.0
	Sfx.play_3d("vault_anticipation", global_position, -16.0)


func _apply_vault() -> void:
	# Vertical impulse only; retain a small part of existing momentum, no forward boost.
	velocity.x *= 0.2
	velocity.z *= 0.2
	velocity.y = maxf(velocity.y, 6.0)
	vault_cooldown = 0.6
	land_dip = -0.08
	Sfx.play_3d("vault", global_position, -8.0)
	vault_performed.emit()
	_spawn_dust(0.4)


func _try_push() -> void:
	if push_cooldown > 0.0 or wallrun != 0 or not _has_low_surface():
		return
	push_pending = 0.30
	Sfx.play_3d("vault_anticipation", global_position, -16.0)


func _apply_push() -> void:
	var fwd := -global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	velocity.x = fwd.x * 11.5
	velocity.z = fwd.z * 11.5
	velocity.y = maxf(velocity.y, 4.0)
	forward_boost_time = 0.8
	push_cooldown = 0.75
	land_dip = -0.04
	Sfx.play_3d("push_off", global_position, -6.0)
	_spawn_dust(0.55)


func _try_ledge_mantle() -> bool:
	var fwd := -wall_normal
	var from := global_position + Vector3.UP * 2.1 + fwd * 0.85
	var hit := _ray(from, from - Vector3.UP * 2.4)
	if hit.is_empty():
		return false
	var n: Vector3 = hit["normal"]
	if n.y < 0.65:
		return false
	var y: float = hit["position"].y
	if y < global_position.y + 0.55 or y > global_position.y + 2.05:
		return false
	mantle_start = global_position
	mantle_target = hit["position"] + Vector3.UP * 0.04
	mantle_time = mantle_duration
	velocity = Vector3.ZERO
	_end_wallrun()
	Sfx.play_3d("mantle", global_position, -8.0)
	return true


func _process_mantle(delta: float) -> void:
	mantle_time -= delta
	var t := clampf(1.0 - mantle_time / mantle_duration, 0.0, 1.0)
	var smooth := t * t * (3.0 - 2.0 * t)
	global_position = mantle_start.lerp(mantle_target, smooth) + Vector3.UP * sin(t * PI) * 0.25
	if mantle_time <= 0.0:
		velocity = -global_transform.basis.z * 2.5
		land_dip = 0.09
		_spawn_dust(0.35)


func _on_land(impact_speed: float) -> void:
	var rolled := Input.is_action_pressed("crouch") and impact_speed < -3.0
	if rolled:
		landing_roll_time = 0.55
		Sfx.play_3d("slide_cloth", global_position, -8.0)
	if impact_speed < -3.0:
		land_dip = -clampf((-impact_speed - 3.0) * (0.02 if rolled else 0.035), 0.04, 0.45)
		shake = clampf(-impact_speed * (0.008 if rolled else 0.02), 0.04, 0.35)
		Sfx.play_3d("land_hard" if impact_speed < -8.0 else "land_soft", global_position, clampf(impact_speed * 0.6, -16.0, -5.0))
		landed.emit(impact_speed)
		_spawn_dust(clampf(-impact_speed * 0.06, 0.2, 0.8))
	if impact_speed < (-20.0 if rolled else -16.0):
		_die("fell")


func _die(_cause: String) -> void:
	if _dead:
		return
	_dead = true
	velocity = Vector3.ZERO
	fell.emit()
	await get_tree().create_timer(1.2).timeout
	global_position = world.get_spawn_position(_spawn_index) if world else Vector3(0, 0.1, 7)
	velocity = Vector3.ZERO
	speed_build = 0.0
	_dead = false


func _update_steps(hvel: Vector3, _delta: float) -> void:
	if not grounded:
		return
	var speed := hvel.length()
	if speed < 0.4:
		return
	step_accum += speed * get_physics_process_delta_time()
	var stride := lerpf(0.68, 1.12, clampf(speed / MAX_RUN, 0.0, 1.0))
	if sliding:
		stride *= 1.7
	if step_accum >= stride:
		step_accum = fmod(step_accum, stride)
		var surface := world.floor_material_at(global_position) if world else "concrete"
		Sfx.play_footstep(surface, global_position, speed, surface == "water")
		if speed > 7.0:
			_spawn_dust(0.16)


func _post_move(delta: float) -> void:
	var speed := Vector2(velocity.x, velocity.z).length()
	# Distance-based head bob, not a camera-attached animation.
	if grounded and speed > 0.4:
		bob_phase += delta * lerpf(5.0, 10.5, clampf(speed / MAX_RUN, 0.0, 1.0))
	var bob_amount := clampf(speed / MAX_RUN, 0.0, 1.0) * (0.55 if not sliding else 0.25)
	var bob_y := sin(bob_phase * 2.0) * 0.026 * bob_amount
	var bob_x := cos(bob_phase) * 0.035 * bob_amount
	var target_roll := 0.0
	if wallrun == 1:
		target_roll = wall_side * deg_to_rad(13.0) + sin(wall_time * 2.4) * 0.022
	elif wallrun == 2:
		target_roll = sin(wall_time * 3.0) * 0.035
	if landing_roll_time > 0.0:
		target_roll += sin((1.0 - landing_roll_time / 0.55) * PI) * 0.16
	var input_x := Input.get_axis("move_left", "move_right") if is_local else 0.0
	target_roll += -input_x * clampf(speed / MAX_RUN, 0.0, 1.0) * 0.025
	roll = lerp_angle(roll, target_roll, 1.0 - exp(-delta * 7.0))
	var target_fov := 79.0 + clampf(speed / MAX_RUN, 0.0, 1.0) * 9.0
	if wallrun != 0:
		target_fov += 4.0
	if sliding:
		target_fov += 6.0
	target_fov += fov_kick
	camera.fov = lerpf(camera.fov, target_fov, 1.0 - exp(-delta * 5.0))
	var target_height := camera_height + bob_y + land_dip
	if wallrun == 2:
		target_height -= 0.12
	camera_rig.position.y = lerpf(camera_rig.position.y, target_height, 1.0 - exp(-delta * 14.0))
	camera_rig.position.x = lerpf(camera_rig.position.x, bob_x, 1.0 - exp(-delta * 10.0))
	var shake_vec := Vector3(randf_range(-1, 1), randf_range(-1, 1), 0) * shake * 0.03
	camera.rotation = Vector3(pitch + neck_pitch + shake_vec.y, neck_yaw + shake_vec.x, roll)
	# Body faces travel direction, not necessarily the camera, with a soft neck limit.
	var flat := Vector3(velocity.x, 0, velocity.z)
	if flat.length_squared() > 0.3:
		var target_body_yaw := atan2(-flat.x, -flat.z)
		var rel := wrapf(target_body_yaw - view_yaw, -PI, PI)
		rel = clampf(rel, deg_to_rad(-72.0), deg_to_rad(72.0))
		body_visual.rotation.y = lerp_angle(body_visual.rotation.y, rel, 1.0 - exp(-delta * 8.0))
	var stride := sin(bob_phase) * clampf(speed / MAX_RUN, 0.0, 1.0) * 0.7
	if grounded:
		_leg_l.rotation.x = stride
		_leg_r.rotation.x = -stride
	else:
		_leg_l.rotation.x = lerpf(_leg_l.rotation.x, -0.35, delta * 5.0)
		_leg_r.rotation.x = lerpf(_leg_r.rotation.x, 0.45, delta * 5.0)
	body_visual.position.y = absf(cos(bob_phase)) * 0.025 * bob_amount
	body_visual.visible = false

	_net_timer -= delta
	if _net_timer <= 0.0 and Net.is_online():
		_net_timer = 1.0 / 30.0
		Net.submit_local_state(global_position, velocity, view_yaw, pitch, _pack_flags())
		_last_sent_pos = global_position
	if global_position.y < -38.0:
		_die("void")


func _set_flashlight(on: bool) -> void:
	flashlight_on = on
	if flashlight:
		flashlight.visible = on
		flashlight.shadow_enabled = Game.quality >= Game.Quality.MEDIUM


func _on_quality_changed(_level: int) -> void:
	if flashlight:
		flashlight.shadow_enabled = Game.quality >= Game.Quality.MEDIUM


func _pack_flags() -> int:
	var f := 0
	if grounded: f |= 1
	if wallrun == 1: f |= 2
	if wallrun == 2: f |= 4
	if sliding: f |= 8
	if Input.is_action_pressed("crouch"): f |= 16
	if flashlight_on: f |= 32
	return f


func _ray(from: Vector3, to: Vector3) -> Dictionary:
	var space := get_world_3d().direct_space_state
	if space == null:
		return {}
	var q := PhysicsRayQueryParameters3D.create(from, to, 1)
	q.exclude = [get_rid()]
	q.hit_from_inside = true
	return space.intersect_ray(q)


func _spawn_dust(amount: float) -> void:
	# Hook for the dust system; implemented in fx/dust_field.gd.
	get_tree().call_group("dust", "kick", global_position, amount)


func respawn_at(p: Vector3) -> void:
	global_position = p
	velocity = Vector3.ZERO
	speed_build = 0.0
	land_dip = 0.0
	_dead = false