class_name RemotePlayer
extends Node3D
## Interpolated visual proxy for another reader. It never runs local physics.

var peer_id := 0
var display_name := "Reader"
var snapshots: Array[Dictionary] = []
var render_position := Vector3.ZERO
var render_velocity := Vector3.ZERO
var render_yaw := 0.0
var render_pitch := 0.0
var flags := 0
var body: Node3D
var head: Node3D
var flashlight_rig: Node3D
var flashlight: SpotLight3D
var leg_l: Node3D
var leg_r: Node3D
var name_label: Label3D
var _step_accum := 0.0
var _speaking := 0.0
var _last_pos := Vector3.ZERO


func setup(id: int, p_name: String, start_pos: Vector3) -> void:
	peer_id = id
	display_name = p_name
	name = str(id)
	position = start_pos
	render_position = start_pos
	_last_pos = start_pos
	_build()


func _build() -> void:
	add_to_group("players")
	body = Node3D.new()
	body.name = "Body"
	add_child(body)
	var cloth := StandardMaterial3D.new()
	cloth.albedo_color = Color(0.16, 0.19, 0.21)
	cloth.roughness = 0.9
	var skin := StandardMaterial3D.new()
	skin.albedo_color = Color(0.31, 0.27, 0.23)
	skin.roughness = 0.95
	var torso := _part(body, Vector3(0, 1.08, 0), 0.23, 0.64, cloth)
	torso.rotation_degrees.x = -7.0
	head = Node3D.new()
	head.position = Vector3(0, 1.56, 0)
	body.add_child(head)
	flashlight_rig = Node3D.new()
	flashlight_rig.name = "FlashlightRig"
	flashlight_rig.position = Vector3(0, 1.56, 0)
	add_child(flashlight_rig)
	flashlight = SpotLight3D.new()
	flashlight.name = "Flashlight"
	flashlight.light_color = Color(1.0, 0.94, 0.84)
	flashlight.light_energy = 2.4
	flashlight.spot_range = 32.0
	flashlight.spot_angle = 42.0
	flashlight.spot_attenuation = 1.1
	flashlight.light_volumetric_fog_energy = 0.35
	flashlight.shadow_enabled = false
	flashlight.position = Vector3(0.08, -0.08, -0.03)
	flashlight.visible = false
	flashlight_rig.add_child(flashlight)
	var head_mesh := _part(head, Vector3.ZERO, 0.14, 0.22, skin)
	head_mesh.rotation_degrees.x = 90.0
	leg_l = _part(body, Vector3(-0.13, 0.62, 0), 0.085, 0.62, cloth)
	leg_r = _part(body, Vector3(0.13, 0.62, 0), 0.085, 0.62, cloth)
	_part(body, Vector3(-0.29, 1.14, 0), 0.06, 0.56, cloth)
	_part(body, Vector3(0.29, 1.14, 0), 0.06, 0.56, cloth)
	name_label = Label3D.new()
	name_label.text = display_name
	name_label.font_size = 42
	name_label.pixel_size = 0.0025
	name_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	name_label.no_depth_test = false
	name_label.modulate = Color(0.78, 0.82, 0.78, 0.85)
	name_label.outline_size = 8
	name_label.outline_modulate = Color(0, 0, 0, 0.8)
	name_label.position = Vector3(0, 2.02, 0)
	name_label.visibility_range_end = 26.0
	add_child(name_label)


func _part(parent: Node3D, pos: Vector3, radius: float, height: float, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := CapsuleMesh.new()
	mesh.radius = radius
	mesh.height = height
	mesh.radial_segments = 8
	mesh.rings = 4
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


func push_state(pos: Vector3, vel: Vector3, yaw: float, pitch_: float, p_flags: int) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	snapshots.append({"t": now, "p": pos, "v": vel, "y": yaw, "pitch": pitch_, "f": p_flags})
	while snapshots.size() > 40:
		snapshots.pop_front()
	if snapshots.size() == 1:
		render_position = pos
		position = pos
		render_yaw = yaw


func _process(delta: float) -> void:
	var now := Time.get_ticks_msec() / 1000.0 - 0.11
	if snapshots.size() >= 2:
		while snapshots.size() > 2 and snapshots[1]["t"] <= now:
			snapshots.pop_front()
		var a: Dictionary = snapshots[0]
		var b: Dictionary = snapshots[1]
		var span: float = maxf(0.001, float(b["t"]) - float(a["t"]))
		var t := clampf((now - float(a["t"])) / span, 0.0, 1.25)
		render_position = (a["p"] as Vector3).lerp(b["p"], t)
		render_velocity = (a["v"] as Vector3).lerp(b["v"], t)
		render_yaw = lerp_angle(float(a["y"]), float(b["y"]), t)
		render_pitch = lerpf(float(a["pitch"]), float(b["pitch"]), t)
		flags = int(b["f"])
	elif snapshots.size() == 1:
		render_position = snapshots[0]["p"]
		render_velocity = snapshots[0]["v"]
		render_yaw = snapshots[0]["y"]
		render_pitch = snapshots[0]["pitch"]
		flags = snapshots[0]["f"]
	position = render_position
	rotation.y = render_yaw
	var speed := Vector2(render_velocity.x, render_velocity.z).length()
	var flat := Vector3(render_velocity.x, 0, render_velocity.z)
	if flat.length_squared() > 0.25:
		var target_body_yaw := atan2(-flat.x, -flat.z)
		var rel := clampf(wrapf(target_body_yaw - render_yaw, -PI, PI), deg_to_rad(-75.0), deg_to_rad(75.0))
		body.rotation.y = lerp_angle(body.rotation.y, rel, 1.0 - exp(-delta * 8.0))
	head.rotation.x = lerp_angle(head.rotation.x, -render_pitch * 0.35, 1.0 - exp(-delta * 8.0))
	var grounded_flag := (flags & 1) != 0
	if grounded_flag and speed > 0.4:
		_step_accum += speed * delta
		var stride_len := lerpf(0.7, 1.12, clampf(speed / 10.0, 0.0, 1.0))
		if _step_accum >= stride_len:
			_step_accum = fmod(_step_accum, stride_len)
			Sfx.play_footstep("carpet", global_position, speed, false)
	var phase := Time.get_ticks_msec() / 1000.0 * lerpf(4.0, 9.0, clampf(speed / 10.0, 0.0, 1.0))
	var swing := sin(phase) * clampf(speed / 10.0, 0.0, 1.0) * 0.65 if grounded_flag else 0.25
	leg_l.rotation.x = swing
	leg_r.rotation.x = -swing
	if (flags & 2) != 0:
		body.rotation.z = lerp_angle(body.rotation.z, 0.22, delta * 5.0)
	elif (flags & 4) != 0:
		body.rotation.z = lerp_angle(body.rotation.z, -0.14, delta * 5.0)
	else:
		body.rotation.z = lerp_angle(body.rotation.z, 0.0, delta * 5.0)
	_speaking = maxf(0.0, _speaking - delta * 1.8)
	if flashlight_rig:
		flashlight_rig.rotation.x = render_pitch
	if flashlight:
		flashlight.visible = (flags & 32) != 0
	name_label.modulate = Color(0.78, 0.82, 0.78, 0.85).lerp(Color(0.46, 0.9, 0.62, 1.0), clampf(_speaking * 3.0, 0.0, 1.0))
	_last_pos = render_position


func set_speaking(level: float) -> void:
	_speaking = maxf(_speaking, level)


func set_display_name(p_name: String) -> void:
	display_name = p_name
	if name_label:
		name_label.text = p_name