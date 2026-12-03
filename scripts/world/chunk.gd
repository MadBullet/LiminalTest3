class_name WorldChunk
extends Node3D
## One 24 x 24 m piece of the megastructure. Geometry is deterministic from
## (world seed, coordinate, variant); architecture is merged into one mesh.

const SIZE := 24.0
const HALF := SIZE * 0.5
const WALL_T := 0.3
const DIRS := [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]

var coord := Vector2i.ZERO
var world_seed := 0
var variant := 0
var zone := ZoneLibrary.Zone.GRAND_HALL
var subzone := 0.0
var height := 10.0
var rng := RandomNumberGenerator.new()
var lights: Array[OmniLight3D] = []
var fixture_count := 0
var book_count := 0
var _mesh_instance: MeshInstance3D
var _body: StaticBody3D
var _book_mesh: BoxMesh
var _paper_mesh: BoxMesh
var _light_states: Array[Dictionary] = []
var _time := 0.0
var _blackout := 0.0


func build(p_seed: int, p_coord: Vector2i, p_variant: int = 0) -> void:
	world_seed = p_seed
	coord = p_coord
	variant = p_variant
	name = "Chunk_%d_%d" % [coord.x, coord.y]
	position = Vector3(coord.x * SIZE, 0, coord.y * SIZE)
	rng.seed = Game.seed_for(world_seed, coord.x, coord.y, variant + 97)
	var center := Vector2(position.x, position.z)
	zone = ZoneLibrary.zone_at(center.x, center.y)
	subzone = ZoneLibrary.subzone_at(center.x, center.y)
	height = ZoneLibrary.height_for(zone, subzone)
	_build_architecture()
	_build_props()
	set_process(false)


func _build_architecture() -> void:
	var b := MeshBuilder.new()
	_book_mesh = BoxMesh.new()
	_book_mesh.size = Vector3.ONE
	_paper_mesh = BoxMesh.new()
	_paper_mesh.size = Vector3.ONE
	var zdata: Dictionary = ZoneLibrary.data(zone)
	var floor_mat: String = zdata["floor"]
	var wall_mat: String = zdata["wall"]
	var ceil_mat: String = zdata["ceiling"]
	var openings := _compute_openings()

	# Floor and ceiling. The void and collapsed sub-zones are deliberately incomplete.
	if zone == ZoneLibrary.Zone.VOID:
		_build_void_floor(b, floor_mat)
	else:
		if zone == ZoneLibrary.Zone.GRAND_HALL and coord != Vector2i.ZERO:
			# Open shaft with continuous perimeter paths between neighbouring chunks.
			for side in [-1.0, 1.0]:
				b.add_box(Vector3(side * 9.0, -0.18, 0), Vector3(6, 0.36, SIZE), floor_mat)
				b.add_box(Vector3(0, -0.18, side * 9.0), Vector3(12, 0.36, 6), floor_mat)
		else:
			b.add_box(Vector3(0, -0.18, 0), Vector3(SIZE, 0.36, SIZE), floor_mat)
		if zone == ZoneLibrary.Zone.GRAND_HALL:
			# A high broken ceiling exposes the depth of the structure.
			for side in [-1.0, 1.0]:
				b.add_box(Vector3(side * 9.0, height, 0), Vector3(6, 0.4, SIZE), "concrete")
		elif _has_ceiling_hole():
			var h := height
			b.add_box(Vector3(-6, h + 0.15, -6), Vector3(12, 0.3, 12), ceil_mat)
			b.add_box(Vector3(6, h + 0.15, -6), Vector3(12, 0.3, 12), ceil_mat)
			b.add_box(Vector3(-6, h + 0.15, 6), Vector3(12, 0.3, 12), ceil_mat)
			# One quadrant is simply absent.
		else:
			b.add_box(Vector3(0, height + 0.18, 0), Vector3(SIZE, 0.36, SIZE), ceil_mat)

	# Perimeter with shared, deterministic doorways.
	for dir in range(4):
		var neighbour: Vector2i = coord + DIRS[dir]
		var adjacent_zone := ZoneLibrary.zone_at(neighbour.x * SIZE, neighbour.y * SIZE)
		if zone == ZoneLibrary.Zone.GRAND_HALL and adjacent_zone == ZoneLibrary.Zone.GRAND_HALL:
			continue
		for seg in range(3):
			var open: bool = openings[dir][seg]
			_build_edge_piece(b, dir, seg, open, wall_mat, ceil_mat)

	# Structural rhythm: beams, columns and frames.
	match zone:
		ZoneLibrary.Zone.GRAND_HALL:
			# Concrete piers, suspended landings and glimpses of lower storeys.
			for x in [-9.5, 9.5]:
				for z in [-9.5, 9.5]:
					b.add_box(Vector3(x, height * 0.5 - 14.0, z), Vector3(1.0, height + 28.0, 1.0), "concrete")
			for side in [-1.0, 1.0]:
				b.add_box(Vector3(side * 8.0, 7.0, 0), Vector3(4, 0.45, SIZE), "concrete")
				b.add_box(Vector3(side * 8.0, -7.0, 0), Vector3(4, 0.45, SIZE), "concrete")
				b.add_box(Vector3(side * 8.0, 7.6, -8), Vector3(3.5, 1.2, 0.35), "concrete")
			_add_grand_parkour_route(b)
		ZoneLibrary.Zone.MAINTENANCE, ZoneLibrary.Zone.CISTERN:
			for x in [-9.0, 9.0]:
				for z in [-9.0, 9.0]:
					b.add_box(Vector3(x, height * 0.5, z), Vector3(0.55, height, 0.55), "concrete")
			# Overhead pipe runs; cylinders are visual only but read strongly in fog.
			for z in [-8.5, 8.5]:
				b.add_cylinder(Vector3(0, height - 0.75, z), 0.16, SIZE, "rust_metal", Vector3.RIGHT, 8)
				b.add_cylinder(Vector3(0, height - 1.15, z), 0.09, SIZE, "painted_metal", Vector3.RIGHT, 8)
		ZoneLibrary.Zone.VOID:
			pass

	# A stairwell that arrives at a sealed ceiling. The building does not explain itself.
	if zone in [ZoneLibrary.Zone.GRAND_HALL, ZoneLibrary.Zone.MAINTENANCE, ZoneLibrary.Zone.READING_ROOM] and rng.randf() < 0.24:
		_add_stairs_to_nowhere(b, wall_mat)

	_mesh_instance = MeshInstance3D.new()
	_mesh_instance.mesh = b.commit()
	_mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	_mesh_instance.visibility_range_end = Game.view_distance_chunks * SIZE + 18.0
	_mesh_instance.visibility_range_end_margin = 8.0
	add_child(_mesh_instance)

	_body = StaticBody3D.new()
	_body.collision_layer = 1
	_body.collision_mask = 0
	var foot_surface := "concrete"
	if floor_mat in ["carpet", "carpet_red"]:
		foot_surface = "carpet"
	elif floor_mat in ["ceramic_tile", "water"]:
		foot_surface = "water" if zone == ZoneLibrary.Zone.CISTERN else "wet"
	_body.set_meta("surface", foot_surface)
	var shape := CollisionShape3D.new()
	shape.shape = _mesh_instance.mesh.create_trimesh_shape()
	_body.add_child(shape)
	add_child(_body)

	# Base grime cards soften the procedural join between wall and floor.
	if zone != ZoneLibrary.Zone.VOID:
		_add_grime(zdata)


func _add_grand_parkour_route(b: MeshBuilder) -> void:
	# Repeatable variants of an ascending route over the shaft. Each step rises
	# less than a normal jump and connects the lower perimeter to the upper deck.
	var orientation := float(posmod(coord.x + coord.y, 2)) * PI * 0.5
	var basis := Basis(Vector3.UP, orientation)
	var variation := posmod(coord.x * 17 + coord.y * 31 + world_seed, 3)
	for i in range(6):
		var lateral := 0.0
		if variation == 1:
			lateral = 1.0 if i % 2 == 0 else -1.0
		elif variation == 2:
			lateral = -1.4 if i < 3 else 1.4
		var p := basis * Vector3(-5.6 + i * 2.2, 0.9 + i * 1.0, lateral)
		b.add_box(p, Vector3(1.7, 0.35, 2.4), "concrete", orientation)
	# A second climbing line continues from the +X upper deck to the 12 m landing.
	for i in range(5):
		var upper_step := basis * Vector3(8.0, 8.2 + i * 0.95, -7.0 + i * 2.0)
		b.add_box(upper_step, Vector3(1.8, 0.35, 1.7), "concrete", orientation)
	# A pair of wall-run panels and upper suspended bridges frame the void.
	for side in [-1.0, 1.0]:
		var panel := basis * Vector3(0.0, 3.4, side * 5.0)
		b.add_box(panel, Vector3(10.0, 4.0, 0.35), "concrete", orientation)
		var landing := basis * Vector3(side * 7.0, 12.0, side * 5.0)
		b.add_box(landing, Vector3(5.0, 0.45, 3.0), "concrete", orientation)


func _build_props() -> void:
	var b := MeshBuilder.new()
	var zdata: Dictionary = ZoneLibrary.data(zone)
	var books: Array[Transform3D] = []
	var book_colors: Array[Color] = []
	var papers: Array[Transform3D] = []

	match zone:
		ZoneLibrary.Zone.GRAND_HALL:
			_add_table(b, Vector3(0, 0, 0), 6.0, 1.4)
			for side in [-1.0, 1.0]:
				_add_shelf(b, books, book_colors, Vector3(side * 10.3, 0, -4.0), 0.0, 6.4, 3.4)
				_add_shelf(b, books, book_colors, Vector3(side * 10.3, 0, 4.0), 0.0, 6.4, 3.4)
			_add_low_crates(b, Vector3(-8.8, 0, 8.8))
		ZoneLibrary.Zone.STACKS:
			var along_x := rng.randf() < 0.5
			for row in [-1, 0, 1]:
				var offset := float(row) * 5.4
				for side in [-1.0, 1.0]:
					var p := Vector3(0, 0, offset + side * 0.65) if along_x else Vector3(offset + side * 0.65, 0, 0)
					_add_shelf(b, books, book_colors, p, PI * 0.5 if along_x else 0.0, 16.0, 4.8)
			# Cross-aisle obstacles for vaulting.
			if rng.randf() < 0.7:
				b.add_box(Vector3(0, 0.45, 8.5), Vector3(2.2, 0.9, 0.8), "dark_wood")
			_add_low_crates(b, Vector3(8.5, 0, -8.5))
		ZoneLibrary.Zone.READING_ROOM:
			for x in [-5.0, 5.0]:
				_add_table(b, Vector3(x, 0, 0), 4.0, 1.5)
				for z in [-3.0, 3.0]:
					_add_chair(b, Vector3(x + (1.8 if z > 0 else -1.8), 0, z), 0.0)
			for side in [-1.0, 1.0]:
				_add_shelf(b, books, book_colors, Vector3(side * 10.4, 0, 0), 0.0, 8.0, 3.0)
			# Green reading lamps, warm pools in the dust.
			for x in [-5.0, 5.0]:
				_add_banker_lamp(b, Vector3(x, 0.78, 0))
		ZoneLibrary.Zone.MAINTENANCE:
			for i in range(5):
				var p := Vector3(rng.randf_range(-9, 9), 0, rng.randf_range(-9, 9))
				if p.length() < 3.5:
					continue
				var s := rng.randf_range(0.8, 1.35)
				b.add_box(p + Vector3(0, s * 0.5, 0), Vector3(s, s, s), "rust_metal" if rng.randf() < 0.4 else "painted_metal")
			b.add_box(Vector3(0, 0.55, -9.8), Vector3(5.0, 1.1, 0.7), "concrete")
			_add_low_crates(b, Vector3(-7.5, 0, 7.5))
		ZoneLibrary.Zone.CISTERN:
			for x in [-6.0, 6.0]:
				for z in [-6.0, 6.0]:
					b.add_box(Vector3(x, 2.4, z), Vector3(0.7, 4.8, 0.7), "concrete")
			# Water is a separate transparent surface just above the tiles.
			var water := MeshInstance3D.new()
			var quad := QuadMesh.new()
			quad.size = Vector2(SIZE - 0.6, SIZE - 0.6)
			water.mesh = quad
			water.material_override = MatLib.get_material("water")
			water.rotation_degrees.x = -90.0
			water.position.y = 0.055
			water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(water)
			for i in range(9):
				papers.append(Transform3D(Basis(Vector3.UP, rng.randf_range(0, TAU)).scaled(Vector3(0.28, 0.008, 0.4)), Vector3(rng.randf_range(-10, 10), 0.075, rng.randf_range(-10, 10))))
		ZoneLibrary.Zone.VOID:
			# Broken wall-run panels over the abyss.
			for side in [-1.0, 1.0]:
				b.add_box(Vector3(side * 8.5, 3.0, 0), Vector3(0.35, 6.0, 12.0), "concrete")
			for i in range(4):
				var p2 := Vector3(rng.randf_range(-10, 10), rng.randf_range(-7, -2), rng.randf_range(-10, 10))
				b.add_box(p2, Vector3(rng.randf_range(1, 3), 0.4, rng.randf_range(1, 3)), "concrete")

	# Sparse paper debris makes scale and air movement readable.
	if zone != ZoneLibrary.Zone.VOID:
		for i in range(7):
			papers.append(Transform3D(Basis(Vector3.UP, rng.randf_range(0, TAU)).scaled(Vector3(0.28, 0.008, 0.4)), Vector3(rng.randf_range(-11, 11), 0.012, rng.randf_range(-11, 11))))

	var prop_mesh := b.commit()
	if prop_mesh.get_surface_count() > 0:
		var mi := MeshInstance3D.new()
		mi.mesh = prop_mesh
		mi.visibility_range_end = Game.view_distance_chunks * SIZE + 12.0
		mi.visibility_range_end_margin = 6.0
		add_child(mi)
		# Props are part of the static collision body so vaulting works on them.
		var body := StaticBody3D.new()
		body.collision_layer = 1
		body.collision_mask = 0
		var shape := CollisionShape3D.new()
		shape.shape = prop_mesh.create_trimesh_shape()
		body.add_child(shape)
		add_child(body)

	_add_books(books, book_colors)
	_add_papers(papers)
	_add_fixtures(zdata)


func _compute_openings() -> Array:
	var result: Array = []
	for dir in range(4):
		var row: Array = []
		for seg in range(3):
			row.append(_edge_open(dir, seg))
		result.append(row)
	return result


func _edge_hash(dir: int, seg: int) -> int:
	var a := coord
	var b: Vector2i = coord + DIRS[dir]
	if dir == 0:
		return Game.seed_for(world_seed, 1000 + a.x, a.y, seg)
	if dir == 2:
		return Game.seed_for(world_seed, 1000 + b.x, b.y, seg)
	if dir == 1:
		return Game.seed_for(world_seed, 2000 + a.y, a.x, seg)
	return Game.seed_for(world_seed, 2000 + b.y, b.x, seg)


func _edge_open(dir: int, seg: int) -> bool:
	var a := coord
	var b: Vector2i = coord + DIRS[dir]
	# The entry court and its four neighbours always share an open centre door.
	if seg == 1 and (a == Vector2i.ZERO or b == Vector2i.ZERO):
		return true
	return _edge_hash(dir, seg) % 100 < 57


func _build_edge_piece(b: MeshBuilder, dir: int, seg: int, open: bool, wall_mat: String, ceil_mat: String) -> void:
	var along := -HALF + 4.0 + float(seg) * 8.0
	var wall_h := height if zone != ZoneLibrary.Zone.VOID else minf(height, 8.0 + absf(subzone) * 8.0)
	var rot := 0.0 if dir % 2 == 0 else PI * 0.5
	var pos := Vector3.ZERO
	if dir == 0: pos = Vector3(along, 0, -HALF)
	elif dir == 2: pos = Vector3(along, 0, HALF)
	elif dir == 1: pos = Vector3(HALF, 0, along)
	else: pos = Vector3(-HALF, 0, along)
	if not open:
		b.add_box(pos + Vector3(0, wall_h * 0.5, 0), Vector3(8.0, wall_h, WALL_T), wall_mat, rot)
		_add_occluder(pos + Vector3(0, wall_h * 0.5, 0), Vector3(8.0, wall_h, WALL_T + 0.1), rot)
		# Occasional high interior window: lit, but never reachable.
		var hsh := Game.seed_for(world_seed + variant, coord.x * 13 + dir, coord.y * 17 + seg)
		if zone in [ZoneLibrary.Zone.GRAND_HALL, ZoneLibrary.Zone.READING_ROOM] and hsh % 13 == 0:
			var center := pos + Vector3(0, 0, 0)
			b.add_box(center + Vector3(0, 3.7, 0), Vector3(3.0, 1.8, WALL_T + 0.06), "painted_metal", rot)
			b.add_box(center + Vector3(0, 3.7, 0), Vector3(2.6, 1.4, WALL_T + 0.1), "light_panel", rot)
		return

	# Doorway: random width and height per shared edge, so both sides agree.
	var hsh2 := Game.seed_for(_edge_hash(dir, seg), 7, 0, 0)
	var door_w := 2.5 + float(hsh2 % 100) / 100.0 * 0.9
	var door_h := 2.9 + float((hsh2 / 100) % 100) / 100.0 * 0.9
	var side_w := (8.0 - door_w) * 0.5
	var left := pos - Vector3(door_w * 0.5 + side_w * 0.5, 0, 0)
	var right := pos + Vector3(door_w * 0.5 + side_w * 0.5, 0, 0)
	if dir % 2 == 1:
		left = pos - Vector3(0, 0, door_w * 0.5 + side_w * 0.5)
		right = pos + Vector3(0, 0, door_w * 0.5 + side_w * 0.5)
	b.add_box(left + Vector3(0, wall_h * 0.5, 0), Vector3(side_w, wall_h, WALL_T), wall_mat, rot)
	b.add_box(right + Vector3(0, wall_h * 0.5, 0), Vector3(side_w, wall_h, WALL_T), wall_mat, rot)
	b.add_box(pos + Vector3(0, door_h + (wall_h - door_h) * 0.5, 0), Vector3(door_w, wall_h - door_h, WALL_T), wall_mat, rot)
	# Dark metal threshold and lintel make doorways read at distance.
	var frame_mat := "painted_metal" if zone != ZoneLibrary.Zone.STACKS else "dark_wood"
	b.add_box(pos + Vector3(0, door_h + 0.08, 0), Vector3(door_w + 0.25, 0.16, WALL_T + 0.16), frame_mat, rot)
	if side_w > 0.35:
		var post_l := pos - Vector3(door_w * 0.5 + 0.06, 0, 0) if dir % 2 == 0 else pos - Vector3(0, 0, door_w * 0.5 + 0.06)
		var post_r := pos + Vector3(door_w * 0.5 + 0.06, 0, 0) if dir % 2 == 0 else pos + Vector3(0, 0, door_w * 0.5 + 0.06)
		b.add_box(post_l + Vector3(0, door_h * 0.5, 0), Vector3(0.12, door_h, WALL_T + 0.14), frame_mat, rot)
		b.add_box(post_r + Vector3(0, door_h * 0.5, 0), Vector3(0.12, door_h, WALL_T + 0.14), frame_mat, rot)


func _build_void_floor(b: MeshBuilder, floor_mat: String) -> void:
	# A central crossing and stubs toward open doors. Everything else is a fall.
	var along_x := rng.randf() < 0.5
	var bridge_len := SIZE
	b.add_box(Vector3(0, -0.2, 0), Vector3(bridge_len if along_x else 4.0, 0.4, 4.0 if along_x else bridge_len), floor_mat)
	# Broken side ledges and a lower maintenance catwalk.
	for side in [-1.0, 1.0]:
		var p := Vector3(0, -0.2, side * 10.0) if along_x else Vector3(side * 10.0, -0.2, 0)
		b.add_box(p, Vector3(10.0 if along_x else 3.5, 0.4, 3.5 if along_x else 10.0), floor_mat)
		b.add_box(p + Vector3(0, -1.2, 0), Vector3(1.1, 0.18, 12.0) if along_x else Vector3(12.0, 0.18, 1.1), "rust_metal")
	for i in range(4):
		var q := Vector3(rng.randf_range(-10, 10), -0.2, rng.randf_range(-10, 10))
		if absf(q.x) < 3.0 or absf(q.z) < 3.0:
			continue
		b.add_box(q, Vector3(rng.randf_range(1.5, 4.0), 0.4, rng.randf_range(1.5, 4.0)), floor_mat)


func _has_ceiling_hole() -> bool:
	if zone == ZoneLibrary.Zone.VOID:
		return false
	return subzone > 0.42 and rng.randf() < 0.32


func _add_grime(_zdata: Dictionary) -> void:
	var mat := MatLib.get_material("grime")
	for i in range(3):
		var q := QuadMesh.new()
		q.size = Vector2(rng.randf_range(2.5, 5.5), rng.randf_range(0.7, 1.4))
		var mi := MeshInstance3D.new()
		mi.mesh = q
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var side := rng.randi() % 4
		var along := rng.randf_range(-9.5, 9.5)
		match side:
			0:
				mi.position = Vector3(along, q.size.y * 0.5, -HALF + 0.17)
			1:
				mi.position = Vector3(along, q.size.y * 0.5, HALF - 0.17)
				mi.rotation.y = PI
			2:
				mi.position = Vector3(HALF - 0.17, q.size.y * 0.5, along)
				mi.rotation.y = PI * 0.5
			3:
				mi.position = Vector3(-HALF + 0.17, q.size.y * 0.5, along)
				mi.rotation.y = -PI * 0.5
		mi.visibility_range_end = 42.0
		add_child(mi)


func _add_shelf(b: MeshBuilder, books: Array, colors: Array, pos: Vector3, rot: float, length: float, shelf_h: float) -> void:
	var depth := 0.72
	var levels := maxi(2, int(shelf_h / 0.72))
	b.add_box(pos + Vector3(0, shelf_h * 0.5, 0), Vector3(0.16, shelf_h, depth), "dark_wood", rot)
	b.add_box(pos + Vector3(length, shelf_h * 0.5, 0).rotated(Vector3.UP, rot), Vector3(0.16, shelf_h, depth), "dark_wood", rot)
	# The upright above is offset in local space; build shelves and books in the same frame.
	for level in range(levels + 1):
		var y := 0.12 + float(level) * (shelf_h - 0.2) / float(levels)
		var local_center := Vector3(length * 0.5, y, 0)
		b.add_box(pos + local_center.rotated(Vector3.UP, rot), Vector3(length, 0.1, depth), "dark_wood", rot)
		if level == levels:
			continue
		var y0 := y + 0.08
		var cursor := 0.25
		while cursor < length - 0.3:
			var bw := rng.randf_range(0.055, 0.14)
			if cursor + bw > length - 0.2:
				break
			var bh := rng.randf_range(0.34, 0.62)
			var lean := rng.randf_range(-0.12, 0.12) if rng.randf() < 0.22 else 0.0
			var book_pos := pos + Vector3(cursor + bw * 0.5, y0 + bh * 0.5, 0).rotated(Vector3.UP, rot)
			var basis := Basis(Vector3.UP, rot + lean).scaled(Vector3(bw, bh, depth * 0.82))
			books.append(Transform3D(basis, book_pos))
			var tint := Color.from_hsv(rng.randf_range(0.02, 0.16), rng.randf_range(0.12, 0.48), rng.randf_range(0.35, 0.8))
			if rng.randf() < 0.25:
				tint = Color.from_hsv(rng.randf_range(0.25, 0.48), rng.randf_range(0.08, 0.35), rng.randf_range(0.3, 0.65))
			colors.append(tint)
			cursor += bw + rng.randf_range(0.006, 0.025)
			if rng.randf() < 0.12:
				cursor += rng.randf_range(0.1, 0.35)  # gaps in the collection
	book_count += books.size()
	_add_occluder(pos + Vector3(length * 0.5, shelf_h * 0.5, 0).rotated(Vector3.UP, rot), Vector3(length, shelf_h, depth), rot)


func _add_occluder(center: Vector3, size: Vector3, rot_y: float) -> void:
	var occ := OccluderInstance3D.new()
	var box := BoxOccluder3D.new()
	box.size = size
	occ.occluder = box
	occ.position = center
	occ.rotation.y = rot_y
	add_child(occ)


func _add_table(b: MeshBuilder, pos: Vector3, length: float, width: float) -> void:
	b.add_box(pos + Vector3(0, 0.74, 0), Vector3(length, 0.12, width), "dark_wood")
	for x in [-length * 0.42, length * 0.42]:
		for z in [-width * 0.38, width * 0.38]:
			b.add_box(pos + Vector3(x, 0.36, z), Vector3(0.12, 0.72, 0.12), "dark_wood")


func _add_chair(b: MeshBuilder, pos: Vector3, rot: float) -> void:
	b.add_box(pos + Vector3(0, 0.45, 0), Vector3(0.55, 0.09, 0.55), "dark_wood", rot)
	b.add_box(pos + Vector3(0, 0.85, -0.24).rotated(Vector3.UP, rot), Vector3(0.55, 0.75, 0.08), "dark_wood", rot)
	for x in [-0.22, 0.22]:
		for z in [-0.22, 0.22]:
			b.add_box(pos + Vector3(x, 0.22, z), Vector3(0.07, 0.44, 0.07), "dark_wood", rot)


func _add_banker_lamp(b: MeshBuilder, pos: Vector3) -> void:
	b.add_box(pos + Vector3(0, 0.04, 0), Vector3(0.36, 0.06, 0.2), "painted_metal")
	b.add_cylinder(pos + Vector3(0, 0.25, 0), 0.025, 0.42, "painted_metal", Vector3.UP, 6)
	b.add_box(pos + Vector3(0, 0.44, 0), Vector3(0.46, 0.12, 0.22), "light_panel")
	var light := _make_light(pos + Vector3(0, 0.55, 0), Color(1.0, 0.72, 0.4), 0.85, 7.0)
	light.light_specular = 0.6


func _add_low_crates(b: MeshBuilder, pos: Vector3) -> void:
	b.add_box(pos + Vector3(0, 0.45, 0), Vector3(1.25, 0.9, 1.25), "painted_metal")
	b.add_box(pos + Vector3(1.15, 0.32, 0.25), Vector3(0.9, 0.64, 0.9), "rust_metal")


func _add_stairs_to_nowhere(b: MeshBuilder, mat: String) -> void:
	var steps := 13
	var dir := rng.randi() % 4
	var base := Vector3.ZERO
	var along := Vector3.RIGHT
	if dir == 0:
		base = Vector3(-10.5, 0, -HALF + 0.4); along = Vector3.RIGHT
	elif dir == 1:
		base = Vector3(HALF - 0.4, 0, -10.5); along = Vector3.FORWARD
	elif dir == 2:
		base = Vector3(-10.5, 0, HALF - 0.4); along = Vector3.RIGHT
	else:
		base = Vector3(-HALF + 0.4, 0, -10.5); along = Vector3.FORWARD
	for i in range(steps):
		var p := base + along * (float(i) * 0.34) + Vector3(0, 0.14 + float(i) * 0.27, 0)
		b.add_box(p, Vector3(1.5, 0.28 + float(i) * 0.54, 0.36) if along == Vector3.RIGHT else Vector3(0.36, 0.28 + float(i) * 0.54, 1.5), mat)


func _add_books(transforms: Array, colors: Array) -> void:
	if transforms.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = _book_mesh
	mm.instance_count = transforms.size()
	for i in range(transforms.size()):
		mm.set_instance_transform(i, transforms[i])
		mm.set_instance_color(i, colors[i])
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = MatLib.get_material("book_spines")
	mi.visibility_range_end = 65.0
	mi.visibility_range_end_margin = 8.0
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	add_child(mi)


func _add_papers(transforms: Array) -> void:
	if transforms.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = _paper_mesh
	mm.instance_count = transforms.size()
	for i in range(transforms.size()):
		mm.set_instance_transform(i, transforms[i])
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = MatLib.get_material("paper")
	mi.visibility_range_end = 45.0
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _add_fixtures(zdata: Dictionary) -> void:
	var color: Color = zdata["light"]
	var energy: float = zdata["light_energy"]
	if zone == ZoneLibrary.Zone.VOID:
		# Sparse wall brackets; some are dead.
		for i in range(2):
			var side := -1.0 if i == 0 else 1.0
			var p := Vector3(side * 11.3, 4.5 + float(i) * 2.0, 0)
			_add_wall_fixture(p, color, energy * 0.75, side)
		return
	if zone == ZoneLibrary.Zone.GRAND_HALL:
		for x in [-8.0, 8.0]:
			for z in [-7.0, 7.0]:
				_add_ceiling_panel(Vector3(x, 6.78, z), color, energy)
		return
	# Two to four fixtures per chunk, alternating panels and bare hanging lamps.
	for x in [-6.0, 6.0]:
		for z in [-6.0, 6.0]:
			if rng.randf() < 0.18:
				continue
			var p := Vector3(x + rng.randf_range(-1.5, 1.5), height, z + rng.randf_range(-1.5, 1.5))
			if rng.randf() < 0.55:
				_add_ceiling_panel(p, color, energy)
			else:
				_add_hanging_fixture(p, color, energy * 0.9)
	# Reading rooms get practical lamps (created with props) and a softer ceiling fill.
	if zone == ZoneLibrary.Zone.READING_ROOM:
		_make_light(Vector3(0, height - 0.6, 0), color, energy * 0.55, 13.0)


func _add_ceiling_panel(p: Vector3, color: Color, energy: float) -> void:
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(2.4, 0.07, 0.62)
	mi.mesh = box
	mi.material_override = MatLib.get_material("light_panel")
	mi.position = p - Vector3(0, 0.06, 0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	var light := _make_light(p - Vector3(0, 0.35, 0), color, energy, 14.0)
	_light_states[-1]["flicker"] = rng.randf() < 0.16


func _add_hanging_fixture(p: Vector3, color: Color, energy: float) -> void:
	var drop := rng.randf_range(0.45, 1.25)
	var stem := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.025
	cyl.bottom_radius = 0.025
	cyl.height = drop
	stem.mesh = cyl
	stem.material_override = MatLib.get_material("painted_metal")
	stem.position = p - Vector3(0, drop * 0.5, 0)
	add_child(stem)
	var shade := MeshInstance3D.new()
	var cone := CylinderMesh.new()
	cone.top_radius = 0.12
	cone.bottom_radius = 0.42
	cone.height = 0.24
	shade.mesh = cone
	shade.material_override = MatLib.get_material("painted_metal")
	shade.position = p - Vector3(0, drop, 0)
	add_child(shade)
	var light := _make_light(p - Vector3(0, drop + 0.18, 0), color, energy, 11.5)
	_light_states[-1]["flicker"] = rng.randf() < 0.22


func _add_wall_fixture(p: Vector3, color: Color, energy: float, side: float) -> void:
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.3, 0.7, 0.25)
	mi.mesh = box
	mi.material_override = MatLib.get_material("light_panel")
	mi.position = p
	add_child(mi)
	var light := _make_light(p - Vector3(side * 0.5, 0, 0), color, energy, 10.0)
	_light_states[-1]["flicker"] = true


func _make_light(p: Vector3, color: Color, energy: float, range_: float) -> OmniLight3D:
	var light := OmniLight3D.new()
	light.position = p
	light.light_color = color
	light.light_energy = energy
	light.omni_range = range_
	light.omni_attenuation = 1.35
	light.light_size = 0.35
	light.light_specular = 0.45
	light.shadow_enabled = false
	light.light_volumetric_fog_energy = 0.55
	light.visible = false
	add_child(light)
	lights.append(light)
	_light_states.append({"node": light, "base": energy, "phase": rng.randf_range(0, TAU), "flicker": false})
	return light


## World calls this a few times per second for nearby chunks only.
func update_lighting(player_distance: float, allow_shadows: bool) -> void:
	_blackout = maxf(0.0, _blackout - 0.25)
	var active := player_distance < Game.view_distance_chunks * SIZE + 8.0
	for state in _light_states:
		var node: OmniLight3D = state["node"]
		if not is_instance_valid(node):
			continue
		node.visible = active
		if active:
			var base: float = state["base"]
			var phase: float = state["phase"]
			if state["flicker"]:
				# Deterministic, non-strobe fluorescent instability.
				var n := sin(_time * 1.7 + phase) * 0.5 + sin(_time * 7.31 + phase * 2.1) * 0.25
				node.light_energy = base * (0.88 + n * 0.12)
		if _blackout > 0.0:
			node.light_energy *= 0.025
			node.shadow_enabled = allow_shadows and node.visible and player_distance < 30.0
	_time += 0.25


func trigger_blackout(duration: float = 2.5) -> void:
	_blackout = maxf(_blackout, duration)
	for state in _light_states:
		var node: OmniLight3D = state["node"]
		if is_instance_valid(node):
			node.light_energy = 0.0


func set_variant(new_variant: int) -> void:
	if new_variant == variant:
		return
	for c in get_children():
		c.queue_free()
	lights.clear()
	_light_states.clear()
	build(world_seed, coord, new_variant)