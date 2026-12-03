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
	check(world.floor_material_at(Vector3.ZERO) == "carpet", "surface lookup")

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

	# Held-Space wall bounce: a surface directly ahead must be detected and
	# produce an upward impulse.
	var wall := StaticBody3D.new()
	wall.collision_layer = 1
	wall.collision_mask = 0
	var wall_shape := CollisionShape3D.new()
	var wall_box := BoxShape3D.new()
	wall_box.size = Vector3(4.0, 3.0, 0.3)
	wall_shape.shape = wall_box
	wall.add_child(wall_shape)
	players.add_child(wall)
	wall.global_position = Vector3(0, 1.5, 5.9)
	await get_tree().physics_frame
	player.global_position = Vector3(0, 0.05, 7.0)
	player.view_yaw = 0.0
	player.rotation.y = 0.0
	player.velocity = Vector3.ZERO
	await get_tree().physics_frame
	var wall_hit := player._wall_ahead()
	check(not wall_hit.is_empty(), "held-space surface check finds wall")
	player.set_physics_process(false)
	player.grounded = false
	player.air_time = 0.2
	player.wallrun = 0
	player.wall_cooldown = 0.0
	player.wall_bounce_cooldown = 0.0
	player.velocity = Vector3.ZERO
	Input.action_press("jump")
	player._check_held_jump_surface(Vector3.ZERO)
	check(player.velocity.y >= 7.0, "held jump detects wall and launches upward")
	check(player.wall_bounce_cooldown > 0.0, "wall bounce has a repeat cooldown")
	Input.action_release("jump")
	player.velocity = Vector3.ZERO
	player.wall_bounce_cooldown = 0.0
	player.wall_cooldown = 0.0
	player._check_held_jump_surface(Vector3.ZERO)
	check(player.velocity.y == 0.0, "wall bounce requires held jump")
	wall.queue_free()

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