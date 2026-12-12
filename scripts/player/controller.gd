extends CharacterBody3D
## The player: a force-based movement controller, plus the glue that drives the model.
##
## Every physics frame one mode runs: _walk and _fly here, wall_mode (wall, climb-over) or zip_mode
## (zip, perch). A mode sums explicit forces, integrates velocity, then move_and_slide resolves
## contacts. Godot's solver owns the touchdown; this script only reads it. After that the frame is
## cosmetic: _refine_state picks the State, which picks the animation clip (animator), the body
## turn and lean (pose), and the sounds. Webs, zip and wall probing live in web/, zip/ and wall/.
##
## Kerbs: the city's sidewalks are 0.20 m high. At the capsule's bottom sphere that edge reads as a
## ~60 deg contact normal, so floor_max_angle in player.tscn is 65 deg: inside the floor angle it
## is a slope the solver walks up, outside it a wall that cancels all motion. No step-up code.
## Child "Visual" is cosmetic only; its "Body" mesh is recolored per state.
const PlayerAudio := preload("res://scripts/player/fx/audio.gd")
const LandingCrack := preload("res://scripts/player/fx/landing_crack.gd")
const PlayerAnimator := preload("res://scripts/player/visual/animator.gd")
const BodyPose := preload("res://scripts/player/visual/body_pose.gd")
const WallMode := preload("res://scripts/player/wall/wall_mode.gd")
const ZipMode := preload("res://scripts/player/zip/zip_mode.gd")

const PlayerState := preload("res://scripts/player/state/player_state.gd")
const State = PlayerState.State  # aliases, so callers keep writing PC.State.IDLE
const STATE_NAMES = PlayerState.NAMES
const STATE_COLORS = PlayerState.COLORS

const MASS := 70.0           # kg
const G := 9.8               # m/s^2
const WALK_SPEED := 5.0      # m/s
const RUN_SPEED := 9.0       # m/s
const MU_GRIP := 6.5         # ground grip coefficient (game tuning). Caps traction.
const GRIP_ACCEL := MU_GRIP * G  # m/s^2, max ground accel or brake
const AIR_ACCEL := 2.0       # m/s^2, air steering outside a dive
const JUMP_HEIGHT := 1.2     # m, tap jump apex
const SUPER_HEIGHT := 10.0   # m, full-charge apex
const SUPER_HORIZ := 8.0     # m/s, horizontal launch speed when WASD held at release
const CHARGE_TIME := 1.0     # s, hold time for full charge
const TAP_TIME := 0.2        # s, a shorter hold is a normal jump
const CONTACT_T := 0.05      # s, push-off contact time; launch force = J / CONTACT_T
const DRAG_K := 0.3          # kg/m, normal air drag: F_d = k |v| v
const DRAG_K_FAST := 0.15    # kg/m, fast dive: smaller effective cross-section
const DIVE_DROP := 2.0       # m below the air peak before a dive begins
const DIVE_STEER := 3.0      # m/s^2, normal dive steering
const DIVE_STEER_FAST := 1.0 # m/s^2, fast dive steering
const LAND_DROP := 3.0       # m, a fall this far below the air peak counts as a heavy landing
const SWING_VY := 1.5        # m/s, |velocity.y| above this splits the swing into up/down states
const SWING_JUMP_UP := 6.0   # m/s, upward kick of a jump taken out of a swing
const SWING_JUMP_FWD := 3.0  # m/s, forward kick of a swing jump
const FLY_SPEED := 14.0      # m/s, dev noclip only

var state := State.IDLE
var grounded := false
var sprint := false
var fly := false
var wish := Vector3.ZERO
var f_g := Vector3.ZERO
var f_n := Vector3.ZERO
var f_app := Vector3.ZERO
var f_d := Vector3.ZERO
var f_zip := Vector3.ZERO       # N, zip pull force (F3 FBD)
var f_wall := Vector3.ZERO      # N, wall normal force (F3 FBD)
var f_grip := Vector3.ZERO      # N, wall friction holding the body up (F3 FBD)
var net := Vector3.ZERO
var accel := Vector3.ZERO
var last_impulse := Vector3.ZERO
var last_event := "none"
var peak_fn := 0.0           # N, largest normal force from the last launch or touchdown
var impact_force := 0.0      # N, normal force of the solver's stop on the touchdown frame: m * dv / dt
var charging := false
var charge_t := 0.0          # s, how long jump is held on the ground
var launch_super := false    # true while rising from a super jump
var landing := false         # true from a heavy touchdown until the player gives input
var watching := false        # perched on a rooftop edge, holding still until input
var holding := false         # jump held on the ground, before the charge delay elapses
var swing_launch := false     # true from a swing launch until touchdown: SWING JUMP state
var wall_jump_t := 0.0       # s, WALL JUMP window after leaving a wall
var wall_cd := 0.0           # s, re-attach grace after a wall jump
var wall_cd_normal := Vector3.ZERO  # normal of the face that was jumped off
var edge_up_t := 0.0         # s, WALL EDGE UP window after climbing onto a roof
var edge_down_t := 0.0       # s, WALL EDGE DOWN window after stepping off a wall
var climbing := false        # mid climb-over: a timed interpolation, no physics
var diving := false
var fast := false
var air_peak := 0.0          # m, highest point since leaving the ground
var drag_loss := 0.0         # J, energy removed by air drag since takeoff

var animator := PlayerAnimator.new()
var pose := BodyPose.new()
var wall_mode := WallMode.new()
var zip_mode := ZipMode.new()
var _audio := PlayerAudio.new()
var _crack := LandingCrack.new()

@onready var visual: Node3D = $Visual
@onready var model: Node3D = visual.get_node_or_null("Model")  # null if the model is swapped
@onready var anim: AnimationPlayer = visual.get_node_or_null("Model/Rig/AnimationPlayer")  # null if the model is swapped
@onready var web_l = $WebLeft
@onready var web_r = $WebRight
@onready var zip_node = $Zip
@onready var wall_node = $Wall
@onready var cam_ref: Camera3D = $Pivot/Pitch/Arm/Camera
@onready var state_label: Label3D = $StateLabel


func _ready() -> void:
	animator.attach(anim)
	pose.attach(self, visual, model, wall_node, web_l, web_r, zip_node)
	wall_mode.attach(self)
	zip_mode.attach(self)
	state_label.visible = OS.is_debug_build()
	web_l.side = -1.0
	web_r.side = 1.0
	_audio.attach(self)


func _physics_process(dt: float) -> void:
	if OS.is_debug_build() and Input.is_action_just_pressed("debug_fly"):
		fly = not fly
		velocity = Vector3.ZERO
		charging = false
		holding = false
		launch_super = false
		swing_launch = false
		landing = false
		drag_loss = 0.0
	wish = _camera_relative_wish()
	sprint = Input.is_action_pressed("sprint")
	f_wall = Vector3.ZERO
	f_grip = Vector3.ZERO
	wall_jump_t = maxf(wall_jump_t - dt, 0.0)
	wall_cd = maxf(wall_cd - dt, 0.0)
	edge_up_t = maxf(edge_up_t - dt, 0.0)
	edge_down_t = maxf(edge_down_t - dt, 0.0)
	if Input.is_action_just_pressed("zip") and not fly and zip_node.phase == zip_node.Phase.IDLE:
		if zip_mode.start():
			watching = false  # a real zip started, so leave the perch
	if climbing:
		wall_mode.climb_tick(dt)
	elif watching:
		zip_mode.perch_tick(dt)
	elif zip_node.phase != zip_node.Phase.IDLE:
		zip_mode.tick(dt)
	elif wall_node.active():
		wall_mode.tick(dt)
	elif fly:
		_fly(dt)
	else:
		_walk(dt)
	_set_state(_refine_state(state_for(fly, grounded, velocity.y, wish.length_squared() > 0.01, sprint)))
	pose.update_turn(dt, state)
	pose.update_lean(dt, _web_on())
	animator.update_speed(state, velocity, wall_node.wall_vel.length(), WALK_SPEED)
	_crack.update(dt, state == State.LAND)
	var airborne: bool = not grounded and not fly and not watching and not climbing and not wall_node.active()
	_audio.update_wind(dt, airborne, velocity.length())


func _walk(dt: float) -> void:
	var was_grounded := grounded
	grounded = is_on_floor()
	if grounded:
		air_peak = global_position.y
	else:
		air_peak = maxf(air_peak, global_position.y)  # highest point of the arc, for the dive threshold

	# Landing is opposite of idle: any movement or jump input ends it.
	if wish.length_squared() > 0.01 or Input.is_action_just_pressed("jump"):
		landing = false

	_web_input()
	var want := wish * (RUN_SPEED if sprint else WALK_SPEED)
	diving = not grounded and velocity.y < 0.0 and air_peak - global_position.y >= DIVE_DROP
	fast = diving and Input.is_action_pressed("fast_dive")

	# Jump: a press starts a hold on the ground. Movement is untouched until the hold passes
	# TAP_TIME; only then does the crouch-charge engage and brake. Release picks tap or super.
	if grounded and Input.is_action_just_pressed("jump"):
		holding = true
		charge_t = 0.0
		charging = false
	if holding:
		if grounded:
			charge_t += dt
			if charge_t >= TAP_TIME:
				charging = true  # the crouch now owns movement
		else:
			holding = false  # walked off the edge mid-hold: no launch
			charging = false
	if holding and Input.is_action_just_released("jump"):
		holding = false
		_launch()

	# Swing jump: Space while a web holds you launches off the arc, with its own state.
	if Input.is_action_just_pressed("jump") and not grounded and _web_on():
		_swing_jump()

	if charging:
		want = Vector3.ZERO  # crouch-charge: brake horizontally, WASD only sets the launch direction
	f_g = Vector3(0, -MASS * G, 0)
	if grounded:
		f_n = Vector3(0, MASS * G, 0)
		f_app = traction(Vector3(velocity.x, 0, velocity.z), want, dt)
	else:
		f_n = Vector3.ZERO
		var steer := DIVE_STEER_FAST if fast else (DIVE_STEER if diving else AIR_ACCEL)
		f_app = Vector3.ZERO if _web_on() else wish * steer * MASS  # the rope owns the motion while swinging
	f_d = drag(velocity, DRAG_K_FAST if fast else DRAG_K)
	net = f_g + f_n + f_app + f_d
	accel = net / MASS
	velocity += accel * dt
	velocity += _web_step(dt)
	if not grounded:
		drag_loss += -f_d.dot(velocity) * dt
	var pre_vy := velocity.y
	move_and_slide()  # the solver stops the body on the floor; nothing below writes velocity.y
	var now_grounded := is_on_floor()
	web_l.project(self, now_grounded)  # fixed-length rope: back onto the arc after the solver moved the body
	web_r.project(self, now_grounded)
	if was_grounded and not now_grounded:
		air_peak = global_position.y  # takeoff
	if now_grounded and not was_grounded:
		impact_force = 0.0
		if pre_vy < -0.5:
			impact_force = MASS * absf(velocity.y - pre_vy) / dt  # FBD spike: the solver's stop, shown not integrated
			_touchdown(-pre_vy, air_peak - global_position.y)
	grounded = now_grounded
	if not grounded:
		landing = false
	wall_mode.try_attach()


func _web_on() -> bool:
	return _web_count() > 0


## Live webs: 1 or 2. Picks the one-web or two-web variant of the swing clips.
func _web_count() -> int:
	var n := 0
	if web_l.phase != web_l.Phase.IDLE:
		n += 1
	if web_r.phase != web_r.Phase.IDLE:
		n += 1
	return n


func _web_input() -> void:
	var fwd := _flat_forward()
	if Input.is_action_just_pressed("web_left") and web_l.phase == web_l.Phase.IDLE:
		web_l.fire(cam_ref, get_rid())
	if Input.is_action_just_pressed("web_right") and web_r.phase == web_r.Phase.IDLE:
		web_r.fire(cam_ref, get_rid())
	if Input.is_action_just_released("web_left"):
		_launch_web(web_l, fwd)
	if Input.is_action_just_released("web_right"):
		_launch_web(web_r, fwd)


func _launch_web(w, fwd: Vector3) -> void:
	var kick: Vector3 = w.release(fwd, velocity.length())
	if kick != Vector3.ZERO:
		velocity += kick
		if velocity.y > 0.0:
			swing_launch = true  # released on the up-swing: a swing launch


func _web_step(dt: float) -> Vector3:
	var fwd := _flat_forward()  # swing drive uses camera yaw only; pitch must not push the body into the floor
	var dv: Vector3 = web_l.step(dt, MASS, velocity, fwd, wish, grounded)
	dv += web_r.step(dt, MASS, velocity, fwd, wish, grounded)
	return dv


func _cam_right() -> Vector3:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return Vector3.RIGHT
	return cam.global_transform.basis.x


func _flat_forward() -> Vector3:
	var f := -cam_ref.global_transform.basis.z
	f.y = 0.0
	return f.normalized() if f.length_squared() > 0.001 else Vector3.FORWARD























func _swing_jump() -> void:
	var fwd := _flat_forward()
	web_l.release(fwd, velocity.length())
	web_r.release(fwd, velocity.length())
	var kick := Vector3.UP * SWING_JUMP_UP + fwd * SWING_JUMP_FWD
	velocity += kick
	swing_launch = true
	last_impulse = MASS * kick
	last_event = "Swing jump"
	charging = false
	holding = false


func _launch() -> void:
	charging = false
	holding = false
	landing = false
	var tap := charge_t < TAP_TIME
	var charge := 0.0 if tap else clampf(charge_t / CHARGE_TIME, 0.0, 1.0)
	var old_v := velocity
	velocity.y = speed_for_height(super_height(charge))
	if not tap and wish.length_squared() > 0.01:
		velocity.x = wish.x * SUPER_HORIZ
		velocity.z = wish.z * SUPER_HORIZ
	grounded = false  # skip this frame's ground traction so the launch velocity stays intact
	launch_super = not tap
	last_impulse = MASS * (velocity - old_v)  # Ch.6: J = m dv
	peak_fn = MASS * G + last_impulse.length() / CONTACT_T
	last_event = "Jump" if tap else "Super jump"
	air_peak = global_position.y
	drag_loss = 0.0


func _touchdown(impact: float, drop: float) -> void:
	last_impulse = Vector3(0, MASS * impact, 0)  # Ch.6: J = m dv, the ground removes this momentum
	peak_fn = MASS * G + impact_force
	launch_super = false
	swing_launch = false
	landing = drop >= LAND_DROP
	if landing:
		_crack.spawn(self)
		_audio.play_landing(impact)
	last_event = "Landing"


func _refine_state(s: State) -> State:
	if watching:
		return State.WATCHING
	if zip_node.phase != zip_node.Phase.IDLE:
		return State.ZIP
	if climbing or edge_up_t > 0.0:
		return State.WALL_EDGE_UP
	if edge_down_t > 0.0:
		return State.WALL_EDGE_DOWN
	if wall_node.active():
		return State.WALL_RUN if wall_node.phase == wall_node.Phase.RUN else State.WALL_CRAWL
	if wall_jump_t > 0.0 and not grounded and velocity.y > 0.0:
		return State.WALL_JUMP
	if not grounded and _web_on():
		# Swing sub-states for future up/down animations. Dead zone holds the last one: no flicker.
		if velocity.y > SWING_VY:
			return State.SWING_UP
		if velocity.y < -SWING_VY:
			return State.SWING_DOWN
		if state == State.SWING_UP or state == State.SWING_DOWN:
			return state
		return State.SWING_UP
	if not grounded and swing_launch and not diving:  # a dive keeps its own state
		return State.SWING_JUMP
	if grounded and landing:
		return State.LAND
	if charging:
		return State.CHARGE
	if not grounded and (s == State.JUMP or s == State.FALL):
		if diving:
			return State.FAST_DIVE if fast else State.DIVE
		if launch_super and velocity.y > 0.0:
			return State.SUPER
	return s


func _fly(dt: float) -> void:
	var up := float(Input.is_action_pressed("jump")) - float(Input.is_action_pressed("fast_dive"))
	var dir := (wish + Vector3(0, up, 0)).limit_length(1.0)
	velocity = dir * FLY_SPEED
	# Dev noclip moves the body directly and skips collision on purpose.
	global_position += velocity * dt
	f_g = Vector3.ZERO
	f_n = Vector3.ZERO
	f_app = Vector3.ZERO
	f_d = Vector3.ZERO
	net = Vector3.ZERO
	accel = Vector3.ZERO
	grounded = false


func _set_state(s: State) -> void:
	var label: String = STATE_NAMES[s]
	if s == State.CHARGE:
		var n := roundi(clampf(charge_t / CHARGE_TIME, 0.0, 1.0) * 10.0)
		var bar := ""
		for i in 10:
			bar += "#" if i < n else "-"
		label += "  [" + bar + "]"
	state = s
	state_label.text = label
	if not animator.show_state(s, _web_count()):
		return
	state_label.modulate = STATE_COLORS[s]
	var body := visual.get_node_or_null("Body") as MeshInstance3D  # absent with a real model
	if body:
		var mat := StandardMaterial3D.new()
		mat.albedo_color = STATE_COLORS[s]
		body.material_override = mat


func _camera_relative_wish() -> Vector3:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return Vector3.ZERO
	var b := cam.global_transform.basis
	var fwd := -b.z
	fwd.y = 0.0
	var right := b.x
	right.y = 0.0
	var inp := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	return (right.normalized() * inp.x - fwd.normalized() * inp.y).limit_length(1.0)


static func traction(h_vel: Vector3, want: Vector3, dt: float) -> Vector3:
	# Limit the velocity change per step to GRIP_ACCEL*dt. Friction force F = m*dv/dt, capped at mu*m*g.
	# Stops at a fixed rate with no exponential tail (the old tau-based form slid ~0.85 s).
	var dv := (want - h_vel).limit_length(GRIP_ACCEL * dt)
	return dv * MASS / dt


static func drag(v: Vector3, k: float = DRAG_K) -> Vector3:
	return -k * v.length() * v


static func speed_for_height(h: float) -> float:
	return sqrt(2.0 * G * h)


static func jump_speed() -> float:
	return speed_for_height(JUMP_HEIGHT)


static func super_height(charge: float) -> float:
	return lerpf(JUMP_HEIGHT, SUPER_HEIGHT, charge)


static func state_for(fly_on: bool, on_floor: bool, vy: float, moving: bool, run: bool) -> PlayerState.State:
	return PlayerState.from_motion(fly_on, on_floor, vy, moving, run)
