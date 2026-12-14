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

const InfoPanel := preload("res://scenes/ui/info/panel.tscn")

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


## Opens the help or credits panel on top of the menu. It goes under Root so it picks up the theme.
func show_panel(heading_text: String, hint_text: String, rows_data: Array, close_text := "CLOSE  (ESC)") -> void:
	_close_panel()
	var panel = InfoPanel.instantiate()
	panel_overlay = panel
	$Root.add_child(panel)
	panel.show_content(heading_text, hint_text, rows_data, close_text)
	panel.close_requested.connect(_close_panel)


func _close_panel() -> void:
	if panel_overlay and is_instance_valid(panel_overlay):
		panel_overlay.queue_free()
	panel_overlay = null
