extends Node3D
## One hologram ring of a traversal challenge. The challenge owns its state: hidden before the run,
## pending (faint) while it is not next, active (solid, pulsing) while it can be collected, done after.
## Name rings Ring1, Ring2, Ring3... under the challenge's Rings node and the challenge finds them.

signal collected(ring: Node3D)

enum State { HIDDEN, PENDING, ACTIVE, DONE }

const PENDING_FADE := 0.75   # mesh transparency while pending (0 solid, 1 gone)
const PULSE_SPEED := 4.0
const PULSE_SIZE := 0.04
const POP_TIME := 0.25       # s, the burst when the ring is collected

var state := State.HIDDEN

var _meshes: Array[MeshInstance3D] = []

@onready var _model: Node3D = $Model
@onready var _zone: Area3D = $Zone


func _ready() -> void:
	for mesh in _model.find_children("*", "MeshInstance3D", true, false):
		_meshes.append(mesh)
	set_state(State.HIDDEN)


func _process(_delta: float) -> void:
	if state == State.ACTIVE:
		_model.scale = Vector3.ONE * (1.0 + sin(Time.get_ticks_msec() * 0.001 * PULSE_SPEED) * PULSE_SIZE)


func set_state(new_state: State) -> void:
	state = new_state
	visible = state == State.PENDING or state == State.ACTIVE
	_zone.set_deferred("monitoring", state == State.ACTIVE)
	_model.scale = Vector3.ONE
	_set_fade(PENDING_FADE if state == State.PENDING else 0.0)


func _set_fade(amount: float) -> void:
	for mesh in _meshes:
		mesh.transparency = amount


func _on_zone_body_entered(body: Node3D) -> void:
	if state == State.ACTIVE and body is CharacterBody3D:
		state = State.DONE
		_zone.set_deferred("monitoring", false)
		collected.emit(self)
		_pop()


## The burst: the ring swells and fades out, then hides.
func _pop() -> void:
	var tween := create_tween().set_parallel(true)
	tween.tween_property(_model, "scale", Vector3.ONE * 1.5, POP_TIME)
	tween.tween_method(_set_fade, 0.0, 1.0, POP_TIME)
	tween.chain().tween_callback(func() -> void: set_state(State.DONE))
