extends RefCounted
## The player's zip mode: starting a zip (to a rooftop perch or a surface boost), riding it, and
## the perch where the player holds still on an edge until input. The rope and target logic
## lives in zip.gd; this class turns its result into the player's forces and flags.

var _p  # the player (controller.gd)


func attach(player) -> void:
	_p = player


## Ctrl: perch if a corner hint is in view, else a web pull at a real face, else nothing at all.
## Returns true only when something actually started, so an empty-air press changes no state.
func start() -> bool:
	# One traversal at a time: drop any web so the rope cannot fight the pull.
	_p.web_l.release(_p.flat_forward(), _p.velocity.length())
	_p.web_r.release(_p.flat_forward(), _p.velocity.length())
	_p.charging = false
	_p.landing = false
	if _p.zip_node.start_perch(_p.cam_ref, _p.get_rid(), _p.global_position, _p.velocity):
		_p.last_event = "Zip to perch"
		_p.pose.lean_pitch = 0.0  # reset the swing pitch: a zip starts with no vertical rotation
		return true
	if _p.zip_node.start_surface_boost(_p.cam_ref, _p.get_rid(), _p.global_position, _p.velocity):
		_p.last_event = "Web-zip boost"
		_p.pose.lean_pitch = 0.0
		return true
	return false  # aimed at empty air: no lunge, no web, no state change


func tick(dt: float) -> void:
	var r: String = _p.zip_node.step(dt, _p, _p.MASS, Input.is_action_pressed("jump"))
	_p.f_g = Vector3(0, -_p.MASS * _p.G, 0)
	_p.f_d = _p.drag(_p.velocity)
	_p.f_n = Vector3.ZERO
	_p.f_zip = _p.zip_node.f_zip
	_p.net = _p.f_g + _p.f_d + _p.f_zip
	_p.accel = _p.net / _p.MASS
	match r:
		"perched":
			_p.global_position = _p.zip_node.perch_position()
			_p.velocity = Vector3.ZERO
			_p.pose.snap_heading(atan2(_p.zip_node.perch_outward.x, _p.zip_node.perch_outward.z))  # face out over the drop, snapped
			_p.watching = true
			_p.grounded = true
			_p.last_event = "Perched"
			_p.last_impulse = Vector3.ZERO
			_p.f_zip = Vector3.ZERO
			_p.net = Vector3.ZERO
			_p.accel = Vector3.ZERO
			return
		"vault":
			_p.velocity = _p.zip_node.arrive_vel
			_p.last_impulse = _p.MASS * _p.velocity
			_p.last_event = "Perch vault"
			_p.grounded = false
	_p.move_and_slide()
	_p.grounded = _p.is_on_floor()
	if not _p.grounded:
		_p.landing = false


## Perched: hold still on the edge. Any movement, jump, web or zip input ends it.
func perch_tick(dt: float) -> void:
	_p.velocity = Vector3.ZERO
	_p.f_g = Vector3(0, -_p.MASS * _p.G, 0)
	_p.f_n = Vector3(0, _p.MASS * _p.G, 0)
	_p.f_app = Vector3.ZERO
	_p.f_d = Vector3.ZERO
	_p.f_zip = Vector3.ZERO
	_p.net = _p.f_g + _p.f_n
	_p.accel = Vector3.ZERO
	_p.grounded = true
	if Input.is_action_just_pressed("jump"):
		# Point launch off the perch: a clean forward/up hop, not a walk-off.
		_p.velocity = _p.flat_forward() * 4.0 + Vector3.UP * _p.jump_speed() * 1.15
		_p.last_impulse = _p.MASS * _p.velocity
		_p.last_event = "Point launch"
		_p.watching = false
	elif _p.wish.length_squared() > 0.01:
		_p.watching = false
	elif Input.is_action_just_pressed("web_left") or Input.is_action_just_pressed("web_right"):
		_p.watching = false
		_p.web_mode.read_input()
