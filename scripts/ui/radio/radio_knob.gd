@tool
extends Control
## A pixel-art control knob drawn from square cells, in the same blocky look as the rest of the UI.
## Drag up or down, scroll the wheel, or use the arrow keys while it has focus.

signal value_changed(value: float)

const SWEEP := deg_to_rad(270.0)  # total turn from minimum to maximum, centred on straight up

const FACE := Color(0.20, 0.20, 0.22)
const HIGHLIGHT := Color(0.33, 0.33, 0.36)
const SHADE := Color(0.13, 0.13, 0.15)
const RIM := Color(0.07, 0.07, 0.09)
const INDICATOR := Color(0.92, 0.92, 0.95)
const FOCUS := Color(1.0, 1.0, 0.45)

@export_range(0.0, 1.0, 0.001) var value := 0.5:
	set(new_value):
		new_value = clampf(new_value, 0.0, 1.0)
		if is_equal_approx(new_value, value):
			return
		value = new_value
		queue_redraw()
		value_changed.emit(value)
@export var cells := 14:  ## knob diameter in square cells
	set(new_cells):
		cells = maxi(new_cells, 4)
		update_minimum_size()
		queue_redraw()
@export var cell_size := 4:  ## screen pixels per cell
	set(new_size):
		cell_size = maxi(new_size, 1)
		update_minimum_size()
		queue_redraw()
@export var drag_speed := 0.006  ## value change per pixel dragged
@export var wheel_step := 0.02
@export var key_step := 0.01

var _dragging := false


func _get_minimum_size() -> Vector2:
	return Vector2.ONE * cells * cell_size


func _notification(what: int) -> void:
	if what == NOTIFICATION_FOCUS_ENTER or what == NOTIFICATION_FOCUS_EXIT:
		queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			_dragging = event.pressed
			if event.pressed:
				grab_focus()
			accept_event()
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_UP:
			value += wheel_step
			accept_event()
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			value -= wheel_step
			accept_event()
	elif event is InputEventMouseMotion and _dragging:
		value -= event.relative.y * drag_speed
		accept_event()
	elif event.is_action_pressed("ui_right") or event.is_action_pressed("ui_up"):
		value += key_step
		accept_event()
	elif event.is_action_pressed("ui_left") or event.is_action_pressed("ui_down"):
		value -= key_step
		accept_event()


func _draw() -> void:
	var radius := cells * 0.5
	for cy in cells:
		for cx in cells:
			var dx := cx + 0.5 - radius
			var dy := cy + 0.5 - radius
			var dist := sqrt(dx * dx + dy * dy)
			if dist > radius:
				continue
			var color := FACE
			if dist > radius - 1.0:
				color = RIM
			elif dx + dy < -radius * 0.7:
				color = HIGHLIGHT
			elif dx + dy > radius * 0.8:
				color = SHADE
			_cell(cx, cy, color)
	# Indicator: two cells on the rim side of the face, at the angle of the current value.
	var angle := (value - 0.5) * SWEEP
	var dir := Vector2(sin(angle), -cos(angle))
	for depth in [2.5, 3.6]:
		var spot: Vector2 = dir * (radius - depth)
		_cell(roundi(radius + spot.x - 0.5), roundi(radius + spot.y - 0.5), INDICATOR)
	if has_focus():
		draw_rect(Rect2(Vector2.ZERO, Vector2.ONE * cells * cell_size), FOCUS, false, 2.0)


func _cell(cx: int, cy: int, color: Color) -> void:
	draw_rect(Rect2(cx * cell_size, cy * cell_size, cell_size, cell_size), color)
