extends Node3D
const Layers := preload("res://scripts/layers.gd")  # collision layer bits
## Wall crawl / run on a vertical face.
## Attach: a short probe finds a wall in reach and the player is moving into it.
## Movement: W = up the wall, S = down, A/D = sideways along it, mapped to the wall frame so
## A/D always read as screen left/right while facing the face. Shift = wall run.
## Stay: every step the body is re-checked against the face and the press keeps it there, so it
## cannot drift off. Walking past an outer corner wraps onto the adjacent face instead of dropping.
## A lip (window frame, cornice) is a slope, not a special move: the climb's direction is tilted
## along it and ordinary collision carries the body over, exactly like walking up a kerb. Nothing
## here ever writes the body's position.
## Exits: Space = wall jump, the roof edge = a climb over onto it, the floor = step down.

enum Phase { NONE, CRAWL, RUN }

const G := 9.8
const REACH := 1.0            # m, how far the attach probe looks
const CRAWL_SPEED := 3.5      # m/s, deliberate crawl speed on the wall
const RUN_SPEED := 7.5        # m/s, Shift + WASD wall run
const RUN_MIN := 6.0          # m/s, above this the state is WALL RUN
const RUN_HOLD := 1.0         # m/s, hysteresis: a run keeps its phase until it drops this far below
const RUN_G := 2.5            # m/s^2, reduced gravity while running (not a stone)
const PRESS := 0.8            # m/s, push into the wall so contact is kept
const JUMP_PUSH := 8.0        # m/s, wall jump away from the normal
const JUMP_UP := 8.0          # m/s, wall jump upward
const EDGE_PROBE := 3.0       # m, how far down to look for a roof at the top edge
const ROOF_CHEST := 0.9       # m above the feet: the face must still be there this low ...
const ROOF_ABOVE := 0.35      # m above the head: ... and gone here and above, or it is a frame
const LIP_RISE := 0.6         # m of climb the body gets to clear a lip: sets the tilt angle
const LIP_OUT := 0.6          # m further out from the body the ground must carry on to be floor
const GRIP_STOP := 40.0       # m/s^2, surface grip that kills leftover speed when input stops
const WRAP_RAYS := 36         # rays in the corner fan, 10 deg apart: a corner is any angle, not 45
const CORNER_ON := 0.45       # m along a face: carry on this far past the hit and it is a corner
const CRAWL_STICK_TIME := 0.2  # s, a lost face is tolerated this long, so hit/miss flicker cannot flip it
const PROBE_AT := [0.35, 0.9, 1.55]  # m above the feet: the attach probe's sample heights, so a
                                     # prop shorter than the body is still a face to climb

var phase := Phase.NONE
var normal := Vector3.ZERO    # unit wall normal, points out of the wall
var right := Vector3.ZERO     # unit, horizontal along the wall, screen-right when facing it
var wall_vel := Vector3.ZERO  # velocity in the wall plane (no normal component)
var f_wall := Vector3.ZERO    # N, wall normal force (for the FBD)
var f_grip := Vector3.ZERO    # N, wall friction holding the body up
var rest_gap := 0.5           # m, body axis to face when touching (capsule radius from the body)
var ended := false            # last top_edge() found the face ending above the head
var over := false             # ... on a lip sticking out, not on the roof edge
var out := 0.0                # m, how far that lip sticks out from the face (0 at the roof edge)
var lost_t := 0.0             # s, the face has been out of reach for this long (stick hysteresis)


func active() -> bool:
	return phase != Phase.NONE


## Screen-right tangent for this face: the camera's right projected onto the wall plane.
## UP.cross(normal) is the same vector when looking straight at the face, and the fallback
## when the camera is edge-on. normal.cross(UP) is its negation and inverts A/D.
func _set_right(cam_right: Vector3) -> void:
	var r := cam_right - normal * cam_right.dot(normal)
	if r.length() < 0.2:
		r = Vector3.UP.cross(normal)
	right = r.normalized()


## Look for a vertical face within reach. Stores normal and returns true on a hit.
func probe(body: CharacterBody3D, cam_right: Vector3) -> bool:
	var space := body.get_world_3d().direct_space_state
	var dirs: Array[Vector3] = [Vector3.FORWARD, Vector3.BACK, Vector3.LEFT, Vector3.RIGHT]
	var hv := Vector3(body.velocity.x, 0, body.velocity.z)
	if hv.length() > 0.5:
		dirs.append(hv.normalized())
	for h in PROBE_AT:
		var from: Vector3 = body.global_position + Vector3.UP * h
		for d in dirs:
			var q := Layers.ray(from, from + d * REACH)
			q.exclude = [body.get_rid()]
			var hit := space.intersect_ray(q)
			if hit.is_empty():
				continue
			var n: Vector3 = hit["normal"]
			if absf(n.y) > 0.35:
				continue  # floor or ceiling, not a wall
			normal = n.normalized()
			_set_right(cam_right)
			return true
	return false


## Grab the wall, keeping whatever tangential momentum the body already has.
func attach(body: CharacterBody3D, cam_right: Vector3, sprint: bool) -> void:
	_set_right(cam_right)
	rest_gap = _radius(body)
	lost_t = 0.0
	wall_vel = body.velocity - normal * body.velocity.dot(normal)
	phase = Phase.RUN if sprint or wall_vel.length() > RUN_MIN else Phase.CRAWL


func detach() -> void:
	phase = Phase.NONE
	wall_vel = Vector3.ZERO
	f_wall = Vector3.ZERO
	f_grip = Vector3.ZERO
	lost_t = 0.0


## Capsule radius of the body's first CollisionShape3D: the axis-to-face gap when touching.
func _radius(body: CharacterBody3D) -> float:
	for c in body.get_children():
		if c is CollisionShape3D and c.shape is CapsuleShape3D:
			return (c.shape as CapsuleShape3D).radius
	return 0.45


## Distance from the body axis to the face along -normal, INF when the face is gone.
func contact_dist(body: CharacterBody3D) -> float:
	var space := body.get_world_3d().direct_space_state
	var best := INF
	for h in PROBE_AT:  # same sample heights as the probe: a short prop is a face only up to its top
		var from: Vector3 = body.global_position + Vector3.UP * h
		var q := Layers.ray(from, from - normal * (REACH + 0.5))
		q.exclude = [body.get_rid()]
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			continue
		if (hit["normal"] as Vector3).dot(normal) < 0.7:
			continue  # a different face, not the one we are on
		best = minf(best, from.distance_to(hit["position"]))
	return best


## Still touching the face? The press in step() holds the gap, so this only decides whether the
## face is still there: a false here means the body walked off it. A lost ray is tolerated for
## CRAWL_STICK_TIME so a frame's edge cannot flip the crawl between attached and wrapped every
## frame — the normal (and with it the crawl frame) is held across that flicker.
func stick(body: CharacterBody3D, dt: float) -> bool:
	if contact_dist(body) != INF:
		lost_t = 0.0
		return true
	lost_t += dt
	return lost_t < CRAWL_STICK_TIME


## Grounded on a lip rather than on the floor: the ground under the feet stops a step out from the
## body. A sill or a frame top ends there; a street or a roof carries on. Asks about the ground,
## not the wall, because the wall is exactly what a lip is hanging off — a face probe at the body
## says "wall" on both and cannot tell them apart.
func on_lip(body: CharacterBody3D) -> bool:
	var from: Vector3 = body.global_position + normal * LIP_OUT + Vector3.UP * 0.1
	var q := Layers.ray(from, from + Vector3.DOWN * LIP_OUT)
	q.exclude = [body.get_rid()]
	return body.get_world_3d().direct_space_state.intersect_ray(q).is_empty()


## Walking past an outer corner: probe from a point past the edge and adopt whatever face is found
## there, then turn the climb's velocity into its plane. A ray from the body itself cannot see a
## perpendicular face past a convex corner, because the line to it passes through the corner region
## outside the face's own span.
func wrap(body: CharacterBody3D, cam_right: Vector3) -> bool:
	var space := body.get_world_3d().direct_space_state
	var base := body.global_position + Vector3.UP * 0.9
	# Stand the probe off in the direction of travel, which is the way the corner is: past it, and
	# out from the face. Nothing here is axis-aligned or a multiple of 90 deg.
	var travel := wall_vel - normal * wall_vel.dot(normal)
	if travel.length() < 0.1:
		travel = right
	var from: Vector3 = base + travel.normalized() * 0.6 - normal * (rest_gap + 0.25)
	# A fan, not a ladder: fixed 45 deg rays only ever see 0/45/90 deg faces and miss every corner
	# in between, so sweep fine and keep the nearest face that is not one of ours.
	var best := INF
	var found := Vector3.ZERO
	for i in WRAP_RAYS:
		var d := (-normal).rotated(Vector3.UP, deg_to_rad(-180.0 + 360.0 / WRAP_RAYS * i))
		var q := Layers.ray(from, from + d * REACH)
		q.exclude = [body.get_rid()]
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			continue
		var n: Vector3 = hit["normal"]
		if absf(n.y) > 0.35 or n.dot(normal) > 0.98:
			continue  # floor, ceiling, or the face we are leaving
		var dist: float = from.distance_to(hit["position"])
		if dist < best:
			best = dist
			found = n
	if found == Vector3.ZERO:
		return false
	normal = found.normalized()  # measured off the new face, whatever angle it meets at
	_set_right(cam_right)
	rest_gap = _radius(body)
	wall_vel = wall_vel - normal * wall_vel.dot(normal)  # drop speed into the new wall
	lost_t = 0.0
	return true


## An inner corner, or an obstacle: ray forward along the crawl and measure what is there. A face
## that carries on past the hit is a corner at whatever angle — acute, right or obtuse — so the
## crawl turns onto it and takes its measured normal. A face that ends within a body length is a
## frame, a sill or a pipe sticking out: those slide like a slope (the velocity into them is
## dropped) because adopting their normal made a sideways approach to a window flip the face every
## frame. False when nothing new was met.
func turn_inner(body: CharacterBody3D, cam_right: Vector3) -> bool:
	if wall_vel.length() < 0.05:
		return false
	var travel := wall_vel.normalized()
	var space := body.get_world_3d().direct_space_state
	var from: Vector3 = body.global_position + Vector3.UP * 0.9
	var q := Layers.ray(from, from + travel * (rest_gap + 0.6))
	q.exclude = [body.get_rid()]
	var hit := space.intersect_ray(q)
	if hit.is_empty():
		return false
	var n: Vector3 = (hit["normal"] as Vector3).normalized()
	if absf(n.y) > 0.35 or n.dot(normal) > 0.98:
		return false  # floor, ceiling, or the face the crawl is already on
	var p: Vector3 = hit["position"]
	var along := travel - n * travel.dot(n)  # the way the crawl would carry on along that face
	if along.length() < 0.05:
		along = Vector3.UP.cross(n)  # heading straight into it: step along the face instead
	along = along.normalized()
	if not _face_here(space, body, p + along * CORNER_ON, n):
		var into := wall_vel.dot(n)  # ends a step on: an obstacle, so slide along it
		if into < 0.0:
			wall_vel -= n * into
		return false
	normal = n
	_set_right(cam_right)
	rest_gap = _radius(body)
	wall_vel = wall_vel - normal * wall_vel.dot(normal)  # drop speed into the new wall
	lost_t = 0.0
	return true


## Is a face with this normal still there at this point? Asked from just outside it, so a frame's
## short side face answers no while a corner's wall answers yes.
func _face_here(space: PhysicsDirectSpaceState3D, body: CharacterBody3D, p: Vector3, n: Vector3) -> bool:
	var q := Layers.ray(p + n * 0.06, p - n * 0.12)
	q.exclude = [body.get_rid()]
	var hit := space.intersect_ray(q)
	return not hit.is_empty() and (hit["normal"] as Vector3).dot(n) > 0.9


## One step on the wall. Sets body.velocity. Returns "crawl", "run" or "jump".
func step(dt: float, body: CharacterBody3D, inp: Vector2, mass: float, jump: bool, sprint: bool, cam_right: Vector3) -> String:
	_set_right(cam_right)
	if jump:
		body.velocity = normal * JUMP_PUSH + Vector3.UP * JUMP_UP
		detach()
		return "jump"
	# Input in the wall frame: W climbs, S descends, A/D strafe. Never along the normal.
	var dir := right * inp.x + Vector3.UP * -inp.y
	var moving := dir.length() > 0.01
	if moving:
		dir = dir.normalized()
		var target := RUN_SPEED if sprint else CRAWL_SPEED
		if not sprint and wall_vel.length() > RUN_MIN:
			target = wall_vel.length()  # a momentum run keeps its speed
		wall_vel = wall_vel.lerp(dir * target, 1.0 - exp(-10.0 * dt))
	elif wall_vel.length() > RUN_MIN:
		wall_vel = wall_vel.move_toward(Vector3.ZERO, 6.0 * dt)  # no input: the run bleeds off
	if wall_vel.length() > RUN_MIN:
		wall_vel += Vector3.DOWN * RUN_G * dt  # reduced gravity: an arc, not a drop
	elif not moving:
		# Surface grip, only with no input: leftover drift dies fast so the body holds still.
		wall_vel = wall_vel.move_toward(Vector3.ZERO, GRIP_STOP * dt)
	body.velocity = wall_vel + (-normal) * PRESS  # press in so move_and_slide keeps contact
	# A lip over the head — a window frame, a cornice, a step-out — is a slope the body has to go
	# round: tilt the climb out past its edge so it can rise, and let collision do the rest. A
	# plain roof edge needs none of this: the capsule's own bottom rides over the corner.
	if over and wall_vel.length() > 0.01:
		var a := atan(maxf(out - rest_gap, 0.15) / LIP_RISE)  # rise that clears the lip's edge
		var lip := (Vector3.UP * sin(a) - normal * cos(a)).normalized()  # tilted away from the face
		var slide := wall_vel - lip * wall_vel.dot(lip)
		if slide.length() > 0.01:
			body.velocity = slide.normalized() * wall_vel.length() - normal * PRESS

	# FBD: the press is the normal force, friction is what holds the body against gravity.
	f_wall = normal * (mass * PRESS / maxf(dt, 0.0001))
	f_grip = Vector3.UP * (mass * G)
	phase = Phase.RUN if (sprint and moving) or wall_vel.length() > (RUN_MIN - RUN_HOLD if phase == Phase.RUN else RUN_MIN) else Phase.CRAWL
	return "run" if phase == Phase.RUN else "crawl"


## Roof point above the head when the face really ends there, else Vector3.INF. Trigger: a wall at
## chest height, nothing at head height or just above it, and a walkable top found down-forward.
## Also sets `ended`, and for a lip that sticks out `over` plus `out` so step() can tilt the climb
## over it. A window frame or an upper storey keeps the face above the head, so they never qualify.
func top_edge(body: CharacterBody3D) -> Vector3:
	ended = false
	over = false
	out = 0.0
	var space := body.get_world_3d().direct_space_state
	var head := body.global_position + Vector3.UP * 1.8
	# Something hanging over the head (cornice, window frame, an upper storey stepping out) ends
	# the face just the same: the body can never pass under it.
	# Cast in front of the body, not on its axis: an overhang only slightly deeper than the resting
	# gap stops the capsule with its corner and the axis ray would miss it entirely.
	var up := Layers.ray(head + Vector3.DOWN * 0.1 - normal * 0.3, head + Vector3.UP * 1.0 - normal * 0.3)
	up.exclude = [body.get_rid()]
	if not space.intersect_ray(up).is_empty():
		ended = true
		over = true  # a window frame or a step-out, not the roof edge
		out = _ledge_out(space, body, head)
		return Vector3.INF
	# The roof-edge trigger, in this order: the face is still there at chest height, and it is gone
	# at the head and just above it. A face above the head is a window frame or another storey.
	if not _face_at(space, body, ROOF_CHEST):
		return Vector3.INF  # no wall in front: nothing to climb onto
	if _face_at(space, body, 1.8) or _face_at(space, body, 1.8 + ROOF_ABOVE):
		return Vector3.INF  # wall continues above the head: nothing to climb over yet
	var from := head + Vector3.UP * 0.5 - normal * 0.9
	var d := Layers.ray(from, from + Vector3.DOWN * EDGE_PROBE)
	d.exclude = [body.get_rid()]
	var hit := space.intersect_ray(d)
	# A roof that ends the face is one at or above the feet. Below that the sweep found the floor.
	if hit.is_empty() or (hit["normal"] as Vector3).y < 0.6 or (hit["position"] as Vector3).y < body.global_position.y - 0.2:
		return Vector3.INF  # no roof up there after all: climb on
	# And it has to be a roof: sky above it. Inside a hollow shell the sweep reaches its floors,
	# each with the storey above, and taking one of those for the top would stop a good climb.
	var top: Vector3 = hit["position"]
	var sky := Layers.ray(top + Vector3.UP * 0.1, top + Vector3.UP * 4.0)
	sky.exclude = [body.get_rid()]
	if not space.intersect_ray(sky).is_empty():
		return Vector3.INF
	ended = true
	return top


## Where to stand once over the top: on the roof, a little in from the edge.
func roof_stand(roof: Vector3) -> Vector3:
	# normal points out from the building; stand on the safe/outside side, not inside it.
	return roof + Vector3.UP * 0.05 + normal * 0.35


## Is a vertical face in reach at this height above the feet? Floors, ceilings and sills are not.
func _face_at(space: PhysicsDirectSpaceState3D, body: CharacterBody3D, h: float) -> bool:
	var from: Vector3 = body.global_position + Vector3.UP * h
	var q := Layers.ray(from, from - normal * 1.2)
	q.exclude = [body.get_rid()]
	var hit := space.intersect_ray(q)
	return not hit.is_empty() and absf((hit["normal"] as Vector3).y) < 0.35


## How far the lip above the head reaches out from the face, searched outward. A ledge reaches from
## the face out, so the nearest sample with a standable top is the part the body can get onto.
func _ledge_out(space: PhysicsDirectSpaceState3D, body: CharacterBody3D, head: Vector3) -> float:
	# `out` is measured from the face, and the body axis sits rest_gap away from it: the ledge is
	# between the two, so the samples run from just inside the axis to well past it.
	for reach in [0.1, 0.35, 0.6, 0.9, 1.2, 1.5]:
		var from: Vector3 = head + Vector3.UP * 0.8 - normal * (rest_gap - reach)
		var q := Layers.ray(from, from + Vector3.DOWN * (EDGE_PROBE + 1.0))
		q.exclude = [body.get_rid()]
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			continue
		if (hit["normal"] as Vector3).y < 0.6 or (hit["position"] as Vector3).y < head.y - 0.05:
			continue  # nothing to stand on, or something below the head
		return reach
	return 0.6  # it overhangs but has no top to stand on: tilt for a kerb-sized lip and try
