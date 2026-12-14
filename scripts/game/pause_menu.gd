extends Node
## The pause menu. Esc freezes the game and swings the camera round to face the spider, the same
## view as the start menu; Esc or CONTINUE swings it back and resumes.

const MenuUi := preload("res://scenes/ui/menu_ui.tscn")
const TRANSITION_TIME := 0.55  # s, camera move in either direction

var _ui: CanvasLayer
var _pause_camera: Camera3D
var _gameplay_camera: Camera3D
var _player_visual: Node3D
var _soundscape
var _tween: Tween


## `player_visual` is the player's Visual node, `gameplay_camera` the live camera that the pause
## camera starts from and returns to, `soundscape` the soundscape.gd node to mute and unmute.
func setup(player_visual: Node3D, gameplay_camera: Camera3D, soundscape) -> void:
	_player_visual = player_visual
	_gameplay_camera = gameplay_camera
	_soundscape = soundscape
	_pause_camera = Camera3D.new()
	_pause_camera.name = "PauseCamera"
	add_child(_pause_camera)
	_ui = MenuUi.instantiate()
	_ui.play_text = "CONTINUE"
	_ui.layer = 20
	_ui.process_mode = Node.PROCESS_MODE_ALWAYS
	_ui.visible = false
	_ui.play_pressed.connect(_toggle)
	_ui.back_pressed.connect(_toggle)
	add_child(_ui)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and not get_tree().paused:
		_toggle()
		get_viewport().set_input_as_handled()


func _toggle() -> void:
	var opening := not get_tree().paused
	get_tree().paused = opening
	_ui.visible = opening
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if opening else Input.MOUSE_MODE_CAPTURED
	if opening:
		_swing_to_menu_view()
	else:
		_swing_back_to_gameplay()
	_soundscape.set_game_paused(opening)


## Tweens from gameplay view to a camera placed where the start-menu camera sits relative to its avatar
## (menu.tscn: Avatar at (5.5, 0, 7.5), yaw -30, scale 2; Camera at (0, 4, 14)), applied to the player's
## Visual node. The camera then looks straight at the spider's chest, so it stays face to face.
func _swing_to_menu_view() -> void:
	var menu_avatar := Transform3D(Basis.from_euler(Vector3(0, deg_to_rad(-30), 0)).scaled(Vector3(2, 2, 2)), Vector3(5.5, 0, 7.5))
	var menu_camera := Transform3D(Basis.from_euler(Vector3(deg_to_rad(-8), 0, 0)), Vector3(0, 4, 14))
	var target := _player_visual.global_transform * (menu_avatar.affine_inverse() * menu_camera)
	target.basis = target.basis.orthonormalized()
	var from := _gameplay_camera.global_transform
	_pause_camera.global_transform = from
	_pause_camera.current = true
	if _tween:
		_tween.kill()
	_tween = create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_tween.tween_method(func(w: float) -> void: _pause_camera.global_transform = from.interpolate_with(target, w), 0.0, 1.0, TRANSITION_TIME).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


## Tweens from the pause view back to the live gameplay camera, then hands control back to it.
func _swing_back_to_gameplay() -> void:
	var from := _pause_camera.global_transform
	if _tween:
		_tween.kill()
	_tween = create_tween()
	_tween.tween_method(func(w: float) -> void: _pause_camera.global_transform = from.interpolate_with(_gameplay_camera.global_transform, w), 0.0, 1.0, TRANSITION_TIME).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
	_tween.tween_callback(func() -> void: _gameplay_camera.current = true)
