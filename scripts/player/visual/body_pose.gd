extends RefCounted
## Cosmetic pose of the body: which way it faces, how it hangs on a web, how it sits on a wall
## face. It only moves the "Visual" node and its "Model" child; physics never reads any of it.

const PlayerState := preload("res://scripts/player/state/player_state.gd")
const State = PlayerState.State

const TURN_RATE := 12.0       # 1/s, visual turn smoothing
const WALL_TURN_RATE := 14.0  # 1/s, visual turn while on a wall (smooth around corners)
const WALL_HUG := 0.20        # m, clearance kept between the body and the face it is on
const WALL_CRAWL_PIVOT := 0.75  # m, the crawl pivots around the hips; the run around the feet
const LEAN_SWING_PITCH := 55.0  # deg, biggest torso pitch while swinging, tipped forward (down-swing) or back (up-swing)
const LEAN_BANK := 25.0       # deg, biggest roll into the swing arc
const LEAN_IN := 6.0          # 1/s, blend into the web lean
const LEAN_OUT := 4.0         # 1/s, blend back upright
const LEAN_PIVOT := 0.95      # m, the body leans around the hips, not the feet

var heading := 0.0            # rad, Visual yaw: local +Z faces the way the body is pointed
var lean_pitch := 0.0         # rad, torso pitch toward the web (0 = upright)
var lean_roll := 0.0          # rad, bank into the swing arc
var wall_fwd := Vector3.FORWARD  # unit, last direction of travel along the face
var wall_pivot := 0.0         # m, body-space height the wall frame turns around
var wall_hug := 0.0           # m, how far the model is pulled toward the face

var _body: CharacterBody3D
var _visual: Node3D
var _model: Node3D            # null if the model is swapped for a plain mesh
var _wall                     # the wall.gd, web.gd and zip.gd nodes under the player
var _web_l
var _web_r
var _zip


func attach(body: CharacterBody3D, visual: Node3D, model: Node3D, wall, web_l, web_r, zip) -> void:
	_body = body
	_visual = visual
	_model = model
	_wall = wall
	_web_l = web_l
	_web_r = web_r
	_zip = zip


## Points the body along `yaw` at once, with no smoothing. For scripted arrivals such as landing on a perch.
func snap_heading(yaw: float) -> void:
	heading = yaw
	_visual.transform = Transform3D(Basis(Vector3.UP, heading), Vector3.ZERO)


func update_turn(dt: float, state: State) -> void:
	var on: bool = _wall.active()
	var h := Vector3(_body.velocity.x, 0, _body.velocity.z)
	if on:
		# Where the body points once it lets go: into the face it is on, whatever the speed.
		heading = atan2(-_wall.normal.x, -_wall.normal.z)
	elif h.length() >= 0.3:
		heading = lerp_angle(heading, atan2(h.x, h.z), clampf(TURN_RATE * dt, 0.0, 1.0))
	var want := Basis(Vector3.UP, heading)  # Visual local +Z faces the direction of travel
	if on:
		want = wall_frame()
	elif state == State.FLY:
		# Dev-fly glide: pitch the upright body onto its velocity.
		want = want * Basis(Vector3.RIGHT, air_pitch())
	var k := clampf((WALL_TURN_RATE if on else TURN_RATE) * dt, 0.0, 1.0)
	# Pivot and hug ramp with the same k as the rotation, so grabbing or leaving a face is one move.
	wall_pivot = lerpf(wall_pivot, WALL_CRAWL_PIVOT if _wall.phase == _wall.Phase.CRAWL else 0.0, k)
	wall_hug = lerpf(wall_hug, _wall.rest_gap - WALL_HUG if on else 0.0, k)
	var pivot := Vector3(0.0, wall_pivot, 0.0)
	# Turn and stick as one transform: interpolating the offset with the rotation keeps the body
	# flush through a corner at any angle, instead of taking the new face's normal for its position
	# while it is still turned to the old face (which reads as a tilt with a gap at the wall).
	var want_t := Transform3D(want, pivot - want * pivot - _wall.normal * wall_hug)
	_visual.transform = _visual.transform.interpolate_with(want_t, k)


## Head-leads-travel pitch for the dive and dev-fly states: the model's up axis is aimed at the
## velocity, so a dive points where he falls and a glide points where he flies. 0 when still.
func air_pitch() -> float:
	var run := Vector3(_body.velocity.x, 0.0, _body.velocity.z).length()
	if run < 0.01 and absf(_body.velocity.y) < 0.01:
		return 0.0
	return atan2(run, _body.velocity.y)


## Body frame on the face, built from the live normal so a slanted or tilted face tilts the body
## with it. RUN stands on the face: the body's up is the normal, so its "down" is into the surface
## and the feet stay planted; the chest follows travel along the face. CRAWL clings chest-first:
## the body's +Z is the inward normal and its up runs along the face.
func wall_frame() -> Basis:
	var n: Vector3 = _wall.normal
	var hv: Vector3 = _wall.wall_vel - n * _wall.wall_vel.dot(n)
	if hv.length() > 0.5:
		wall_fwd = hv.normalized()
	var face: Vector3 = wall_fwd - n * wall_fwd.dot(n)
	if face.length_squared() < 0.01:
		face = Vector3.UP - n * n.y
	face = face.normalized()
	if _wall.phase == _wall.Phase.CRAWL:
		var along: Vector3 = Vector3.UP - n * n.y
		if along.length_squared() < 0.01:
			along = face
		along = along.normalized()
		return Basis(along.cross(-n), along, -n)
	return Basis(n.cross(face), n, face)


## Cosmetic only: lean the body along the live web. On a swing it pitches with the rope (forward on
## the way down, back on the way up) and banks into the arc; on a zip the vertical pitch is reset.
## Physics never reads it.
func update_lean(dt: float, web_on: bool) -> void:
	if _model == null:
		return
	var to := _web_aim()
	var on := to.length_squared() > 0.04
	var want_pitch := 0.0
	var want_roll := 0.0
	if on:
		to = to.normalized()
		var vb := _visual.global_transform.basis  # yaw only: +Z is the direction of travel
		var fwd := to.dot(vb.z)
		var lat := to.dot(vb.x)
		if web_on:
			# The body hangs along the rope: its up axis points at the anchor. Anchor ahead (swinging
			# down) tips the head forward so the chest faces down; anchor behind (swinging up) tips it
			# back so the chest faces up. Pitch follows the arc up and down, not just yaw and bank.
			want_pitch = clampf(atan2(fwd, maxf(to.y, 0.05)), -deg_to_rad(LEAN_SWING_PITCH), deg_to_rad(LEAN_SWING_PITCH))
		# else: a zip keeps no vertical lean (want_pitch stays 0); only the bank applies
		want_roll = -clampf(atan2(lat, maxf(absf(fwd), 0.15)), -deg_to_rad(LEAN_BANK), deg_to_rad(LEAN_BANK))
	var k := 1.0 - exp(-(LEAN_IN if on else LEAN_OUT) * dt)
	lean_pitch = lerpf(lean_pitch, want_pitch, k)
	lean_roll = lerpf(lean_roll, want_roll, k)
	if absf(lean_pitch) < 0.002 and absf(lean_roll) < 0.002:
		_model.transform = Transform3D.IDENTITY  # exactly upright when no web is up
		return
	var b := Basis.from_euler(Vector3(lean_pitch, 0.0, lean_roll))
	var pivot := Vector3(0.0, LEAN_PIVOT, 0.0)
	_model.transform = Transform3D(b, pivot - b * pivot)


## Body -> live web anchor (both hands averaged), or the zip target; zero when neither is up.
func _web_aim() -> Vector3:
	var sum := Vector3.ZERO
	var n := 0
	if _web_l.phase != _web_l.Phase.IDLE:
		sum += _web_l.anchor - _body.global_position
		n += 1
	if _web_r.phase != _web_r.Phase.IDLE:
		sum += _web_r.anchor - _body.global_position
		n += 1
	if n > 0:
		return sum / float(n)
	if _zip.phase != _zip.Phase.IDLE:
		return _zip.target - _body.global_position
	return Vector3.ZERO
