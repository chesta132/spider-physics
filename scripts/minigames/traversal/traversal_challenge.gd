extends Node3D
## One traversal challenge: pick the scouter up at the Starter table, fly through every ring as fast
## as you can, then bring it back to the Finisher table. The clock counts up from zero and the time
## decides the medal (see TraversalMedals). Rings are the children of Rings named Ring1, Ring2,
## Ring3...: add or remove them and the challenge finds them in that order.
##
## Start: stand still at the Starter and press interact. The player is held still while both scouters
## blink; then the player's scouter is on and the rings appear.
## Finish: with every ring collected, walk into the Finisher zone. The clock stops there; once the
## player is on the ground the scouters blink back and the result card shows.

signal started
signal ring_collected(done: int, total: int)
signal finished(time: float, medal: int)

const Endpoint := preload("res://scripts/minigames/traversal/traversal_endpoint.gd")
const Ring := preload("res://scripts/minigames/traversal/traversal_ring.gd")
const Hud := preload("res://scripts/minigames/traversal/traversal_hud.gd")

const ACTION := &"interact"
const DEFAULT_KEY := KEY_E
const PLAYER_SCOUTER_PATH := "Visual/Model/Rig/Skeleton/BoneAttachment3D/Scouter"
const PLAYER_ANIMATION_PATH := "Visual/Model/Rig/AnimationPlayer"
const MAX_START_SPEED := 2.0  # m/s, the player has to be about still to start
const BLINKS := 3             # on/off flashes of the scouters
const BLINK_STEP := 0.09      # s per half flash

enum State { IDLE, STARTING, RUNNING, FINISHING, DONE }

@export var medals: TraversalMedals
@export var ordered := true      ## rings must be taken in order; off lets them be taken in any order
@export var replayable := false  ## the starter resets after the result card, for another try

var state := State.IDLE
var elapsed := 0.0  # s, counts up from zero while RUNNING

var _rings: Array[Ring] = []
var _done := 0
var _player: CharacterBody3D
var _in_start_zone := false
var _in_finish_zone := false
var _finish_time := -1.0  # set when the finisher zone is entered with every ring collected

@onready var _starter: Endpoint = $Starter
@onready var _finisher: Endpoint = $Finisher
@onready var _hud: Hud = $Hud


func _ready() -> void:
	_ensure_action()
	_find_rings()
	_starter.player_entered.connect(_on_starter_entered)
	_starter.player_exited.connect(_on_starter_exited)
	_finisher.player_entered.connect(_on_finisher_entered)
	_finisher.player_exited.connect(_on_finisher_exited)
	_hud.result_closed.connect(_on_result_closed)
	_hud.setup(medals)
	_reset_world()


func _process(delta: float) -> void:
	match state:
		State.IDLE:
			if _in_start_zone:
				_show_start_prompt()
		State.RUNNING:
			elapsed += delta
			_hud.set_time(elapsed)
		State.FINISHING:
			if _finish_time >= 0.0 and _player.grounded:
				_finish_time = -1.0
				_run_finish()


func _unhandled_input(event: InputEvent) -> void:
	if state == State.IDLE and _in_start_zone and _can_start() and event.is_action_pressed(ACTION):
		_begin()
		get_viewport().set_input_as_handled()


## Puts everything back to the idle look: scouter on the starter table, rings hidden.
func reset() -> void:
	state = State.IDLE
	_done = 0
	elapsed = 0.0
	_finish_time = -1.0
	_hud.hide_run()
	_reset_world()


func _reset_world() -> void:
	_starter.apply_phase(Endpoint.Phase.IDLE)
	_finisher.apply_phase(Endpoint.Phase.IDLE)
	for ring in _rings:
		ring.set_state(Ring.State.HIDDEN)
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


func _can_start() -> bool:
	return _player != null and _player.grounded and _player.velocity.length() < MAX_START_SPEED


func _show_start_prompt() -> void:
	var can_start := _can_start()
	_hud.show_prompt("%s  START TRAVERSAL CHALLENGE" % _key_name() if can_start else "STAND STILL TO START", can_start)


func _begin() -> void:
	state = State.STARTING
	_hud.hide_prompt()
	_freeze_player(true)
	var finals := {_starter.scouter: _starter.scouter_visible_for(Endpoint.Phase.RUNNING),
			_finisher.scouter: _finisher.scouter_visible_for(Endpoint.Phase.RUNNING)}
	if _player_scouter():
		finals[_player_scouter()] = true
	await _blink(finals)
	_freeze_player(false)
	_done = 0
	elapsed = 0.0
	for i in _rings.size():
		_rings[i].set_state(Ring.State.ACTIVE if (i == 0 or not ordered) else Ring.State.PENDING)
	_hud.show_run(_rings.size())
	state = State.RUNNING
	started.emit()


func _on_ring_collected(_ring: Node3D) -> void:
	_done += 1
	ring_collected.emit(_done, _rings.size())
	_hud.set_rings(_done, _rings.size())
	if ordered and _done < _rings.size():
		_rings[_done].set_state(Ring.State.ACTIVE)
	_check_finish_line()


func _on_finisher_entered(_body: Node3D) -> void:
	_in_finish_zone = true
	_check_finish_line()


func _on_finisher_exited(_body: Node3D) -> void:
	_in_finish_zone = false
	if state == State.RUNNING:
		_hud.hide_prompt()


## The run ends the moment the player is inside the finisher zone with every ring collected.
func _check_finish_line() -> void:
	if state != State.RUNNING or not _in_finish_zone:
		return
	if _done < _rings.size():
		_hud.show_prompt("COLLECT ALL THE RINGS FIRST", false)
		return
	_hud.hide_prompt()
	_finish_time = elapsed
	_hud.set_time(elapsed)
	state = State.FINISHING  # the clock stops here


func _run_finish() -> void:
	_hud.hide_run()
	_freeze_player(true)
	var finals := {_starter.scouter: _starter.scouter_visible_for(Endpoint.Phase.FINISHED),
			_finisher.scouter: _finisher.scouter_visible_for(Endpoint.Phase.FINISHED)}
	if _player_scouter():
		finals[_player_scouter()] = false
	await _blink(finals)
	_freeze_player(false)
	var time := elapsed
	var medal: int = medals.medal_for(time) if medals else TraversalMedals.Medal.NONE
	state = State.DONE
	finished.emit(time, medal)
	_hud.show_result(time, medal, medals)


func _on_result_closed() -> void:
	if replayable:
		reset()


func _on_starter_entered(body: Node3D) -> void:
	_player = body as CharacterBody3D
	_in_start_zone = true


func _on_starter_exited(_body: Node3D) -> void:
	_in_start_zone = false
	if state == State.IDLE:
		_hud.hide_prompt()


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
