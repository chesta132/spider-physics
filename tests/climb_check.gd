extends SceneTree
## Regression: the wall crawl / run must get over protruding / offset geometry on velocity alone,
## and must turn an inner (concave) corner the way wrap() turns an outer one.
## Run: godot --headless -s tests/climb_check.gd
## Each case has its own lane (x = 100 + 10*i). The body walks in from z = 0 holding W for 5 s and
## the highest y it reaches is asserted. Facade: 6 x 4 x 0.5 m, face at z = -2.75.
var main: Node
var p: CharacterBody3D
var fails := 0
var turned := false   # inner corner: the crawl adopted the perpendicular face
var hop := 0.0        # m/s, fastest the body moved in one frame: a reposition would spike it
var turn_y := 0.0     # inner corner: body height when it adopted the perpendicular face


func _initialize() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	main.set("map_scene", null)
	root.add_child(main)
	for i in 30:
		await physics_frame
	p = main.get_node("Player")
	# name, must reach at least this y
	var want := {
		"plain facade": 4.0,
		"sill 0.5 m out at 1.2 m": 4.0,
		"balcony 0.9 m out at 2.0 m": 2.0,   # climbs over the balcony, roof optional
		"cornice 0.35 m out at the top": 3.9,
		"free standing prop 0.6 m": 0.6,
		"free standing prop 1.2 m": 1.2,
		"inner corner": 3.0,
		"cornice under a wall run": 3.9,
	}
	var i := 0
	for name in want:
		_build(name, 100.0 + 10.0 * i)
		i += 1
	i = 0
	for name in want:
		var peak: float = await _climb(100.0 + 10.0 * i, name == "inner corner", name.ends_with("wall run"))
		_assert(float(want[name]), peak, name)
		_ok(hop < 12.0, "%s moves only by velocity (max %.1f m/s per frame)" % [name, hop])
		if name == "inner corner":
			_ok(turned and turn_y > 1.0, "inner corner turns onto the perpendicular face (y=%.2f)" % turn_y)
		i += 1
	print("RESULT: " + ("ALL PASS" if fails == 0 else "%d FAIL" % fails))
	quit()


func _assert(min_y: float, peak: float, name: String) -> void:
	if peak >= min_y:
		print("PASS %s (peak y=%.2f)" % [name, peak])
	else:
		fails += 1
		print("FAIL %s (peak y=%.2f, wanted >= %.2f)" % [name, peak, min_y])


func _ok(cond: bool, name: String) -> void:
	print(("PASS " if cond else "FAIL ") + name)
	if not cond:
		fails += 1


func _build(kind: String, x: float) -> void:
	_box(Vector3(8, 1, 6), Vector3(x, -0.5, -1.0))  # own floor: the shared greybox slab ends at x = 150
	if kind.begins_with("free standing"):
		var h := 0.6 if kind.ends_with("0.6 m") else 1.2
		_box(Vector3(2, h, 1.0), Vector3(x, h / 2.0, -2.5))
		return
	_box(Vector3(6, 4, 0.5), Vector3(x, 2, -3))
	match kind:
		"sill 0.5 m out at 1.2 m":
			_box(Vector3(2, 0.25, 0.50), Vector3(x, 1.2, -2.50))
		"balcony 0.9 m out at 2.0 m":
			_box(Vector3(2, 0.20, 0.90), Vector3(x, 2.0, -2.30))
		"cornice 0.35 m out at the top", "cornice under a wall run":
			_box(Vector3(6, 0.30, 0.35), Vector3(x, 3.85, -2.575))
		"inner corner":
			# A perpendicular face in the way of the crawl: face at x + 3.0, facing -X.
			_box(Vector3(0.5, 4, 4), Vector3(x + 3.25, 2, -1.0))


func _climb(x: float, strafe: bool, run: bool) -> float:
	p.wall_node.detach()
	p.velocity = Vector3.ZERO
	# A strafing lane starts closer: it must be on the face before it leans into the corner.
	p.global_position = Vector3(x, 0.05, -1.6 if strafe else 0.0)
	p.set("watching", false)
	p.set("edge_up_t", 0.0)
	turned = false
	turn_y = 0.0
	hop = 0.0
	for i in 5:
		await physics_frame
	var peak := 0.0
	Input.action_press("sprint") if run else null
	Input.action_press("move_forward")
	var prev := p.global_position
	for i in 300:  # 5 s
		if strafe:
			if i == 40:  # on the face: crawl sideways into the corner
				Input.action_release("move_forward")
				Input.action_press("move_right")
			elif i == 110:  # and climb the face it turned onto
				Input.action_release("move_right")
				Input.action_press("move_forward")
		await physics_frame
		peak = maxf(peak, p.global_position.y)
		if p.wall_node.active():
			hop = maxf(hop, prev.distance_to(p.global_position) * 60.0)  # on the wall: no repositions
		prev = p.global_position
		if not turned and p.wall_node.normal.dot(Vector3.LEFT) > 0.9:
			turned = true
			turn_y = p.global_position.y
	Input.action_release("move_forward")
	Input.action_release("move_right")
	Input.action_release("sprint")
	for i in 10:
		await physics_frame
	return peak


func _box(size: Vector3, pos: Vector3) -> void:
	var b := StaticBody3D.new()
	b.collision_layer = 1
	b.collision_mask = 0
	var c := CollisionShape3D.new()
	var s := BoxShape3D.new()
	s.size = size
	c.shape = s
	b.add_child(c)
	b.position = pos
	root.add_child(b)
