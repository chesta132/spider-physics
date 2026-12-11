extends RefCounted
## Chooses the animation clip for each player State and sets how fast it plays. Cosmetic only:
## the physics never reads anything from here.
##
## Clips live in the rig's "moves" library: the ground and air set comes from tools/normalize_rig.gd,
## the web set from tools/add_swing_clips.gd.

const PlayerState := preload("res://scripts/player/state/player_state.gd")
const State = PlayerState.State

const FADE := 0.18   # s, crossfade between the grounded clips (idle/walk/run)
const SNAP := 0.10   # s, faster blend into the held jump / landing poses
const SWING_JUMP_LOOP_START := 0.4  # s, swing_jump = 0.2 s launch pose + 0.2 s blend, then loops from here to the end
const RATE := 0.9    # clip seconds per second at walk speed; scaled by actual ground speed

var _anim: AnimationPlayer  # null if the model is swapped for a plain mesh
var _state := State.IDLE
var _shown := -1         # State whose clip is playing
var _shown_webs := 0     # web count the clip was picked for (1 vs 2 web variants)


## Call once from the owner's _ready(). Does nothing without an AnimationPlayer.
func attach(anim: AnimationPlayer) -> void:
	_anim = anim
	if _anim == null:
		return
	_anim.animation_finished.connect(_on_finished)
	# The first play of this external clip makes AnimationPlayer build its track cache. Do that
	# before the first frame, rather than during the player's first swing jump.
	_prewarm("moves/swing_jump")


## Switches to the clip for `s`. Returns false when nothing changed (same state, same web count),
## so the caller can skip its own once-per-change work.
func show_state(s: State, webs: int) -> bool:
	_state = s
	if s == _shown and webs == _shown_webs:
		return false
	_shown = s
	_shown_webs = webs
	play_clip(s, webs)
	return true


## State -> clip. Swing states pick the one-web or two-web variant from `webs`. States without
## a clip of their own leave the last one running through its crossfade.
func play_clip(s: State, webs: int) -> void:
	if _anim == null:
		return
	var clip := ""
	match s:
		State.IDLE: clip = "idle"
		State.WALK: clip = "walk"
		State.RUN: clip = "run"
		State.JUMP: clip = "jump"
		State.FALL: clip = "fall"
		State.LAND: clip = "land"
		State.SWING_UP: clip = "swing_up_%d" % webs
		State.SWING_DOWN: clip = "swing_down_%d" % webs
		State.SWING_JUMP: clip = "swing_jump"
		State.ZIP: clip = "zip"
		State.CHARGE: clip = "charge"
		State.SUPER: clip = "super_jump"
		State.DIVE: clip = "dive"
		State.FAST_DIVE: clip = "fast_dive"
		State.FLY: clip = "dev_fly"
		State.WATCHING: clip = "watching"
		# WALL RUN has no clip of its own: it is the run stride, re-aimed at the face by the body frame.
		State.WALL_RUN: clip = "run"
		State.WALL_CRAWL: clip = "wall_crawl"
		State.WALL_JUMP: clip = "wall_jump"
		State.WALL_EDGE_UP: clip = "wall_edge_up"
		State.WALL_EDGE_DOWN: clip = "wall_edge_down"
		_:
			return
	if _anim.has_animation("moves/" + clip):
		# Impact states snap; the ground trio keeps the slower blend.
		var snap: bool = s == State.JUMP or s == State.LAND or s == State.SWING_JUMP or s == State.WALL_JUMP
		_anim.play("moves/" + clip, SNAP if snap else FADE)


## Playback follows real ground speed, so 5 m/s reads as a walk and 9 m/s as a run. On a face the
## same rule applies to speed ALONG the face: a crawl with no input holds its current pose exactly
## (speed_scale 0) and picks the motion back up when the body starts moving again.
func update_speed(state: State, velocity: Vector3, wall_speed: float, walk_speed: float) -> void:
	if _anim == null:
		return
	if state == State.FALL:
		# Faster descent advances the fall pose without changing physics or the clip's loop.
		_anim.speed_scale = clampf(0.8 + absf(velocity.y) / 18.0, 0.8, 1.4)
	elif state == State.WALL_CRAWL:
		_anim.speed_scale = 0.0 if wall_speed < 0.2 else clampf(RATE * wall_speed / walk_speed, 0.6, 1.4)
	elif state == State.WALL_RUN:
		_anim.speed_scale = clampf(RATE * wall_speed / walk_speed, 0.8, 1.4)
	elif state == State.SWING_UP or state == State.SWING_DOWN or state == State.SWING_JUMP or state == State.ZIP \
			or state == State.WALL_JUMP or state == State.WALL_EDGE_UP or state == State.WALL_EDGE_DOWN \
			or state == State.CHARGE or state == State.SUPER or state == State.DIVE or state == State.FAST_DIVE \
			or state == State.FLY or state == State.WATCHING:
		# Web clips, the wall one-shots and the held air/perch poses: physics and the state window set timing.
		_anim.speed_scale = 1.0
	else:
		_anim.speed_scale = clampf(RATE * Vector2(velocity.x, velocity.z).length() / walk_speed, 0.8, 1.4)


func _prewarm(path: String) -> void:
	if not _anim.has_animation(path):
		return
	_anim.play(path, 0.0)
	_anim.seek(0.0, true)
	_anim.stop()


## Godot only loops a whole clip, so swing_jump (launch pose + loop) is not set to loop: when it
## runs out while still swing-jumping, restart it past the launch pose.
func _on_finished(clip: StringName) -> void:
	if _state == State.SWING_JUMP and String(clip).ends_with("swing_jump"):
		_anim.play(clip, 0.0)
		_anim.seek(SWING_JUMP_LOOP_START, true)
