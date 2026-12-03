extends Node
## Session orchestrator: menu -> world streaming -> players -> co-op state.

var world: WorldGenerator
var players_root: Node3D
var local_player: PlayerController
var menu: MainMenu
var hud: HUD
var ambience: Ambience
var presence: PresenceDirector
var _debug_visible := false
var _debug_timer := 0.0
var _in_world := false
var _paused := false
var _net_smoke := false
var _net_smoke_timer := 0.0


func _ready() -> void:
	_build_ui()
	Net.world_init.connect(_on_world_init)
	Net.peer_joined.connect(_on_peer_joined)
	Net.peer_left.connect(_on_peer_left)
	Net.remote_state.connect(_on_remote_state)
	Net.status.connect(_on_net_status)
	Net.connection_failed.connect(_on_connection_failed)
	Net.server_disconnected.connect(_on_server_disconnected)
	_parse_autostart()


func _build_ui() -> void:
	var menu_layer := CanvasLayer.new()
	menu_layer.layer = 10
	add_child(menu_layer)
	menu = MainMenu.new()
	menu.solo_requested.connect(_on_solo)
	menu.host_requested.connect(_on_host)
	menu.join_requested.connect(_on_join)
	menu_layer.add_child(menu)
	var hud_layer := CanvasLayer.new()
	hud_layer.layer = 5
	add_child(hud_layer)
	hud = HUD.new()
	hud.resume_requested.connect(_toggle_pause.bind(false))
	hud.disconnect_requested.connect(_return_to_menu.bind(""))
	hud.quit_requested.connect(func(): get_tree().quit())
	hud_layer.add_child(hud)


func _parse_autostart() -> void:
	# Useful for smoke tests and headless profiling on CI.
	var args := OS.get_cmdline_user_args()
	var seed := 0
	for i in range(args.size()):
		if args[i] == "--seed" and i + 1 < args.size():
			seed = int(args[i + 1])
	if "--net-smoke" in args:
		_net_smoke = true
	if "--quit-after" in args:
		var qi := args.find("--quit-after")
		var secs := float(args[qi + 1]) if qi + 1 < args.size() else 10.0
		get_tree().create_timer(secs).timeout.connect(func(): get_tree().quit())
	if "--solo" in args:
		call_deferred("_on_solo", seed)
	elif "--host" in args:
		call_deferred("_on_host", Game.DEFAULT_PORT, seed)
	elif "--join" in args:
		var idx := args.find("--join")
		var ip := args[idx + 1] if idx + 1 < args.size() else "127.0.0.1"
		call_deferred("_on_join", ip, Game.DEFAULT_PORT)


func _on_solo(seed: int) -> void:
	Game.player_name = Game.player_name if not Game.player_name.is_empty() else "Reader"
	var actual_seed := seed if seed != 0 else int(Time.get_unix_time_from_system()) ^ randi()
	_start_world(actual_seed, 1)


func _on_host(port: int, seed: int) -> void:
	var err := Net.host_game(port, Game.player_name, seed)
	if err != OK:
		menu.set_status("Не удалось открыть порт %d (код %d)" % [port, err])
		return
	_start_world(Net.world_seed, 1)


func _on_join(ip: String, port: int) -> void:
	if ip.is_empty():
		menu.set_status("Введите IP хоста")
		return
	menu.set_busy(true)
	menu.set_status("Подключение к %s:%d..." % [ip, port])
	var err := Net.join_game(ip, port, Game.player_name)
	if err != OK:
		menu.set_busy(false)
		menu.set_status("Ошибка подключения: %d" % err)


func _on_world_init(seed: int, _time: float, ids: Array, names: Array) -> void:
	menu.set_busy(false)
	_start_world(seed, Net.local_id())
	for i in range(ids.size()):
		var id := int(ids[i])
		if id != Net.local_id():
			_spawn_remote(id, str(names[i]))


func _start_world(seed: int, local_id: int) -> void:
	_clear_world()
	Game.world_seed = seed
	Game.in_game = true
	_in_world = true
	_paused = false
	players_root = Node3D.new()
	players_root.name = "Players"
	add_child(players_root)
	world = WorldGenerator.new()
	world.name = "World"
	add_child(world)
	world.setup(seed, players_root)
	world.zone_changed.connect(_on_zone_changed)
	local_player = PlayerController.new()
	local_player.setup_network(local_id, true, Game.player_name, maxi(0, local_id - 1))
	local_player.world = world
	players_root.add_child(local_player)
	local_player.global_position = world.get_spawn_position(maxi(0, local_id - 1))
	local_player.fell.connect(func(): hud.fade_out_in())
	if local_player.voice:
		local_player.voice.speaking.connect(_on_voice_speaking)
	ambience = Ambience.new()
	world.add_child(ambience)
	ambience.setup(world, local_player)
	presence = PresenceDirector.new()
	world.add_child(presence)
	presence.setup(world, local_player)
	var dust := DustField.new()
	local_player.camera_rig.add_child(dust)
	dust.position = Vector3.ZERO
	menu.visible = false
	hud.visible = true
	hud.show_pause(false)
	hud.set_status("")
	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)


func _spawn_remote(id: int, p_name: String) -> void:
	if players_root == null or players_root.has_node(str(id)):
		return
	var remote := RemotePlayer.new()
	remote.setup(id, p_name, world.get_spawn_position(id - 1) if world else Vector3.ZERO)
	players_root.add_child(remote)


func _on_peer_joined(id: int, p_name: String) -> void:
	if _in_world:
		_spawn_remote(id, p_name)


func _on_peer_left(id: int) -> void:
	if players_root and players_root.has_node(str(id)):
		players_root.get_node(str(id)).queue_free()
	if hud:
		hud.clear_voice_peer(id)


func _on_remote_state(id: int, pos: Vector3, vel: Vector3, yaw: float, pitch: float, flags: int) -> void:
	if players_root == null:
		return
	var node := players_root.get_node_or_null(str(id))
	if node and node is RemotePlayer:
		(node as RemotePlayer).push_state(pos, vel, yaw, pitch, flags)


func _on_voice_speaking(id: int, level: float) -> void:
	if id == Net.local_id():
		hud.set_local_speaking(level)
	else:
		hud.set_remote_speaking(id, level)
		var node := players_root.get_node_or_null(str(id)) if players_root else null
		if node and node is RemotePlayer:
			(node as RemotePlayer).set_speaking(level)


func _on_zone_changed(_zone: int, title: String, subtitle: String) -> void:
	hud.show_zone(title, subtitle)


func _on_net_status(text: String) -> void:
	if menu.visible:
		menu.set_status(text)
	if hud:
		hud.set_status(text)


func _on_connection_failed() -> void:
	menu.set_busy(false)
	_return_to_menu("Не удалось подключиться. Проверьте Porthole, IP и брандмауэр.")


func _on_server_disconnected() -> void:
	if _in_world:
		_return_to_menu("Соединение с хостом потеряно")


func _return_to_menu(message: String) -> void:
	_clear_world()
	Net.leave(false)
	_in_world = false
	Game.in_game = false
	_paused = false
	menu.visible = true
	menu.set_busy(false)
	menu.set_status(message)
	hud.show_pause(false)
	hud.visible = false
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)


func _clear_world() -> void:
	if local_player and local_player.voice:
		local_player.voice.shutdown()
	if world:
		world.queue_free()
		world = null
	if players_root:
		players_root.queue_free()
		players_root = null
	local_player = null
	ambience = null
	presence = null


func _unhandled_input(event: InputEvent) -> void:
	if not _in_world:
		return
	if event.is_action_pressed("pause"):
		_toggle_pause(not _paused)
	elif event.is_action_pressed("toggle_hud"):
		_debug_visible = not _debug_visible


func _toggle_pause(on: bool) -> void:
	if not _in_world:
		return
	_paused = on
	hud.show_pause(on)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE if on else Input.MOUSE_MODE_CAPTURED)
	if local_player:
		local_player.set_physics_process(not on)


func _process(delta: float) -> void:
	if _net_smoke:
		_net_smoke_timer -= delta
		if _in_world and local_player:
			Input.action_press("move_right")
		if _net_smoke_timer <= 0.0:
			_net_smoke_timer = 1.0
			var poses := PackedStringArray()
			if players_root:
				for child in players_root.get_children():
					if child is Node3D:
						var cp := (child as Node3D).global_position
						poses.append("%s@(%.1f,%.1f,%.1f)" % [child.name, cp.x, cp.y, cp.z])
			print("NET_SMOKE role=%s online=%s peers=%s players=%d chunks=%d poses=%s input=%s vel=%s phys=%s" % ["host" if Net.is_host else ("client" if Net.is_online() else "solo"), str(Net.is_online()), str(Net.player_names), players_root.get_child_count() if players_root else 0, world.chunks.size() if world else 0, ",".join(poses), str(Input.get_vector("move_left", "move_right", "move_forward", "move_back")), str(local_player.velocity) if local_player else "none", str(local_player.is_physics_processing()) if local_player else "none"])
	if not _in_world or local_player == null or world == null:
		return
	_debug_timer -= delta
	if _debug_timer <= 0.0:
		_debug_timer = 0.2
		var c := world.world_to_chunk(local_player.global_position)
		var zone := ZoneLibrary.zone_at(local_player.global_position.x, local_player.global_position.z)
		var zname: String = ZoneLibrary.data(zone)["name"]
		var text := "LIMINAL STACKS  |  %s\nxyz %.1f %.1f %.1f  chunk %d,%d\n%d fps  |  %.1f m/s  |  %s  |  %d chunks"
		text = text % [zname, local_player.global_position.x, local_player.global_position.y, local_player.global_position.z, c.x, c.y, Engine.get_frames_per_second(), Vector2(local_player.velocity.x, local_player.velocity.z).length(), Game.quality_name(), world.chunks.size()]
		if Net.is_online():
			text += "\nnet: %s  peers: %d" % ["host" if Net.is_host else "client", Net.player_names.size()]
		hud.set_debug(text, _debug_visible)
		if Net.is_online():
			hud.set_status("%s  ·  %s  ·  %d/4" % [zname, "HOST" if Net.is_host else "CLIENT", Net.player_names.size()])
		else:
			hud.set_status("%s  ·  %s" % [zname, Game.fmt_time(Game.world_time)])