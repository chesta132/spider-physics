extends Node3D
const Layers := preload("res://scripts/core/layers.gd")  # collision layer bits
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
const STICK_TURN := 8.0       # 1/s, rate the crawl's normal turns onto a measured or new plane
const STICK_AGREE := 0.05     # s, the probes must agree this long before the plane is believed
const PROBE_AT := [0.35, 0.9, 1.55]  # m above the feet: the attach probe's sample heights, so a
                                     # prop shorter than the body is still a face to climb

# Wall stick, tunable on the Wall node: the crawl holds itself the measured distance from whatever
# it is on, every frame, so a tilted face or a corner at any angle needs no special case.
@export_group("Wall stick")
@export var stick_gap := 0.06    # m, gap kept off the face; also the dead band, so it never fights the press
@export var stick_gain := 8.0    # 1/s, distance error turned into a closing speed
@export var stick_max := 2.5     # m/s, cap on that speed, in or out
@export var protrude_max := 0.3  # m, deepest step-out the stick follows; deeper is a corner, not a gap
@export var probe_spread := 0.35 # m, offset of the four probes around the body's centre
@export var probe_thick := 0.07  # m, radius of the centre probe's sphere: a frame gap cannot swallow it

var phase := Phase.NONE
var normal := Vector3.ZERO    # unit wall normal, points out of the wall
var want_normal := Vector3.ZERO  # unit, the plane the crawl is turning onto (measured or a new face)
var stick_v := 0.0            # m/s along -normal: the stick's correction, added to the press
var hit_t := 0.0              # s, the probe set has agreed this long (plane hysteresis)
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
			want_normal = normal
			_set_right(cam_right)
			return true
	return false


## Grab the wall, keeping whatever tangential momentum the body already has.
func attach(body: CharacterBody3D, cam_right: Vector3, sprint: bool) -> void:
	_set_right(cam_right)
	rest_gap = _radius(body)
	lost_t = 0.0
	hit_t = 0.0
	stick_v = 0.0
	want_normal = normal
	wall_vel = body.velocity - normal * body.velocity.dot(normal)
	phase = Phase.RUN if sprint or wall_vel.length() > RUN_MIN else Phase.CRAWL


func detach() -> void:
	phase = Phase.NONE
	wall_vel = Vector3.ZERO
	f_wall = Vector3.ZERO
	f_grip = Vector3.ZERO
	lost_t = 0.0
	hit_t = 0.0
	stick_v = 0.0
	want_normal = Vector3.ZERO


## Capsule radius of the body's first CollisionShape3D: the axis-to-face gap when touching.
func _radius(body: CharacterBody3D) -> float:
	for c in body.get_children():
		if c is CollisionShape3D and c.shape is CapsuleShape3D:
			return (c.shape as CapsuleShape3D).radius
	return 0.45


## Swept sphere: how far along `motion` the body's centre can go before a surface stops it, INF
## when nothing is in the way. A sphere rather than a ray, so a thin gap does not let the probe
## through to whatever is behind it.
func _sweep(space: PhysicsDirectSpaceState3D, body: CharacterBody3D, from: Vector3, motion: Vector3, thick: float) -> float:
	var p := PhysicsShapeQueryParameters3D.new()
	var s := SphereShape3D.new()
	s.radius = thick
	p.shape = s
	p.transform = Transform3D(Basis(), from)
	p.motion = motion
	p.collision_mask = Layers.WORLD_MASK
	p.exclude = [body.get_rid()]
	var r := space.cast_motion(p)
	if r.size() < 2 or r[0] >= 1.0:
		return INF
	return motion.length() * r[0]


## Wall stick, every frame while crawling: ask the geometry where the face is around the body and
## correct the gap off what was measured. One thick sweep at the body's centre plus four rays offset
## around it give an average distance and an average normal, so a tilted face, a trim, a window
## frame or a corner at any angle all come out of the same numbers — no angle is assumed anywhere.
## The correction is a velocity (`stick_v`, read by step()) and the normal is blended, never
## snapped. A face lost in front of the centre probe is tolerated for CRAWL_STICK_TIME so hit/miss
## flicker cannot flip the state, and the last normal is held across that flicker.
func stick(body: CharacterBody3D, dt: float) -> bool:
	var space := body.get_world_3d().direct_space_state
	var base: Vector3 = body.global_position + Vector3.UP * 0.9
	var reach := rest_gap + REACH
	# Centre: a sphere, so a gap between two trims cannot swallow the probe and read a face that is
	# not in front of the body. The ray beside it is what supplies that sample's normal.
	var d := _sweep(space, body, base, -normal * reach, probe_thick)
	if d < INF:
		d += probe_thick  # the sweep stops where the sphere touches, so add the radius back to get the face
	var q := Layers.ray(base, base - normal * reach)
	q.exclude = [body.get_rid()]
	var hit := space.intersect_ray(q)
	if not hit.is_empty():
		d = minf(d, base.distance_to(hit["position"]))
	var clear := d < INF  # the face right in front of the body is still there
	var sum_d := d
	var sum_n := Vector3.ZERO
	var hits := 1 if clear else 0
	var ref := normal  # only samples on the same plane as the centre belong in the average
	if clear and not hit.is_empty() and absf((hit["normal"] as Vector3).y) < 0.35:
		ref = (hit["normal"] as Vector3).normalized()
		sum_n = ref
	# Four samples around the axis: one ray each would be a thin slice of the face, but on their own
	# they would also take a frame's side face for the plane, so they only join an agreeing average.
	for off in [right * probe_spread, -right * probe_spread, Vector3.UP * probe_spread, Vector3.DOWN * probe_spread]:
		var from: Vector3 = base + off
		var s := Layers.ray(from, from - normal * reach)
		s.exclude = [body.get_rid()]
		var h := space.intersect_ray(s)
		if h.is_empty():
			continue
		var n: Vector3 = (h["normal"] as Vector3).normalized()
		if absf(n.y) > 0.35 or n.dot(ref) < 0.5:
			continue  # floor, ceiling, or a different face than the one in front
		hits += 1
		sum_d += from.distance_to(h["position"])
		sum_n += n
	# A set that keeps agreeing is a plane; one that comes and goes is a corner being crossed, so
	# wait for a few frames before believing it, then turn the crawl's normal onto it at a rate.
	if hits >= 3:
		hit_t += dt
	else:
		hit_t = 0.0
	# The probes may only move the plane once the crawl is sitting on one: while a corner turn is
	# still under way the samples are mostly of the face being left, not of the one being taken.
	# And only onto the plane they are already on: a frame's side face, or the wall beside a
	# corner, is the corner logic's business — following it here is what made a window flicker.
	if hit_t >= STICK_AGREE and sum_n.length() > 0.001 and (want_normal == Vector3.ZERO or normal.dot(want_normal) > 0.999):
		var avg := sum_n.normalized()
		if avg.dot(normal) > 0.6:
			want_normal = avg
	if want_normal != Vector3.ZERO:
		normal = normal.slerp(want_normal, 1.0 - exp(-STICK_TURN * dt)).normalized()
	if not clear:
		stick_v = 0.0
		lost_t += dt
		return lost_t < CRAWL_STICK_TIME
	lost_t = 0.0
	# Proportional gap correction: positive pushes in while there is a gap, negative backs off a
	# step-out — a window frame, a trim — so the body rides over it instead of jamming into it. A
	# depth change deeper than a frame is not followed: that is a corner or an obstacle, and the
	# corner and ledge logic own those.
	var err: float = sum_d / hits - rest_gap - stick_gap
	if absf(err) <= stick_gap or err < -protrude_max:
		err = 0.0
	stick_v = clampf(err * stick_gain, -stick_max, stick_max)
	return true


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
	var travel_speed := travel.length()
	if travel_speed < 0.1:
		travel = right
		travel_speed = 0.0
	# stick() tolerates a lost face for lost_t seconds before this runs, and the body keeps moving
	# meanwhile. Stand the probe where it would have stood the moment the face was lost: from the
	# body's current spot the end face is out of the ray's reach at crawl speed.
	var lag := travel_speed * lost_t
	var from: Vector3 = base + travel.normalized() * (0.6 - lag) - normal * (rest_gap + 0.25)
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
	var face := found.normalized()  # measured off the new face, whatever angle it meets at
	want_normal = face  # the stick swings the crawl round onto it; nothing snaps
	_set_right(cam_right)
	rest_gap = _radius(body)
	wall_vel = wall_vel - face * wall_vel.dot(face)  # drop speed into the new wall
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
	want_normal = n  # the stick blends the crawl onto it, so a 45 deg corner swings round like a 90
	_set_right(cam_right)
	rest_gap = _radius(body)
	wall_vel = wall_vel - n * wall_vel.dot(n)  # drop speed into the new wall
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
	# Press in, plus the stick's correction from the last measurement: it pushes in while there is
	# a gap and backs off over a step-out, both as a velocity, so move_and_slide stays in charge.
	# One shot: a correction is only good for the step that follows the measurement it came from.
	body.velocity = wall_vel + (-normal) * (PRESS + stick_v)
	stick_v = 0.0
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
