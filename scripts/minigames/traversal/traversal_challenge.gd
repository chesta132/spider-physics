extends Node3D
## One traversal challenge: pick the scouter up at one table, fly through every ring as fast as you
## can, then bring it back down at the other table. The clock counts up from zero and the time
## decides the medal (see TraversalMedals). Rings are the children of Rings named Ring1, Ring2,
## Ring3...: add or remove them and the challenge finds them in that order.
##
## The scouter lives on one of the two tables, and a run can only start where it is. It starts on the
## Starter, so the first run goes Starter -> Finisher through Ring1..N. That run leaves the scouter on
## the Finisher, so the next run goes backwards, Finisher -> Starter through RingN..1, and leaves it
## on the Starter again. And so on, forever.
##
## Start: stand still at the table holding the scouter and press interact. The player is held still
## while the scouters blink; then the player's scouter is on and the rings appear.
## Finish: collect every ring, stand still at the other table and press interact. The clock stops
## there, the scouters blink back and the result card shows.

signal started(reversed: bool)
signal ring_collected(done: int, total: int)
signal finished(time: float, medal: int, reversed: bool)

const Endpoint := preload("res://scripts/minigames/traversal/traversal_endpoint.gd")
const Ring := preload("res://scripts/minigames/traversal/traversal_ring.gd")
const Hud := preload("res://scripts/minigames/traversal/traversal_hud.gd")

const ACTION := &"interact"
const DEFAULT_KEY := KEY_E
const PLAYER_SCOUTER_PATH := "Visual/Model/Rig/Skeleton/BoneAttachment3D/Scouter"
const PLAYER_ANIMATION_PATH := "Visual/Model/Rig/AnimationPlayer"
const MAX_ACT_SPEED := 2.0  # m/s, the player has to be about still to start or finish
const BLINKS := 3           # on/off flashes of the scouters
const BLINK_STEP := 0.09    # s per half flash

enum State { IDLE, STARTING, RUNNING, FINISHING }

@export var medals: TraversalMedals
@export var ordered := true           ## rings must be taken in order; off lets them be taken in any order
@export var start_reversed := false   ## the scouter starts on the Finisher, so the first run goes backwards

var state := State.IDLE
var elapsed := 0.0  # s, counts up from zero while RUNNING

var _rings: Array[Ring] = []      # Ring1..N, in number order
var _run_rings: Array[Ring] = []  # the rings of the run in progress, in the order they are taken
var _done := 0
var _holder: Endpoint             # the table the scouter is on (the origin of the next run)
var _player: CharacterBody3D
var _in_zone := {}                # Endpoint -> whether the player is inside its zone

@onready var _starter: Endpoint = $Starter
@onready var _finisher: Endpoint = $Finisher
@onready var _hud: Hud = $Hud


func _ready() -> void:
	_ensure_action()
	_find_rings()
	for endpoint in [_starter, _finisher]:
		_in_zone[endpoint] = false
		endpoint.player_entered.connect(_on_zone_entered.bind(endpoint))
		endpoint.player_exited.connect(_on_zone_exited.bind(endpoint))
	_hud.setup(medals)
	reset()


func _process(delta: float) -> void:
	match state:
		State.IDLE:
			_update_idle_prompt()
		State.RUNNING:
			elapsed += delta
			_hud.set_time(elapsed)
			_update_running_prompt()


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed(ACTION):
		return
	if state == State.IDLE and _hud.is_result_open():
		_hud.close_result()  # the first press only closes the card, so it never starts a run by accident
	elif state == State.IDLE and _in_zone[_holder] and _can_act():
		_begin()
	elif state == State.RUNNING and _in_zone[_destination()] and _done >= _run_rings.size() and _can_act():
		_finish()
	else:
		return
	get_viewport().set_input_as_handled()


## Puts everything back to how it starts: scouter on its first table, rings hidden, no run going.
func reset() -> void:
	state = State.IDLE
	_done = 0
	elapsed = 0.0
	_holder = _finisher if start_reversed else _starter
	_hud.hide_run()
	_hud.close_result()
	_hud.hide_prompt()
	for ring in _rings:
		ring.set_state(Ring.State.HIDDEN)
	_holder.apply_phase(Endpoint.Phase.IDLE, Endpoint.Role.ORIGIN)
	_destination().apply_phase(Endpoint.Phase.IDLE, Endpoint.Role.DESTINATION)
	var scouter := _player_scouter()
	if scouter:
		scouter.visible = false


## Rings are the children of Rings named Ring<number>, taken in number order.
func _find_rings() -> void:
	var pattern := RegEx.create_from_string("^Ring(\\d+)$")
	var found: Array[Array] = []
	for child in $Rings.get_children():
		var match_result := pattern.search(child.name)
		if match_result and child is Ring:
			found.append([match_result.get_string(1).to_int(), child])
	found.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	for entry in found:
		var ring: Ring = entry[1]
		ring.collected.connect(_on_ring_collected)
		_rings.append(ring)


func _destination() -> Endpoint:
	return _finisher if _holder == _starter else _starter


func _is_reversed() -> bool:
	return _holder == _finisher


## Starting and finishing both need the player on the ground and about still.
func _can_act() -> bool:
	return _player != null and _player.grounded and _player.velocity.length() < MAX_ACT_SPEED


func _update_idle_prompt() -> void:
	if _hud.is_result_open():
		_hud.hide_prompt()
	elif _in_zone[_holder]:
		var can_act := _can_act()
		var what := "START REVERSED CHALLENGE" if _is_reversed() else "START TRAVERSAL CHALLENGE"
		_hud.show_prompt("%s  %s" % [_key_name(), what] if can_act else "STAND STILL TO START", can_act)
	elif _in_zone[_destination()]:
		_hud.show_prompt("THE SCOUTER IS ON THE OTHER TABLE", false)
	else:
		_hud.hide_prompt()


func _update_running_prompt() -> void:
	if not _in_zone[_destination()]:
		_hud.hide_prompt()
	elif _done < _run_rings.size():
		_hud.show_prompt("COLLECT ALL THE RINGS FIRST", false)
	else:
		var can_act := _can_act()
		_hud.show_prompt("%s  RETURN THE SCOUTER" % _key_name() if can_act else "STAND STILL TO FINISH", can_act)


func _begin() -> void:
	state = State.STARTING
	_hud.hide_prompt()
	_hud.close_result()
	_freeze_player(true)
	var origin := _holder
	var destination := _destination()
	var finals := {
		origin.scouter: origin.scouter_visible_for(Endpoint.Phase.RUNNING, Endpoint.Role.ORIGIN),
		destination.scouter: destination.scouter_visible_for(Endpoint.Phase.RUNNING, Endpoint.Role.DESTINATION),
	}
	if _player_scouter():
		finals[_player_scouter()] = true
	await _blink(finals)
	_freeze_player(false)
	_done = 0
	elapsed = 0.0
	_run_rings.assign(_rings)
	if _is_reversed():
		_run_rings.reverse()
	for i in _run_rings.size():
		_run_rings[i].set_state(Ring.State.ACTIVE if (i == 0 or not ordered) else Ring.State.PENDING)
	_hud.show_run(_run_rings.size())
	state = State.RUNNING
	started.emit(_is_reversed())


func _on_ring_collected(_ring: Node3D) -> void:
	_done += 1
	ring_collected.emit(_done, _run_rings.size())
	_hud.set_rings(_done, _run_rings.size())
	if ordered and _done < _run_rings.size():
		_run_rings[_done].set_state(Ring.State.ACTIVE)


func _finish() -> void:
	state = State.FINISHING  # the clock stops here
	var time := elapsed
	var was_reversed := _is_reversed()
	_hud.hide_prompt()
	_hud.hide_run()
	_freeze_player(true)
	var origin := _holder
	var destination := _destination()
	var finals := {
		origin.scouter: origin.scouter_visible_for(Endpoint.Phase.FINISHED, Endpoint.Role.ORIGIN),
		destination.scouter: destination.scouter_visible_for(Endpoint.Phase.FINISHED, Endpoint.Role.DESTINATION),
	}
	if _player_scouter():
		finals[_player_scouter()] = false
	await _blink(finals)
	_freeze_player(false)
	_holder = destination  # the scouter now sits on the far table, so the next run goes the other way
	var medal: int = medals.medal_for(time) if medals else TraversalMedals.Medal.NONE
	state = State.IDLE
	finished.emit(time, medal, was_reversed)
	_hud.show_result(time, medal, medals, _key_name())


func _on_zone_entered(body: Node3D, endpoint: Endpoint) -> void:
	_player = body as CharacterBody3D
	_in_zone[endpoint] = true


func _on_zone_exited(_body: Node3D, endpoint: Endpoint) -> void:
	_in_zone[endpoint] = false


## Flashes every node in `finals` on and off together, then leaves each at its final visibility.
func _blink(finals: Dictionary) -> void:
	for i in BLINKS * 2:
		for node: Node3D in finals:
			if node:
				node.visible = not node.visible
		await get_tree().create_timer(BLINK_STEP).timeout
	for node: Node3D in finals:
		if node:
			node.visible = finals[node]


## Holds the player completely still: no movement, no momentum, the pose frozen. The camera stays free.
## The controller sets the animation speed again by itself once it runs.
func _freeze_player(frozen: bool) -> void:
	if _player == null:
		return
	_player.set_physics_process(not frozen)
	if frozen:
		_player.velocity = Vector3.ZERO
		var animation := _player.get_node_or_null(PLAYER_ANIMATION_PATH) as AnimationPlayer
		if animation:
			animation.speed_scale = 0.0


func _player_scouter() -> Node3D:
	if _player == null:
		return null
	return _player.get_node_or_null(PLAYER_SCOUTER_PATH) as Node3D


## The first key bound to the interact action, for the prompt text.
func _key_name() -> String:
	for event in InputMap.action_get_events(ACTION):
		if event is InputEventKey:
			return OS.get_keycode_string(event.physical_keycode)
	return OS.get_keycode_string(DEFAULT_KEY)


## Adds the interact action (E) when the project does not define it yet.
func _ensure_action() -> void:
	if InputMap.has_action(ACTION):
		return
	InputMap.add_action(ACTION)
	var key := InputEventKey.new()
	key.physical_keycode = DEFAULT_KEY
	InputMap.action_add_event(ACTION, key)
