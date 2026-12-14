extends HBoxContainer
## One line of an info panel: a bold key and its action text. With a url the action becomes a link.

const LINK_COLOR := Color(0.55, 0.75, 1.0)
const LINK_HOVER_ALPHA := 0.6

@onready var _key: Label = $Key
@onready var _action: Label = $Action


## `row` is [key, action] or [key, action, url].
func setup(row: Array) -> void:
	_key.text = row[0]
	_action.text = row[1]
	if row.size() > 2:
		_make_link(row[2])


func _make_link(url: String) -> void:
	_action.add_theme_color_override("font_color", LINK_COLOR)
	_action.mouse_filter = Control.MOUSE_FILTER_STOP
	_action.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_action.tooltip_text = url
	_action.mouse_entered.connect(func() -> void: _action.modulate.a = LINK_HOVER_ALPHA)
	_action.mouse_exited.connect(func() -> void: _action.modulate.a = 1.0)
	_action.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			OS.shell_open(url))
