extends CanvasLayer
## The on-screen side of a traversal challenge: the clock, the ring count, the medal targets, the
## prompt near an endpoint and the result card. It only shows what the challenge tells it to.

signal result_closed

const ICONS: Array[Texture2D] = [  # indexed by TraversalMedals.Medal: NONE, BRONZE, SILVER, GOLD
	preload("res://assets/minigames/traversal/medals/medal_none.png"),
	preload("res://assets/minigames/traversal/medals/medal_bronze.png"),
	preload("res://assets/minigames/traversal/medals/medal_silver.png"),
	preload("res://assets/minigames/traversal/medals/medal_gold.png"),
]
const MEDAL_NAMES := ["NO MEDAL", "BRONZE", "SILVER", "GOLD"]
const RESULT_TIME := 6.0  # s the result card stays up unless dismissed

var _result_open := false

@onready var _scoreboard: Control = %Scoreboard
@onready var _time: Label = %Time
@onready var _rings: Label = %Rings
@onready var _targets: Control = %Targets
@onready var _gold_time: Label = %GoldTime
@onready var _silver_time: Label = %SilverTime
@onready var _bronze_time: Label = %BronzeTime
@onready var _prompt: Label = %Prompt
@onready var _result: Control = %Result
@onready var _result_icon: TextureRect = %ResultIcon
@onready var _result_time: Label = %ResultTime
@onready var _result_medal: Label = %ResultMedal
@onready var _result_next: Label = %ResultNext


func _ready() -> void:
	_scoreboard.visible = false
	_prompt.visible = false
	_result.visible = false


func _unhandled_input(event: InputEvent) -> void:
	if _result_open and event.is_action_pressed(&"interact"):
		_close_result()
		get_viewport().set_input_as_handled()


static func format_time(time: float) -> String:
	return "%02d:%05.2f" % [floori(time / 60.0), fmod(time, 60.0)]


## Fills in the medal targets. Without medals the target row is hidden.
func setup(medals: TraversalMedals) -> void:
	_targets.visible = medals != null
	if medals:
		_gold_time.text = format_time(medals.gold)
		_silver_time.text = format_time(medals.silver)
		_bronze_time.text = format_time(medals.bronze)


func show_run(total_rings: int) -> void:
	_scoreboard.visible = true
	set_time(0.0)
	set_rings(0, total_rings)


func hide_run() -> void:
	_scoreboard.visible = false


func set_time(time: float) -> void:
	_time.text = format_time(time)


func set_rings(done: int, total: int) -> void:
	_rings.text = "RINGS %d/%d" % [done, total]


## `enabled` false dims the prompt: the action it names is not possible yet.
func show_prompt(text: String, enabled := true) -> void:
	_prompt.text = text
	_prompt.modulate.a = 1.0 if enabled else 0.6
	_prompt.visible = true


func hide_prompt() -> void:
	_prompt.visible = false


func show_result(time: float, medal: int, medals: TraversalMedals) -> void:
	_result_icon.texture = ICONS[medal]
	_result_time.text = format_time(time)
	_result_medal.text = MEDAL_NAMES[medal]
	if medals == null or medal == TraversalMedals.Medal.GOLD:
		_result_next.text = ""
	else:
		var next_medal: int = medal + 1
		_result_next.text = "NEXT: %s  %s" % [MEDAL_NAMES[next_medal], format_time(medals.target_for(next_medal))]
	_result.visible = true
	_result_open = true
	await get_tree().create_timer(RESULT_TIME).timeout
	if _result_open:
		_close_result()


func _close_result() -> void:
	_result_open = false
	_result.visible = false
	result_closed.emit()
