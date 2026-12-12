extends CanvasLayer
## Title UI shared by the start menu and the in-game pause menu. ESC on this layer emits back_pressed
## only while the layer is visible (pause menu), so the start menu ignores ESC.
## Layout and looks live in menu_ui.tscn and assets/ui/pixel_theme.tres; this script adds the splash
## wobble, the credit links and the help and credits panels.

signal play_pressed
signal back_pressed

const SPLASH_URL := "https://chardy.dev"
const HELP_ROWS := [
	["W / A / S / D", "Move"],
	["SHIFT", "Sprint / fast dive"],
	["SPACE", "Jump / wall jump / release web"],
	["HOLD SPACE", "Charge jump"],
	["HOLD LEFT CLICK", "Left web"],
	["HOLD RIGHT CLICK", "Right web"],
	["LEFT CTRL", "Zip to target"],
	["MOUSE WHEEL", "Zoom camera"],
	["ESC", "Pause / resume game"],
	["F3", "Physics menu"]
]
const CREDIT_ROWS := [
	["Developer", "Chesta"],
	["Developer", "Syafiq"],
	["Developer", "Tyas"],
	["Developer", "Faiq"],
	["Map", "Sketchfab", "https://sketchfab.com/3d-models/simple-cartoon-city-mega-pack-sample-city-73d0dbe3b20d4f2e8c77929239265f61"],
	["Avatar", "Sketchfab", "https://sketchfab.com/3d-models/lego-spiderman-a8acef5e02214bdd8360b003bfea5292"],
	["Background Music", "OpenGameArt", "https://opengameart.org/content/jetstream-joyride-looping"],
	["SFXs", "OpenGameArt", "https://opengameart.org"]
]

const LINK_COLOR := Color(0.55, 0.75, 1.0)
const LINK_HOVER_ALPHA := 0.6

@export var play_text := "PLAY"
@onready var splash: Button = $Root/Title/Splash
var panel_overlay: Control
var _splash_rotation := 0.0  # resting tilt set in the scene; the wobble swings around it

func _ready() -> void:
	var version: String = ProjectSettings.get_setting("application/config/version", "0.0")
	$Root/Buttons/Play.text = play_text
	var footer: Label = $Root/Footer
	footer.text = "debug" if OS.is_debug_build() else "v" + version
	_splash_rotation = splash.rotation


func _process(_delta: float) -> void:
	var t := Time.get_ticks_msec() * 0.001
	splash.rotation = _splash_rotation + sin(t * 4.0) * 0.02
	splash.scale = Vector2.ONE * (1.0 + sin(t * 6.0) * 0.04)

func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("ui_cancel"):
		return
	if panel_overlay and is_instance_valid(panel_overlay):
		_close_panel()
	elif visible:
		back_pressed.emit()
	else:
		return
	get_viewport().set_input_as_handled()

func _on_play_pressed() -> void:
	play_pressed.emit()


func _on_help_pressed() -> void:
	show_panel("HOW TO PLAY", "KEYBINDS", HELP_ROWS)


func _on_credit_pressed() -> void:
	show_panel("CREDITS", "SPECIAL THANKS TO", CREDIT_ROWS)


func _on_quit_pressed() -> void:
	get_tree().quit()


func _on_splash_pressed() -> void:
	OS.shell_open(SPLASH_URL)


func _make_link(label: Label, url: String) -> void:
	label.add_theme_color_override("font_color", LINK_COLOR)
	label.mouse_filter = Control.MOUSE_FILTER_STOP
	label.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	label.tooltip_text = url
	label.mouse_entered.connect(func() -> void: label.modulate.a = LINK_HOVER_ALPHA)
	label.mouse_exited.connect(func() -> void: label.modulate.a = 1.0)
	label.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			OS.shell_open(url))

## Modal panel: a dimmed overlay with a bevelled popup holding a heading, an optional hint, one line
## per entry of `rows_data` ([key, action] or [key, action, url]) and a close button.
## Modal panel: a dimmed overlay with a bevelled popup holding a heading, an optional hint, one line
## per entry of `rows_data` ([key, action] or [key, action, url]) and a close button. It goes under
## Root so it picks up the theme.
func show_panel(heading_text: String, hint_text: String, rows_data: Array, close_text := "CLOSE  (ESC)") -> void:
	_close_panel()
	var overlay := _make_overlay()
	panel_overlay = overlay
	$Root.add_child(overlay)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(center)
	var column := _make_popup(center)
	column.add_child(_make_label(heading_text, &"HeadingLabel", true))
	if not hint_text.is_empty():
		column.add_child(_make_label(hint_text, &"HintLabel", true))
	column.add_child(_make_rows(rows_data))
	var close := Button.new()
	close.text = close_text
	close.custom_minimum_size.y = 52
	close.add_theme_font_size_override("font_size", 24)  # smaller than the 32 px menu buttons
	close.pressed.connect(_close_panel)
	column.add_child(close)


func _make_overlay() -> ColorRect:
	var overlay := ColorRect.new()
	overlay.color = Color(0, 0, 0, 0.62)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	return overlay


## Adds the bevelled popup under `parent` and returns the column that the panel's content goes into.
func _make_popup(parent: Control) -> VBoxContainer:
	var popup := PanelContainer.new()
	popup.name = "HelpPopup"
	popup.custom_minimum_size = Vector2(560, 0)
	popup.theme_type_variation = &"BevelPanel"
	parent.add_child(popup)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	popup.add_child(column)
	return column


## The dark inset box with one line per row: a bold yellow key, then its action text.
func _make_rows(rows_data: Array) -> PanelContainer:
	var rows := PanelContainer.new()
	rows.theme_type_variation = &"InsetPanel"
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 6)
	rows.add_child(list)
	for row in rows_data:
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", 20)
		var key := _make_label(row[0], &"KeyLabel", false)
		key.custom_minimum_size.x = 190
		line.add_child(key)
		var action := _make_label(row[1], &"ActionLabel", false)
		if row.size() > 2:
			_make_link(action, row[2])
		line.add_child(action)
		list.add_child(line)
	return rows


func _make_label(text: String, variation: StringName, centered: bool) -> Label:
	var label := Label.new()
	label.text = text
	label.theme_type_variation = variation
	if centered:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return label


func _close_panel() -> void:
	if panel_overlay and is_instance_valid(panel_overlay):
		panel_overlay.queue_free()
	panel_overlay = null
