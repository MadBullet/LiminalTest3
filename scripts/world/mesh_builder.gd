class_name MeshBuilder
extends RefCounted
## Batched architectural mesh builder. One surface per material keeps draw calls low.

var surfaces: Dictionary = {}
var surface_counts: Dictionary = {}
var aabb := AABB()
var _has_point := false


func _surface(mat_id: String) -> SurfaceTool:
	if not surfaces.has(mat_id):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		st.set_material(MatLib.get_material(mat_id))
		surfaces[mat_id] = st
		surface_counts[mat_id] = 0
	return surfaces[mat_id]


func _point(p: Vector3) -> void:
	if not _has_point:
		aabb = AABB(p, Vector3.ZERO)
		_has_point = true
	else:
		aabb = aabb.expand(p)


func add_quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3, uv_a: Vector2, uv_b: Vector2, uv_c: Vector2, uv_d: Vector2, mat_id: String) -> void:
	var st := _surface(mat_id)
	st.set_normal(normal)
	st.set_uv(uv_a); st.add_vertex(a)
	st.set_uv(uv_b); st.add_vertex(b)
	st.set_uv(uv_c); st.add_vertex(c)
	st.set_uv(uv_d); st.add_vertex(d)
	var base: int = surface_counts[mat_id]
	surface_counts[mat_id] = base + 4
	# Godot front faces are clockwise. The caller supplies vertices in the
	# conventional CCW order, so emit reversed triangles; otherwise floors and
	# walls are back-face culled and their trimesh collision is one-sided.
	st.add_index(base); st.add_index(base + 2); st.add_index(base + 1)
	st.add_index(base); st.add_index(base + 3); st.add_index(base + 2)
	_point(a); _point(b); _point(c); _point(d)


func add_box(center: Vector3, size: Vector3, mat_id: String, rot_y: float = 0.0) -> void:
	if size.x <= 0.001 or size.y <= 0.001 or size.z <= 0.001:
		return
	var h := size * 0.5
	var basis := Basis(Vector3.UP, rot_y)
	var uv := MatLib.uv_size(mat_id)
	# +X / -X
	for sign_x in [-1.0, 1.0]:
		var n := basis * Vector3(sign_x, 0, 0)
		var p0 := center + basis * Vector3(h.x * sign_x, -h.y, -h.z * sign_x)
		var p1 := center + basis * Vector3(h.x * sign_x, -h.y, h.z * sign_x)
		var p2 := center + basis * Vector3(h.x * sign_x, h.y, h.z * sign_x)
		var p3 := center + basis * Vector3(h.x * sign_x, h.y, -h.z * sign_x)
		var ux := size.z / uv
		var uy := size.y / uv
		add_quad(p0, p3, p2, p1, n, Vector2(0, 0), Vector2(0, uy), Vector2(ux, uy), Vector2(ux, 0), mat_id)
	# +Y / -Y
	for sign_y in [-1.0, 1.0]:
		var n2 := basis * Vector3(0, sign_y, 0)
		var q0 := center + basis * Vector3(-h.x, h.y * sign_y, -h.z * sign_y)
		var q1 := center + basis * Vector3(h.x, h.y * sign_y, -h.z * sign_y)
		var q2 := center + basis * Vector3(h.x, h.y * sign_y, h.z * sign_y)
		var q3 := center + basis * Vector3(-h.x, h.y * sign_y, h.z * sign_y)
		var ux2 := size.x / uv
		var uz2 := size.z / uv
		add_quad(q0, q3, q2, q1, n2, Vector2(0, 0), Vector2(0, uz2), Vector2(ux2, uz2), Vector2(ux2, 0), mat_id)
	# +Z / -Z
	for sign_z in [-1.0, 1.0]:
		var n3 := basis * Vector3(0, 0, sign_z)
		var r0 := center + basis * Vector3(-h.x * sign_z, -h.y, h.z * sign_z)
		var r1 := center + basis * Vector3(h.x * sign_z, -h.y, h.z * sign_z)
		var r2 := center + basis * Vector3(h.x * sign_z, h.y, h.z * sign_z)
		var r3 := center + basis * Vector3(-h.x * sign_z, h.y, h.z * sign_z)
		var ux3 := size.x / uv
		var uy3 := size.y / uv
		add_quad(r0, r1, r2, r3, n3, Vector2(0, uy3), Vector2(ux3, uy3), Vector2(ux3, 0), Vector2(0, 0), mat_id)


func add_cylinder(center: Vector3, radius: float, height: float, mat_id: String, axis: Vector3 = Vector3.UP, sides: int = 10) -> void:
	var up := axis.normalized()
	var ref := Vector3.RIGHT if absf(up.dot(Vector3.RIGHT)) < 0.9 else Vector3.FORWARD
	var right := up.cross(ref).normalized()
	var fwd := right.cross(up).normalized()
	var uv := MatLib.uv_size(mat_id)
	for i in sides:
		var a0 := TAU * float(i) / float(sides)
		var a1 := TAU * float(i + 1) / float(sides)
		var d0 := right * cos(a0) * radius + fwd * sin(a0) * radius
		var d1 := right * cos(a1) * radius + fwd * sin(a1) * radius
		var p0 := center + d0 - up * height * 0.5
		var p1 := center + d1 - up * height * 0.5
		var p2 := center + d1 + up * height * 0.5
		var p3 := center + d0 + up * height * 0.5
		var n := (d0 + d1).normalized()
		add_quad(p0, p3, p2, p1, n, Vector2(0, 0), Vector2(0, height / uv), Vector2(radius * TAU / sides / uv, height / uv), Vector2(radius * TAU / sides / uv, 0), mat_id)


func commit() -> ArrayMesh:
	var mesh := ArrayMesh.new()
	for mat_id in surfaces:
		var st: SurfaceTool = surfaces[mat_id]
		st.generate_tangents()
		st.commit(mesh)
	return mesh