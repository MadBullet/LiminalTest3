extends Node
## Headless smoke test used locally and by GitHub Actions before export.

var failures: Array[String] = []
var checks := 0


func _ready() -> void:
	call_deferred("_run")


func check(condition: bool, label: String) -> void:
	checks += 1
	if condition:
		print("[OK] ", label)
	else:
		failures.append(label)
		push_error("[FAIL] " + label)


func _run() -> void:
	print("=== Liminal Stacks smoke test ===")
	Game.view_distance_chunks = 2
	Game.quality = Game.Quality.MEDIUM
	var main_scene: PackedScene = load("res://scenes/main.tscn")
	check(main_scene != null, "main scene loads")
	var main := main_scene.instantiate()
	get_tree().root.add_child(main)
	await get_tree().process_frame
	check(main.menu != null and main.hud != null, "menu and HUD construct")

	# Every generated PBR set must be present and loadable.
	var mat_ok := true
	for id in MatLib.DEF:
		for suffix in ["albedo", "normal", "roughness", "ao"]:
			var path := "res://assets/textures/%s/%s.png" % [id, suffix]
			if not ResourceLoader.exists(path):
				mat_ok = false
				push_error("missing " + path)
		var mat := MatLib.get_material("carpet")
		check(mat != null and mat.albedo_texture != null, "PBR material library")
		check(mat_ok, "all PBR texture sets exist")
		check(MatLib.get_material("water") != null, "water material")
		check(MatLib.get_material("light_panel") != null, "emissive fixture material")

	# Deterministic world generation.
	var players := Node3D.new()
	players.name = "TestPlayers"
	get_tree().root.add_child(players)
	var world := WorldGenerator.new()
	world.name = "TestWorld"
	get_tree().root.add_child(world)
	world.setup(24680, players)
	for i in range(4):
		await get_tree().process_frame
	check(world.chunks.size() >= 9, "initial chunk neighbourhood streams (%d chunks)" % world.chunks.size())
	check(world.chunks.has(Vector2i.ZERO), "origin chunk exists")
	var origin: WorldChunk = world.chunks.get(Vector2i.ZERO)
	check(origin != null, "origin chunk typed")
	if origin:
		check(origin._mesh_instance != null and origin._mesh_instance.mesh.get_surface_count() > 0, "architecture merged into surfaces")
		check(origin.lights.size() > 0, "light fixtures created")
		check(origin.zone == ZoneLibrary.Zone.GRAND_HALL, "spawn is a grand hall")
	var zone_a := ZoneLibrary.zone_at(80.0, -40.0)
	ZoneLibrary.configure(24680)
	var zone_b := ZoneLibrary.zone_at(80.0, -40.0)
	check(zone_a == zone_b, "zone sampling is deterministic")
	check(world.floor_material_at(Vector3.ZERO) == "concrete", "surface lookup")

	# Shift must not change the seed's fundamental layout identity.
	var old_zone := origin.zone if origin else -1
	world.apply_shift(Vector2i.ZERO, 1)
	check(origin.variant == 1 and origin.zone == old_zone, "world shift changes variant, not macro-zone")

	# Player rig and physics.
	var player := PlayerController.new()
	player.setup_network(1, true, "Tester", 0)
	player.world = world
	players.add_child(player)
	player.global_position = world.get_spawn_position(0)
	for i in range(20):
		await get_tree().physics_frame
	check(player.camera != null and player.camera.current, "first-person camera active")
	check(player.collision_shape != null, "player collision capsule")
	check(player.is_on_floor(), "player stands on generated floor")
	check(player.voice != null, "voice chat attached")
	check(player.flashlight != null and player.flashlight_on, "flashlight starts enabled")
	player._set_flashlight(false)
	check(not player.flashlight.visible and not player.flashlight_on, "flashlight toggles off")
	player._set_flashlight(true)
	check(player.flashlight.visible, "flashlight toggles on")
	check(player.MAX_RUN <= 8.0, "run speed is tuned for cautious exploration")

	# Holding jump must not bounce from a tall wall, but can vault a low flat top.
	player.set_physics_process(false)
	check(not player.body_visual.visible, "first-person body hidden")
	var wall := StaticBody3D.new()
	wall.collision_layer = 1
	var wall_shape := CollisionShape3D.new()
	var wall_box := BoxShape3D.new()
	wall_box.size = Vector3(4.0, 3.0, 0.3)
	wall_shape.shape = wall_box
	wall.add_child(wall_shape)
	players.add_child(wall)
	wall.global_position = Vector3(0, 1.5, 5.9)
	player.global_position = Vector3(0, 0.05, 7.0)
	player.rotation.y = 0.0
	await get_tree().physics_frame
	player.vault_pending = 0.0
	player.wallrun = 0
	player._try_vault(Vector3.FORWARD)
	check(player.vault_pending == 0.0, "tall wall cannot trigger held jump vault")
	wall_box.size.y = 0.7
	wall.global_position.y = 0.35
	await get_tree().physics_frame
	player._try_vault(Vector3.FORWARD)
	check(player.vault_pending >= 0.30, "low surface starts delayed upward push")
	player.velocity = Vector3(4.0, 0.0, 0.0)
	player._apply_vault()
	check(player.velocity.y >= 6.0 and absf(player.velocity.x) < 1.0 and absf(player.velocity.z) < 0.01, "Space push is upward without forward boost")
	player.vault_pending = 0.0
	player._try_push()
	check(player.push_pending >= 0.29, "E push requires longer anticipation")
	player._apply_push()
	check(player.velocity.z < -10.0 and player.velocity.y > 0.0, "E push carries player forward")
	player.push_pending = 0.0
	wall_box.size.y = 1.2
	wall.global_position.y = 0.6
	await get_tree().physics_frame
	player._try_vault(Vector3.FORWARD)
	check(player.vault_pending == 0.0, "surface above half height is rejected")
	wall.queue_free()
	player.wallrun = 2
	player.wall_normal = Vector3.BACK
	player.velocity = Vector3(0, 5, -3)
	var initial_yaw := player.view_yaw
	var kick := player._handle_turn(Vector3.FORWARD * 3.0)
	check(player.view_yaw == initial_yaw and player.turn_remaining > 3.0, "vertical wall turn is gradual")
	check(player.velocity.y < 1.21 and kick.z > 0.0, "vertical wall turn kicks away without excessive lift")
	player._on_land(-8.0)
	check(player.land_dip < 0.0 and player.land_dip >= -0.45, "landing dip points down and is bounded")
	Input.action_press("crouch")
	player._on_land(-8.0)
	check(player.landing_roll_time > 0.0, "held crouch triggers landing roll")
	Input.action_release("crouch")

	# Voice codec round-trip.
	var vc := VoiceChat.new()
	var pcm := PackedFloat32Array([0.0, 0.5, -0.5, 1.0, -1.0])
	var encoded := vc._encode_pcm16(pcm)
	check(encoded.size() == pcm.size() * 2, "voice frame is PCM16")
	var decoded := vc._decode_pcm16(encoded)
	check(decoded.size() == pcm.size() and absf(decoded[1] - 0.5) < 0.001, "voice codec round-trip")
	vc.free()

	# Networking can bind a local socket (Porthole/LAN path uses the same API).
	var err := Net.host_game(28765, "Tester", 13579)
	check(err == OK and Net.is_online() and Net.is_server(), "ENet host starts")
	Net.leave(false)
	check(not Net.is_online(), "ENet session closes cleanly")

	# Sound bank presence.
	var audio_ok := true
	for id in ["amb_amber", "amb_warm", "amb_cold", "amb_void", "step_carpet_0", "step_concrete_3", "step_water_2", "whisper", "book_drop", "deep_boom", "metal_groan", "land_hard"]:
		if not ResourceLoader.exists("res://assets/audio/%s.wav" % id):
			audio_ok = false
	check(audio_ok, "core sound bank present")

	main.queue_free()
	world.queue_free()
	players.queue_free()
	await get_tree().process_frame
	print("=== %d checks, %d failures ===" % [checks, failures.size()])
	if failures.is_empty():
		get_tree().quit(0)
	else:
		for f in failures:
			printerr(" - " + f)
		get_tree().quit(1)