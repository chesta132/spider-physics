extends Node3D
## A shortwave radio the player can tune. Walk up to it and press the interact key to open the tuning
## minigame (radio_ui.tscn). The game is paused while it is open. Once the station locks, the radio
## counts as solved and the minigame closes by itself.

signal solved

const RadioUi := preload("res://scenes/minigames/radio/radio_ui.tscn")

const ACTION := &"interact"
const DEFAULT_KEY := KEY_E
const UI_LAYER := 25
const CLOSE_DELAY := 1.2  # s the LOCKED screen stays up before the radio closes itself

var is_solved := false

var _player_near := false
var _ui_layer: CanvasLayer  # exists only while the minigame is open

@onready var _prompt: CanvasLayer = $Prompt
@onready var _prompt_label: Label = $Prompt/Root/Label


func _ready() -> void:
	_ensure_action()
	_update_prompt()


func _unhandled_input(event: InputEvent) -> void:
	if _player_near and not is_solved and _ui_layer == null and event.is_action_pressed(ACTION):
		_open()
		get_viewport().set_input_as_handled()


func _on_zone_body_entered(body: Node3D) -> void:
	if body is CharacterBody3D:
		_player_near = true
		_update_prompt()


func _on_zone_body_exited(body: Node3D) -> void:
	if body is CharacterBody3D:
		_player_near = false
		_update_prompt()


func _open() -> void:
	_ui_layer = CanvasLayer.new()
	_ui_layer.layer = UI_LAYER
	_ui_layer.process_mode = Node.PROCESS_MODE_ALWAYS  # the knobs keep working while the game is paused
	add_child(_ui_layer)
	var ui = RadioUi.instantiate()
	_ui_layer.add_child(ui)
	ui.tuned.connect(_on_tuned)
	ui.closed.connect(_close)
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_update_prompt()


func _close() -> void:
	if _ui_layer == null:
		return
	_ui_layer.queue_free()
	_ui_layer = null
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_update_prompt()


func _on_tuned() -> void:
	is_solved = true
	solved.emit()
	await get_tree().create_timer(CLOSE_DELAY).timeout  # runs while paused: timers default to process_always
	_close()


func _update_prompt() -> void:
	_prompt.visible = _player_near and not is_solved and _ui_layer == null
	_prompt_label.text = "%s  TUNE THE RADIO" % _key_name()


## The first key bound to the interact action, for the prompt text.
func _key_name() -> String:
	for event in InputMap.action_get_events(ACTION):
		if event is InputEventKey:
			return OS.get_keycode_string(event.physical_keycode)
	return OS.get_keycode_string(DEFAULT_KEY)


## Adds the interact action (E) when the project does not define it yet, so the radio works before
## the key is added to the Input Map.
func _ensure_action() -> void:
	if InputMap.has_action(ACTION):
		return
	InputMap.add_action(ACTION)
	var key := InputEventKey.new()
	key.physical_keycode = DEFAULT_KEY
	InputMap.action_add_event(ACTION, key)
