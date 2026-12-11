extends RefCounted
## Cosmetic crack mark on the ground after a heavy touchdown. Purely visual: nothing reads it.
##
## The mark is a flat mesh in world space just above the surface under the body. It stays at full
## strength while the player is still in the LAND state, then fades out and frees itself.

const LIFE := 1.6          # s, total lifetime from the touchdown
const HOLD_TIME := 0.35    # s, full strength before the fade starts, if still landing
const PEAK_ALPHA := 0.86
const FRACTURES := 8       # radial cracks around the impact point

var _mesh_instance: MeshInstance3D
var _age := -1.0           # s since spawn; negative means no crack is active
var _fade_early := false   # true once LAND has ended: fade now instead of waiting out HOLD_TIME


## Drops a new crack under the body, replacing any previous one. Spawns nothing if no ground is found.
func spawn(body: CharacterBody3D) -> void:
	_age = 0.0
	_fade_early = false
	if is_instance_valid(_mesh_instance):
		_mesh_instance.queue_free()
		_mesh_instance = null
	var from := body.global_position + Vector3.UP * 0.35
	var to := body.global_position + Vector3.DOWN * 1.0
	var query := PhysicsRayQueryParameters3D.create(from, to, 1, [body.get_rid()])
	var hit := body.get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return
	var point: Vector3 = hit.position
	var normal: Vector3 = hit.normal.normalized()
	_mesh_instance = MeshInstance3D.new()
	_mesh_instance.name = "LandingCrack"
	_mesh_instance.mesh = _build_mesh(point, normal)
	# Vertices are already in world coordinates from the ray hit, so the node stays at the origin.
	_mesh_instance.global_transform = Transform3D.IDENTITY
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = _surface_tint(body, point)
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mesh_instance.material_override = material
	body.get_tree().root.add_child(_mesh_instance)


## Call every physics frame. `still_landing` is whether the player is still in the LAND state.
func update(dt: float, still_landing: bool) -> void:
	if _age < 0.0 or not is_instance_valid(_mesh_instance):
		return
	_age += dt
	if not still_landing:
		_fade_early = true  # let the mark fade out instead of vanishing the moment LAND ends
	var fade_start := 0.0 if _fade_early else HOLD_TIME
	var fade := 1.0 - clampf(maxf(_age - fade_start, 0.0) / (LIFE - fade_start), 0.0, 1.0)
	var material := _mesh_instance.material_override as StandardMaterial3D
	if material:
		material.albedo_color.a = PEAK_ALPHA * fade
	if _age >= LIFE:
		_mesh_instance.queue_free()
		_mesh_instance = null
		_age = -1.0


## Tapered radial fractures with one short branch each, a hair above the actual surface.
func _build_mesh(point: Vector3, normal: Vector3) -> ArrayMesh:
	var tangent := normal.cross(Vector3.FORWARD)
	if tangent.length_squared() < 0.01:
		tangent = normal.cross(Vector3.RIGHT)
	tangent = tangent.normalized()
	var bitangent := normal.cross(tangent).normalized()
	var verts := PackedVector3Array()
	var indices := PackedInt32Array()
	for i in FRACTURES:
		var angle := TAU * float(i) / float(FRACTURES)
		var d := tangent * cos(angle) + bitangent * sin(angle)  # outward direction of this fracture
		var side := bitangent * cos(angle) - tangent * sin(angle)
		var start := point + normal * 0.006 + d * 0.03
		var finish := point + normal * 0.006 + d * (0.28 + 0.08 * sin(float(i) * 2.1))
		var width := 0.012
		var base := verts.size()
		verts.append_array([start - side * width, start + side * width, finish + side * width * 0.25, finish - side * width * 0.25])
		indices.append_array([base, base + 1, base + 2, base, base + 2, base + 3])
		# Branch off the middle of the fracture.
		var mid := start.lerp(finish, 0.55)
		var branch := (d * 0.65 + side * (1.0 if i % 2 == 0 else -1.0)).normalized()
		var branch_end := mid + branch * 0.09
		var branch_base := verts.size()
		verts.append_array([mid - side * width * 0.65, mid + side * width * 0.65, branch_end + side * width * 0.15, branch_end - side * width * 0.15])
		indices.append_array([branch_base, branch_base + 1, branch_base + 2, branch_base, branch_base + 2, branch_base + 3])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## Darkened version of the rendered surface under the contact point, so the crack takes the ground's
## own colour. Falls back to a near-black brown when there is no camera or the point is off screen.
func _surface_tint(body: CharacterBody3D, point: Vector3) -> Color:
	var tint := Color(0.08, 0.06, 0.05, PEAK_ALPHA)
	var cam := body.get_viewport().get_camera_3d()
	if cam:
		var px := cam.unproject_position(point)
		var image := body.get_viewport().get_texture().get_image()
		if image and Rect2(Vector2.ZERO, image.get_size()).has_point(px):
			var sampled := image.get_pixelv(px)
			tint = Color(sampled.r * 0.28, sampled.g * 0.24, sampled.b * 0.20, PEAK_ALPHA)
	return tint
