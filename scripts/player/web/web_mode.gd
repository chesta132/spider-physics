extends RefCounted
## The player's web mode: firing and releasing the two webs, the swing drive they add each frame,
## and the swing jump. The rope itself (anchor, tension, hands) lives in web.gd.

const SWING_JUMP_UP := 6.0   # m/s, upward kick of a jump taken out of a swing
const SWING_JUMP_FWD := 3.0  # m/s, forward kick of a swing jump

var _p  # the player (controller.gd)


func attach(player) -> void:
	_p = player


func is_on() -> bool:
	return count() > 0


## Live webs: 1 or 2. Picks the one-web or two-web variant of the swing clips.
func count() -> int:
	var n := 0
	if _p.web_l.phase != _p.web_l.Phase.IDLE:
		n += 1
	if _p.web_r.phase != _p.web_r.Phase.IDLE:
		n += 1
	return n


func read_input() -> void:
	var fwd: Vector3 = _p.flat_forward()
	if Input.is_action_just_pressed("web_left") and _p.web_l.phase == _p.web_l.Phase.IDLE:
		_p.web_l.fire(_p.cam_ref, _p.get_rid())
	if Input.is_action_just_pressed("web_right") and _p.web_r.phase == _p.web_r.Phase.IDLE:
		_p.web_r.fire(_p.cam_ref, _p.get_rid())
	if Input.is_action_just_released("web_left"):
		_launch(_p.web_l, fwd)
	if Input.is_action_just_released("web_right"):
		_launch(_p.web_r, fwd)


func _launch(w, fwd: Vector3) -> void:
	var kick: Vector3 = w.release(fwd, _p.velocity.length())
	if kick != Vector3.ZERO:
		_p.velocity += kick
		if _p.velocity.y > 0.0:
			_p.swing_launch = true  # released on the up-swing: a swing launch


func step(dt: float) -> Vector3:
	var fwd: Vector3 = _p.flat_forward()  # swing drive uses camera yaw only; pitch must not push the body into the floor
	var dv: Vector3 = _p.web_l.step(dt, _p.MASS, _p.velocity, fwd, _p.wish, _p.grounded)
	dv += _p.web_r.step(dt, _p.MASS, _p.velocity, fwd, _p.wish, _p.grounded)
	return dv


func swing_jump() -> void:
	var fwd: Vector3 = _p.flat_forward()
	_p.web_l.release(fwd, _p.velocity.length())
	_p.web_r.release(fwd, _p.velocity.length())
	var kick: Vector3 = Vector3.UP * SWING_JUMP_UP + fwd * SWING_JUMP_FWD
	_p.velocity += kick
	_p.swing_launch = true
	_p.last_impulse = _p.MASS * kick
	_p.last_event = "Swing jump"
	_p.charging = false
	_p.holding = false
