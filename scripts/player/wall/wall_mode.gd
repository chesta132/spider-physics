extends RefCounted
## The player's wall mode: grabbing a face, crawling and running on it, jumping off, wrapping its
## corners, and the timed climb over a roof edge. The surface probing itself lives in wall.gd;
## this class turns its result into the player's forces, flags and timers.

const WALL_JUMP_TIME := 0.5   # s, how long a wall jump keeps the WALL JUMP state
const WALL_EDGE_TIME := 0.3   # s, edge transition window (climb over / step down)
const WALL_CLIMB_TIME := 0.3  # s, smooth climb from the wall face onto the roof
const WALL_REATTACH_CD := 0.12  # s, no re-grabbing the wall just jumped off
const WALL_ATTACH_SPEED := 3.0  # m/s, grounded attach needs at least this much horizontal speed

var climb_from := Vector3.ZERO
var climb_to := Vector3.ZERO
var climb_t := 0.0

var _p  # the player (controller.gd)


func attach(player) -> void:
	_p = player


## Attach to a vertical face when the body is moving into it.
func try_attach() -> void:
	if _p.fly or _p.watching or _p.zip_node.phase != _p.zip_node.Phase.IDLE or _p.web_mode.is_on():
		return
	if not _p.wall_node.probe(_p, _p.cam_right()):
		return
	if _p.wall_cd > 0.0 and _p.wall_node.normal.dot(_p.wall_cd_normal) > 0.7:
		return  # just jumped off this face: let the launch clear it first
	if _p.wish.dot(-_p.wall_node.normal) < 0.3:
		return  # not heading into the wall
	if not _p.grounded or _p.wall_node.on_lip(_p) or Vector3(_p.velocity.x, 0, _p.velocity.z).length() > WALL_ATTACH_SPEED:
		_p.wall_node.attach(_p, _p.cam_right(), _p.sprint)
		_p.last_event = "Wall attach"


## On the wall: crawl/run, wall jump, and the two edge handoffs.
func tick(dt: float) -> void:
	var inp := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var cr: Vector3 = _p.cam_right()
	var r: String = _p.wall_node.step(dt, _p, inp, _p.MASS, Input.is_action_just_pressed("jump"), _p.sprint, cr)
	_p.f_g = Vector3(0, -_p.MASS * _p.G, 0)
	_p.f_d = _p.drag(_p.velocity)
	_p.f_n = Vector3.ZERO  # on a wall the normal force is N, drawn separately from F_N
	_p.f_app = Vector3.ZERO
	_p.f_wall = _p.wall_node.f_wall
	_p.f_grip = _p.wall_node.f_grip
	_p.net = _p.f_g + _p.f_d + _p.f_n + _p.f_app
	_p.accel = _p.net / _p.MASS
	if r == "jump":
		_p.last_impulse = _p.MASS * _p.velocity
		_p.last_event = "Wall jump"
		_p.wall_jump_t = WALL_JUMP_TIME
		_p.wall_cd = WALL_REATTACH_CD  # grace: launch clear of this face before it can grab again
		_p.wall_cd_normal = _p.wall_node.normal
		_p.grounded = false
	_p.move_and_slide()
	_p.grounded = _p.is_on_floor()
	# An inner corner: the face the body ran into becomes the face it is on, so the crawl turns
	# the corner instead of pressing into it. Outer corners are handled by wrap() below.
	if _p.wall_node.active() and not _p.grounded:
		_p.wall_node.turn_inner(_p, cr)
	if not _p.wall_node.active():
		if not _p.grounded:
			_p.landing = false
		return
	if _p.grounded:
		# A sill or frame top under the feet is not the floor: the ground ends a step out from the
		# body. Stay in the crawl there, so S keeps meaning "down the wall" instead of handing the
		# body to walking, which walked it backwards off the ledge and dropped it.
		if _p.wall_node.on_lip(_p):
			_p.last_event = "Wall crawl over ledge"
			_p.landing = false
			return
		var over: bool = _p.wall_node.ended or _p.wall_node.over  # came up over a lip
		_p.wall_node.detach()  # ran down to the floor, or up and over a lip
		if over:
			_p.edge_up_t = WALL_EDGE_TIME  # same 0.3 s window as before; the body is already there
			_p.last_event = "Wall climb over"
		else:
			_p.edge_down_t = WALL_EDGE_TIME
			_p.last_event = "Wall edge down"
		return
	# Stay on the face: re-check contact, or wrap around an outer corner. Riding over a lip the
	# body loses the face for a moment — it is already past the edge, so let the tilt it just got
	# carry it out and gravity put it down on the top.
	if not _p.wall_node.stick(_p, dt):
		if _p.wall_node.ended or _p.wall_node.over:
			_p.wall_node.detach()
			_p.edge_up_t = WALL_EDGE_TIME
			_p.last_event = "Wall climb over"
			_p.landing = false
			return
		if _p.wall_node.wrap(_p, cr):
			_p.last_event = "Wall corner wrap"  # adopted the next face: the press takes it from here
			return
		# No face in front any more: leave the crawl so the AIR state's gravity owns the body, and
		# keep off this face for a moment so it cannot re-grab and hover in front of the edge.
		_p.wall_node.detach()
		_p.wall_cd = WALL_REATTACH_CD
		_p.wall_cd_normal = _p.wall_node.normal
		_p.last_event = "Wall detach"
		if not _p.grounded:
			_p.landing = false
		return
	# A roof edge, and only a roof edge: wall.top_edge() tests chest/wall, head/sky and the top.
	# Window frames and cornices keep the face above the head, so they never get here.
	var roof: Vector3 = _p.wall_node.top_edge(_p)
	if roof != Vector3.INF:
		start_climb(_p.wall_node.roof_stand(roof))
	if not _p.grounded:
		_p.landing = false


## Timed climb from the face onto the roof. Kinematic: no physics while it runs, so the future
## climb-over animation can drive the same window.
func start_climb(to: Vector3) -> void:
	_p.climbing = true
	climb_t = 0.0
	climb_from = _p.global_position
	climb_to = to
	_p.velocity = Vector3.ZERO
	_p.wall_node.detach()
	_p.f_wall = Vector3.ZERO
	_p.f_grip = Vector3.ZERO
	_p.last_event = "Wall edge up"


func climb_tick(dt: float) -> void:
	climb_t += dt
	var t := clampf(climb_t / WALL_CLIMB_TIME, 0.0, 1.0)
	_p.global_position = climb_from.lerp(climb_to, smoothstep(0.0, 1.0, t)) + Vector3.UP * sin(t * PI) * 0.12
	_p.velocity = Vector3.ZERO
	_p.f_g = Vector3(0, -_p.MASS * _p.G, 0)
	_p.f_d = Vector3.ZERO
	_p.f_n = Vector3.ZERO
	_p.f_app = Vector3.ZERO
	_p.f_wall = Vector3.ZERO
	_p.f_grip = Vector3.ZERO
	_p.net = _p.f_g
	_p.accel = Vector3.ZERO
	_p.grounded = false
	if t >= 1.0:
		_p.climbing = false
		_p.global_position = climb_to
		_p.grounded = true
		_p.edge_up_t = WALL_EDGE_TIME
