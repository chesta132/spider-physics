extends SceneTree
## Kerb check: the player must walk up a 20 cm sidewalk kerb with no step-up code.
## Run: godot --headless -s tests/curb_check.gd
## Case A (real map): walk -Z from spawn over the 0.20 m kerbed strip at 9.5 m.
## Case B (greybox): a 0.20 m box kerb in front of the player.
const PC := preload("res://scripts/player/controller.gd")
var fails := 0


func check(label: String, ok: bool) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok:
		fails += 1


func _initialize() -> void:
	# --- A: real city map, real controller, real input
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 120:
		await physics_frame
	var p: CharacterBody3D = main.get_node("Player")
	var pcap := p.get_node("CollisionShape3D").shape as CapsuleShape3D
	var max_angle := p.floor_max_angle
	print("kerb: floor_max_angle = %.1f deg, capsule r = %.2f" % [rad_to_deg(max_angle), pcap.radius])
	var z0 := p.global_position.z
	var peak := 0.0
	Input.action_press("move_forward")
	for i in 240:
		await physics_frame
		peak = maxf(peak, p.global_position.y)
	Input.action_release("move_forward")
	# No upper bound: past the kerb the walk may legitimately wall-climb a prop, the point here is
	# that the 0.20 m kerb itself is walkable.
	check("walks up the kerb onto the sidewalk (peak y=%.3f, z %.1f -> %.1f)" % [peak, z0, p.global_position.z],
		peak > 0.14 and p.global_position.z < -9.5)
	main.queue_free()
	for i in 3:
		await physics_frame

	# --- B: greybox kerb, same body shape and settings
	var world := Node3D.new()
	root.add_child(world)
	world.add_child(_box(Vector3(60, 0.4, 60), Vector3(0, -0.2, 0)))
	world.add_child(_box(Vector3(60, 0.2, 2.0), Vector3(0, 0.1, -3.0)))  # kerb face at z=-2
	var body := CharacterBody3D.new()
	body.collision_layer = 2
	body.collision_mask = 5
	body.floor_max_angle = max_angle
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = pcap.radius
	cap.height = pcap.height
	cs.shape = cap
	cs.position = Vector3(0, 0.9, 0)
	body.add_child(cs)
	body.position = Vector3(0, 0.02, 0)
	world.add_child(body)
	peak = 0.0
	for i in 120:
		await physics_frame
		body.velocity.y += 0.0 if body.is_on_floor() else -PC.G / 60.0
		body.velocity = Vector3(0, body.velocity.y, -PC.WALK_SPEED)
		body.move_and_slide()
		peak = maxf(peak, body.global_position.y)
	check("greybox kerb 0.20 m (peak y=%.3f, z=%.2f)" % [peak, body.global_position.z],
		peak > 0.14 and peak < 0.26 and body.global_position.z < -2.2)

	print("RESULT: ", "ALL PASS" if fails == 0 else "%d FAIL" % fails)
	quit(1 if fails else 0)


func _box(size: Vector3, pos: Vector3) -> StaticBody3D:
	var b := StaticBody3D.new()
	b.collision_layer = 1
	b.collision_mask = 0
	var c := CollisionShape3D.new()
	var s := BoxShape3D.new()
	s.size = size
	c.shape = s
	b.add_child(c)
	b.position = pos
	return b
