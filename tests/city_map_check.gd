extends SceneTree
const Layers := preload("res://scripts/core/layers.gd")  # collision layer bits
## City map checks: the real city map and the rigged player model are wired in and still playable.
## Verifies baked collision exists, the player spawns on a street, wall crawl attaches to a real
## building with an outward normal, perch hints appear on real rooftops, and the model is fitted
## to the 1.8 m capsule with feet at y=0 and its face along +Z.
## Run: godot --headless -s tests/city_map_check.gd

var fails := 0


func check(label: String, ok: bool) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok:
		fails += 1


func _initialize() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)  # map_scene is set in the scene: this loads the city
	var p: CharacterBody3D = main.get_node("Player")
	for i in 90:
		await physics_frame

	var map: Node = main.get_node("Greybox/MapCity")
	var bodies := _count(map, "StaticBody3D")
	check("map instanced under Greybox", map != null)
	check("collision baked for the map (%d bodies)" % bodies, bodies > 1000)

	# 1. Spawn: on the street the map's Spawn marker points at, standing on real ground.
	check("player spawned at the map Spawn marker (%.2f, %.2f, %.2f)" % [
		p.global_position.x, p.global_position.y, p.global_position.z],
		p.global_position.length() < 3.0)
	check("player is on the ground (y %.3f, on_floor %s)" % [p.global_position.y, p.is_on_floor()],
		p.is_on_floor() and absf(p.global_position.y) < 0.3)
	var down := PhysicsRayQueryParameters3D.create(
		p.global_position + Vector3.UP, p.global_position + Vector3.DOWN * 3.0)
	down.exclude = [p.get_rid()]
	var gh: Dictionary = p.get_world_3d().direct_space_state.intersect_ray(down)
	check("street surface is a real collider (normal.y %.2f)" % [gh.get("normal", Vector3.ZERO).y],
		not gh.is_empty() and (gh["normal"] as Vector3).y > 0.8)

	# 1b. World boundary: a shell the player hits, that no gameplay ray can see.
	var sp := p.get_world_3d().direct_space_state
	var bnd: Node3D = map.get_node("WorldBoundary")
	var shells: Array = []
	for c in bnd.get_children():
		if c is StaticBody3D:
			shells.append(c)
	check("boundary shell built (%d boxes)" % shells.size(), shells.size() >= 5)
	check("boundary sits on its own layer",
		not shells.is_empty() and (shells[0] as StaticBody3D).collision_layer == Layers.BOUNDARY)
	check("player collides with the boundary (mask %d)" % p.collision_mask,
		(p.collision_mask & Layers.BOUNDARY) != 0)

	# The barrier must be tall enough to clear any swing, and hug the map edge (3 m inset plus at
	# most a cell or two of non-solid rim, so allow 0..8 m).
	var fp: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://assets/city_pack/footprint.json"))
	var tallest := 0.0
	var face_x := INF
	for s in shells:
		var bs := ((s as StaticBody3D).get_child(0) as CollisionShape3D).shape as BoxShape3D
		tallest = maxf(tallest, (s as StaticBody3D).global_position.y + bs.size.y * 0.5)
		# A west-edge wall is one whose playable side is +x: its max-x is the face the player meets.
		if bs.size.y > 50.0 and bs.size.x <= 4.0:
			face_x = minf(face_x, (s as StaticBody3D).global_position.x + bs.size.x * 0.5)
	var edge_x := float(fp["bounds"][0])
	check("barrier top clears any swing (top %.0f m)" % tallest, tallest >= 600.0)
	check("barrier sits %.1f m inside the map edge" % (face_x - edge_x), face_x - edge_x > 0.0 and face_x - edge_x < 8.0)

	# The shell must enclose the map: four rays from above the city hit it in every direction,
	# while a gameplay ray (WORLD mask) passes straight through.
	var high := Vector3(0, 170, 0)  # above the tallest building (150 m), below the shell top
	var enclosed := 0
	var leaked := 0
	for d in [Vector3.RIGHT, Vector3.LEFT, Vector3.FORWARD, Vector3.BACK]:
		var all_hit: Dictionary = sp.intersect_ray(PhysicsRayQueryParameters3D.create(high, high + d * 1500.0))
		if not all_hit.is_empty() and (all_hit["collider"] as CollisionObject3D).collision_layer == Layers.BOUNDARY:
			enclosed += 1
		var world_hit: Dictionary = sp.intersect_ray(Layers.ray(high, high + d * 1500.0))
		if not world_hit.is_empty() and (world_hit["collider"] as CollisionObject3D).collision_layer == Layers.BOUNDARY:
			leaked += 1
	check("boundary encloses the map on all four sides (%d/4)" % enclosed, enclosed == 4)
	check("no gameplay ray can see the boundary (%d/4 leaked)" % leaked, leaked == 0)

	# Standing outside the shell, aimed straight at it: web and zip must find nothing.
	# Westernmost barrier wall: a tall box (the floor is flat) with the smallest min-x. Its inner
	# face is the east side of that box, which is where the slam test drives in from the west.
	var west: StaticBody3D = null
	var west_min := INF
	var west_size := Vector3.ZERO
	for s in shells:
		var bs := ((s as StaticBody3D).get_child(0) as CollisionShape3D).shape as BoxShape3D
		if bs.size.y < 50.0:
			continue
		var mn: float = (s as StaticBody3D).global_position.x - bs.size.x * 0.5
		if mn < west_min:
			west_min = mn
			west = s
			west_size = bs.size
	# The body drives in from the west (+x), so the first face it meets is the box's west side.
	var wall_c: Vector3 = Vector3(west.global_position.x - west_size.x * 0.5, west.global_position.y, west.global_position.z)
	# Aim at the barrier from above every roof, 4 m out: at street height the map's own edge
	# building sits right behind the shell, so a straight ray would hit it and say nothing about
	# the barrier. Up here the shell is the only thing in the line of sight.
	var x0: float = wall_c.x - 4.0
	p.global_position = Vector3(x0, wall_c.y, wall_c.z)
	p.velocity = Vector3.ZERO
	var pivot_b: Node3D = p.get_node("Pivot")
	pivot_b.set("yaw", -PI * 0.5)  # camera forward = +X, straight at the shell
	pivot_b.set("pitch", 0.0)
	for i in 4:
		await process_frame
	var cam_b: Camera3D = p.get_node("Pivot/Pitch/Arm/Camera")
	var wl: Node3D = p.get_node("WebLeft")
	var zn: Node3D = p.get_node("Zip")
	check("web refuses to anchor to the boundary", not wl.fire(cam_b, p.get_rid()))
	check("zip refuses to boost off the boundary",
		not zn.start_surface_boost(cam_b, p.get_rid(), p.global_position, p.velocity))

	# Drive into the shell from street height: a body on the road plane slides and stops on the
	# asphalt before it reaches the barrier, so the check must be airborne to exercise the wall.
	p.global_position = Vector3(x0, 8.0, wall_c.z)
	p.velocity = Vector3(25.0, 0, 0)
	for i in 90:
		await physics_frame
	# Body centre stops one capsule radius (0.4 m) short of the barrier's inner face.
	check("the boundary stops a body crossing it (x %.2f, face %.2f)" % [
		p.global_position.x, wall_c.x],
		absf(p.global_position.x - (wall_c.x - 0.4)) < 0.15 and p.velocity.length() < 0.5)

	p.global_position = Vector3(0, 0.05, 0)  # back to the spawn for the wall-crawl checks
	p.velocity = Vector3.ZERO
	for i in 20:
		await physics_frame

	# 2. Wall crawl on a real building: pick the nearest vertical face and walk into it.
	var space := p.get_world_3d().direct_space_state
	var wall: Node = p.get_node("Wall")
	var face := Vector3.ZERO
	var face_n := Vector3.ZERO
	var faces: Array = []  # [surface point, normal]
	for i in 24:
		var a := TAU * float(i) / 24.0
		var dir := Vector3(sin(a), 0, cos(a))
		var q := PhysicsRayQueryParameters3D.create(p.global_position + Vector3.UP * 1.2,
			p.global_position + Vector3.UP * 1.2 + dir * 40.0)
		q.exclude = [p.get_rid()]
		var hit: Dictionary = space.intersect_ray(q)
		if hit.is_empty():
			continue
		var n: Vector3 = hit["normal"]
		var d: float = p.global_position.distance_to(hit["position"])
		if absf(n.y) < 0.35 and d > 4.0 and d < 30.0 and n.dot(-dir) > 0.8:
			faces.append([hit["position"], n])
	check("found vertical building faces near the spawn (%d)" % faces.size(), faces.size() >= 4)

	# Facades carry ledges and awnings that wedge a capsule, so crawl where the column above is clear.
	for f in faces:
		var strip_y := _clear_strip(space, f[0], f[1])
		if strip_y < 0.0:
			continue
		face = Vector3(f[0].x, strip_y, f[0].z)
		face_n = f[1]
		break
	check("found a clean stretch of facade to crawl", face_n != Vector3.ZERO and face.y > 0.0)

	if face_n != Vector3.ZERO:
		p.global_position = face + face_n * 0.6
		p.velocity = Vector3.ZERO
		p.set("watching", false)
		var pivot: Node3D = p.get_node("Pivot")
		pivot.set("yaw", atan2(face_n.x, face_n.z))  # camera forward = into the wall
		pivot.set("pitch", 0.2)
		for i in 5:
			await physics_frame
		Input.action_press("move_forward")
		for i in 40:
			await physics_frame
		check("moving into a real building attaches", wall.active())
		check("attached normal matches the face (dot %.2f)" % wall.normal.dot(face_n), wall.normal.dot(face_n) > 0.9)
		check("body is not pulled through the wall", (p.global_position - face).dot(face_n) > -0.1)
		var y0: float = p.global_position.y
		for i in 60:
			await physics_frame
		Input.action_release("move_forward")
		check("W climbs the real wall (%.2f m)" % (p.global_position.y - y0), p.global_position.y - y0 > 1.5)
		if wall.active():
			wall.detach()

	# 3. Perch hints: sweep the camera until the zip reticle finds a real rooftop edge.
	for i in 30:
		await physics_frame
	p.global_position = Vector3(0, 0.05, 0)
	p.velocity = Vector3.ZERO
	var zip: Node = p.get_node("Zip")
	var pivot2: Node3D = p.get_node("Pivot")
	var found := false
	for yi in 24:
		for pd in [8.0, 20.0, 32.0]:
			pivot2.set("yaw", deg_to_rad(yi * 15.0))
			pivot2.set("pitch", deg_to_rad(pd))
			await process_frame
			await physics_frame
			if zip.has_perch:
				found = true
				break
		if found:
			break
	check("perch hint found on a real rooftop edge", found)

	# 4. Player model: fitted to the capsule, feet on the floor, facing +Z.
	var model: Node3D = p.get_node("Visual/Model")
	check("model instanced under Visual", model != null)
	var sk := _find_skeleton(model)
	check("model has a skeleton", sk != null)
	if sk != null:
		# Measuring the rig, not the current heading or a wall frame: drop off any face first, the
		# body frame is rebuilt from the live wall state every frame.
		(p.get_node("Wall") as Node3D).call("detach")
		p.set("heading", 0.0)
		(p.get_node("Visual") as Node3D).transform = Transform3D.IDENTITY
		await process_frame
		# Measure the fitted rest mesh, not a transient landing pose: the animation mixer is cosmetic.
		var rest_mixer: AnimationPlayer = model.find_child("AnimationPlayer", true, false) as AnimationPlayer
		if rest_mixer:
			rest_mixer.stop()
			sk.reset_bone_poses()
			await process_frame
		# Measure the skinned mesh, not the bone origins: a lego rig's bones sit at joints and span
		# far less than the body, and its bind-space AABB is not the drawn pose.
		var box := _skinned_bounds(model, sk, p.global_position)
		var lo := box.position
		var hi := box.end
		var h: float = hi.y - lo.y
		check("model stands 1.8 m tall (%.3f m)" % h, h > 1.7 and h < 1.9)
		check("model feet sit on the body origin (%.3f m)" % lo.y, absf(lo.y) < 0.06)
		check("model is centred on the capsule axis (x %.3f, z %.3f)" % [(lo.x + hi.x) * 0.5, (lo.z + hi.z) * 0.5],
			absf((lo.x + hi.x) * 0.5) < 0.12 and absf((lo.z + hi.z) * 0.5) < 0.12)
		var toe := sk.find_bone("ToeBase_L")
		var foot := sk.find_bone("Foot_L")
		if toe < 0:
			toe = sk.find_bone("Toe.L")
			foot = sk.find_bone("Foot.L")
		if toe >= 0 and foot >= 0:
			var toe_z: float = (sk.global_transform * sk.get_bone_global_rest(toe)).origin.z - p.global_position.z
			var foot_z: float = (sk.global_transform * sk.get_bone_global_rest(foot)).origin.z - p.global_position.z
			check("model faces +Z (toe %.2f > heel %.2f)" % [toe_z, foot_z], toe_z > foot_z)
		else:
			print("NOTE facing: this rig has no toe/foot bones — facing verified in the render pass")

		# 4b. Normalized rig: every bone rest is world-aligned, so a rotation about X swings a limb
		# forward instead of into whatever frame the Sketchfab export left it in.
		var aligned := true
		for i in sk.get_bone_count():
			if not sk.get_bone_global_rest(i).basis.is_equal_approx(Basis()):
				aligned = false
		check("rig bones are axis-aligned at rest", aligned)
		var arm := sk.find_bone("UpperArm.L")
		check("rig bones are marked (Arm.L present)", arm >= 0)
		if arm >= 0:
			# A playing clip owns the bone poses now, so disable the mixer while poking one directly:
			# stopping is not enough, the controller restarts it on the next state change.
			var mixer: AnimationPlayer = model.find_child("AnimationPlayer", true, false) as AnimationPlayer
			if mixer:
				mixer.active = false
			var before := _skinned_bounds(model, sk, p.global_position)
			sk.set_bone_pose_rotation(arm, Quaternion(Vector3.RIGHT, -0.7))
			await process_frame
			var after := _skinned_bounds(model, sk, p.global_position)
			sk.set_bone_pose_rotation(arm, Quaternion())
			await process_frame
			check("UpperArm.L about X swings the arm forward (dz +%.2f, dx %+.2f)" % [
				after.size.z - before.size.z, after.size.x - before.size.x],
				after.size.z > before.size.z + 0.05 and absf(after.size.x - before.size.x) < 0.3)
			if mixer:
				mixer.active = true
				mixer.play("moves/idle")

	# 5. F3 overlay and the state label survived the swap.
	check("F3 physics HUD still present", p.get_node_or_null("PhysicsHUD") != null)
	check("state label still present", p.get_node_or_null("StateLabel") != null)

	print("\n%d fail(s)" % fails)
	quit(1 if fails > 0 else 0)


## Lowest height where a 3 m column just off the face is empty and the face is still there 8 m
## further up: a plain stretch of facade a capsule can crawl without catching a ledge — and tall
## enough that the top-edge climb-over does not cut the crawl short.
func _clear_strip(space: PhysicsDirectSpaceState3D, face: Vector3, n: Vector3) -> float:
	var off := face + n * 0.75
	for h in range(2, 40):
		var a := Vector3(off.x, float(h), off.z)
		var up := PhysicsRayQueryParameters3D.create(a, a + Vector3.UP * 3.0)
		if not space.intersect_ray(up).is_empty():
			continue
		var high := a + Vector3.UP * 8.0
		var q := PhysicsRayQueryParameters3D.create(high, high - n * 1.5)
		var hit: Dictionary = space.intersect_ray(q)
		if not hit.is_empty() and (hit["normal"] as Vector3).dot(n) > 0.9:
			return float(h)
	return -1.0


func _count(n: Node, cls: String) -> int:
	var c := 1 if n.is_class(cls) else 0
	for ch in n.get_children():
		c += _count(ch, cls)
	return c


func _find_skeleton(n: Node) -> Skeleton3D:
	if n is Skeleton3D:
		return n
	for c in n.get_children():
		var s := _find_skeleton(c)
		if s:
			return s
	return null


## AABB of the drawn (skinned, posed) mesh in player-local space, so the street offset cancels.
## Sums w_i * (bone_global_pose * bind_pose * vertex) — the mesh's own AABB is bind-space and lies
## about the drawn pose.
func _skinned_bounds(model: Node, sk: Skeleton3D, origin: Vector3) -> AABB:
	var mi: MeshInstance3D = null
	for n in model.find_children("*", "MeshInstance3D", true, false):
		mi = n
		break
	if mi == null or mi.skin == null:
		return AABB()
	var skin: Skin = mi.skin
	var arr := (mi.mesh as ArrayMesh).surface_get_arrays(0)
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var bones: PackedInt32Array = arr[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arr[Mesh.ARRAY_WEIGHTS]
	var stride: int = bones.size() / verts.size()
	var mats: Array[Transform3D] = []
	for i in skin.get_bind_count():
		mats.append(sk.get_bone_global_pose(sk.find_bone(skin.get_bind_name(i))) * skin.get_bind_pose(i))
	var xf := sk.global_transform
	var lo := Vector3(1e9, 1e9, 1e9)
	var hi := -lo
	for v in verts.size():
		var p := Vector3.ZERO
		var wsum := 0.0
		for k in stride:
			var w: float = weights[v * stride + k]
			if w == 0.0:
				continue
			p += (mats[bones[v * stride + k]] * verts[v]) * w
			wsum += w
		if wsum < 0.001:
			continue
		p = (xf * (p / wsum)) - origin
		lo = lo.min(p)
		hi = hi.max(p)
	return AABB(lo, hi - lo)