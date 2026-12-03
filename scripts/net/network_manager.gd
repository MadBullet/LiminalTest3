extends Node
## ENet co-op session. Direct IP through Porthole: host is authoritative for the
## world seed, player roster and slow architectural "shifts".

signal world_init(seed: int, time: float, ids: Array, names: Array)
signal peer_joined(id: int, player_name: String)
signal peer_left(id: int)
signal remote_state(id: int, pos: Vector3, vel: Vector3, yaw: float, pitch: float, flags: int)
signal voice_received(id: int, seq: int, bytes: PackedByteArray)
signal connection_failed
signal server_disconnected
signal status(text: String)

const MAX_PLAYERS := 4

var peer: ENetMultiplayerPeer
var online := false
var is_host := false
var world_seed := 0
var player_names: Dictionary = {}
var local_name := "Reader"
var _join_timer := 0.0


func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)


func host_game(port: int, p_name: String, seed: int = 0) -> Error:
	leave(false)
	local_name = p_name
	player_names.clear()
	player_names[1] = p_name
	world_seed = (seed if seed != 0 else (int(Time.get_unix_time_from_system()) ^ (randi() << 16))) & 0x7fffffff
	peer = ENetMultiplayerPeer.new()
	var err := peer.create_server(port, MAX_PLAYERS - 1)
	if err != OK:
		peer = null
		return err
	multiplayer.multiplayer_peer = peer
	online = true
	is_host = true
	Game.world_time = 0.0
	status.emit("Hosting on port %d" % port)
	return OK


func join_game(ip: String, port: int, p_name: String) -> Error:
	leave(false)
	local_name = p_name
	peer = ENetMultiplayerPeer.new()
	var err := peer.create_client(ip, port)
	if err != OK:
		peer = null
		return err
	multiplayer.multiplayer_peer = peer
	online = true
	is_host = false
	_join_timer = 12.0
	status.emit("Connecting to %s:%d..." % [ip, port])
	return OK


func _process(delta: float) -> void:
	if _join_timer > 0.0:
		_join_timer -= delta
		if _join_timer <= 0.0 and online and not is_host and player_names.is_empty():
			status.emit("Connection timed out")
			leave(false)
			connection_failed.emit()


func _on_connected_to_server() -> void:
	status.emit("Synchronizing world...")
	register_player.rpc_id(1, local_name)


func _on_connection_failed() -> void:
	online = false
	is_host = false
	status.emit("Connection failed")
	connection_failed.emit()


func _on_server_disconnected() -> void:
	online = false
	is_host = false
	player_names.clear()
	status.emit("Disconnected")
	server_disconnected.emit()


func _on_peer_connected(id: int) -> void:
	if not is_host:
		return
	status.emit("Reader %d connected" % id)
	# The client sends its display name immediately; roster is finalized in register_player.


func _on_peer_disconnected(id: int) -> void:
	if not is_host:
		return
	if player_names.has(id):
		player_names.erase(id)
		despawn_player.rpc(id)
		peer_left.emit(id)


@rpc("any_peer", "call_remote", "reliable", 2)
func register_player(p_name: String) -> void:
	if not is_host:
		return
	var id := multiplayer.get_remote_sender_id()
	if id <= 0 or id == 1:
		return
	p_name = p_name.strip_edges().left(24)
	if p_name.is_empty():
		p_name = "Reader %d" % id
	player_names[id] = p_name
	var ids: Array = player_names.keys()
	var names: Array = []
	for pid in ids:
		names.append(player_names[pid])
	client_init.rpc_id(id, world_seed, Game.world_time, ids, names)
	# Existing clients learn about the newcomer.
	spawn_player.rpc(id, p_name)
	peer_joined.emit(id, p_name)
	# The newcomer learns about existing remote players.
	for pid in ids:
		if pid != id:
			spawn_player.rpc_id(id, pid, player_names[pid])


@rpc("authority", "call_remote", "reliable", 2)
func client_init(seed: int, time: float, ids: Array, names: Array) -> void:
	world_seed = seed
	Game.world_seed = seed
	Game.world_time = time
	player_names.clear()
	for i in range(ids.size()):
		player_names[ids[i]] = names[i]
	world_init.emit(seed, time, ids, names)
	status.emit("World synchronized")


@rpc("authority", "call_remote", "reliable", 2)
func spawn_player(id: int, p_name: String) -> void:
	if id == multiplayer.get_unique_id():
		return
	player_names[id] = p_name
	peer_joined.emit(id, p_name)


@rpc("authority", "call_remote", "reliable", 2)
func despawn_player(id: int) -> void:
	player_names.erase(id)
	peer_left.emit(id)


func submit_local_state(pos: Vector3, vel: Vector3, yaw: float, pitch: float, flags: int) -> void:
	if not online:
		return
	if is_host:
		relay_state.rpc(1, pos, vel, yaw, pitch, flags)
	else:
		submit_state.rpc_id(1, pos, vel, yaw, pitch, flags)


@rpc("any_peer", "call_remote", "unreliable_ordered", 0)
func submit_state(pos: Vector3, vel: Vector3, yaw: float, pitch: float, flags: int) -> void:
	if not is_host:
		return
	var id := multiplayer.get_remote_sender_id()
	if id <= 0:
		return
	relay_state.rpc(id, pos, vel, yaw, pitch, flags)
	remote_state.emit(id, pos, vel, yaw, pitch, flags)


@rpc("authority", "call_remote", "unreliable_ordered", 0)
func relay_state(id: int, pos: Vector3, vel: Vector3, yaw: float, pitch: float, flags: int) -> void:
	if id == multiplayer.get_unique_id():
		return
	remote_state.emit(id, pos, vel, yaw, pitch, flags)


func send_voice_frame(seq: int, bytes: PackedByteArray) -> void:
	if not online or bytes.is_empty():
		return
	if is_host:
		voice_frame.rpc(1, seq, bytes)
	else:
		submit_voice.rpc_id(1, seq, bytes)


@rpc("any_peer", "call_remote", "unreliable", 1)
func submit_voice(seq: int, bytes: PackedByteArray) -> void:
	if not is_host:
		return
	var id := multiplayer.get_remote_sender_id()
	if id <= 0 or bytes.size() > 1024:
		return
	voice_received.emit(id, seq, bytes)
	voice_frame.rpc(id, seq, bytes)


@rpc("authority", "call_remote", "unreliable", 1)
func voice_frame(id: int, seq: int, bytes: PackedByteArray) -> void:
	if id == multiplayer.get_unique_id():
		return
	voice_received.emit(id, seq, bytes)


func broadcast_world_shift(coord: Vector2i, variant: int) -> void:
	if online and is_host:
		world_shift.rpc(coord, variant)


@rpc("authority", "call_remote", "reliable", 2)
func world_shift(coord: Vector2i, variant: int) -> void:
	get_tree().call_group("world", "apply_shift", coord, variant)


func is_online() -> bool:
	return online


func is_server() -> bool:
	return not online or is_host


func local_id() -> int:
	if not online:
		return 1
	return multiplayer.get_unique_id()


func leave(notify: bool = true) -> void:
	if peer:
		multiplayer.multiplayer_peer = null
		peer = null
	online = false
	is_host = false
	_join_timer = 0.0
	player_names.clear()
	if notify:
		status.emit("Disconnected")
		server_disconnected.emit()


func local_addresses() -> Array:
	var out: Array = []
	for ip in IP.get_local_addresses():
		if ip.count(".") == 3 and not ip.begins_with("127.") and not ip.begins_with("169.254."):
			out.append(ip)
	return out