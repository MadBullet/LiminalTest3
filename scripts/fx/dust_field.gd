class_name DustField
extends GPUParticles3D
## Camera-following dust volume. Sells scale and light shafts without entities.


func _ready() -> void:
	add_to_group("dust")
	amount = [90, 150, 240, 340][Game.quality]
	lifetime = 9.0
	preprocess = 4.0
	randomness = 0.7
	local_coords = false
	visibility_aabb = AABB(Vector3(-16, -6, -16), Vector3(32, 12, 32))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(12.0, 3.5, 12.0)
	pm.direction = Vector3(0.15, -0.25, 0.1)
	pm.spread = 180.0
	pm.initial_velocity_min = 0.03
	pm.initial_velocity_max = 0.18
	pm.gravity = Vector3(0, -0.018, 0)
	pm.scale_min = 0.5
	pm.scale_max = 1.6
	pm.color = Color(0.72, 0.74, 0.69, 0.24)
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 0.35
	pm.turbulence_noise_scale = 1.4
	pm.turbulence_influence_min = 0.02
	pm.turbulence_influence_max = 0.08
	process_material = pm
	var quad := QuadMesh.new()
	quad.size = Vector2(0.018, 0.018)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.78, 0.8, 0.75, 0.32)
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.billboard_keep_scale = true
	quad.material = mat
	draw_pass_1 = quad
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func kick(_at: Vector3, _amount: float) -> void:
	# Dust is ambient; kicks are handled by footstep audio and a short-lived puff.
	pass