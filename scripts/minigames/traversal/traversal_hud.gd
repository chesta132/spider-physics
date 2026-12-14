extends CanvasLayer
## The on-screen side of a traversal challenge, kept small and out of the way in the top right corner:
## the clock with a live preview of the medal the run would earn right now, the ring count, and the
## result card. The prompt near a table sits at the bottom. It only shows what the challenge tells it to.

const ICONS: Array[Texture2D] = [  # indexed by TraversalMedals.Medal: NONE, BRONZE, SILVER, GOLD
	preload("res://assets/minigames/traversal/medals/medal_none.png"),
	preload("res://assets/minigames/traversal/medals/medal_bronze.png"),
	preload("res://assets/minigames/traversal/medals/medal_silver.png"),
	preload("res://assets/minigames/traversal/medals/medal_gold.png"),
]
const MEDAL_NAMES := ["NO MEDAL", "BRONZE", "SILVER", "GOLD"]

var _medals: TraversalMedals
var _rings_text := ""
var _result_open := false

@onready var _run: Control = %Run
@onready var _icon: TextureRect = %Icon
@onready var _time: Label = %Time
@onready var _info: Label = %Info
@onready var _prompt: Label = %Prompt
@onready var _result: Control = %Result
@onready var _result_icon: TextureRect = %ResultIcon
@onready var _result_time: Label = %ResultTime
@onready var _result_medal: Label = %ResultMedal
@onready var _result_next: Label = %ResultNext
@onready var _result_hint: Label = %ResultHint


func _ready() -> void:
	_run.visible = false
	_prompt.visible = false
	_result.visible = false


static func format_time(time: float) -> String:
	return "%02d:%05.2f" % [floori(time / 60.0), fmod(time, 60.0)]


## Gives the HUD the medal targets. Without medals the preview icon and the target line are hidden.
func setup(medals: TraversalMedals) -> void:
	_medals = medals
	_icon.visible = medals != null


func show_run(total_rings: int) -> void:
	_run.visible = true
	set_rings(0, total_rings)
	set_time(0.0)


func hide_run() -> void:
	_run.visible = false


## The clock, and the medal the run would earn if it ended now.
func set_time(time: float) -> void:
	_time.text = format_time(time)
	var medal: int = _medals.medal_for(time) if _medals else TraversalMedals.Medal.NONE
	_icon.texture = ICONS[medal]
	var target := ""
	if _medals and medal != TraversalMedals.Medal.NONE:
		target = "\n%s  %s" % [MEDAL_NAMES[medal], format_time(_medals.target_for(medal))]
	_info.text = _rings_text + target


func set_rings(done: int, total: int) -> void:
	_rings_text = "RINGS %d/%d" % [done, total]
	_info.text = _rings_text


## `enabled` false dims the prompt: the action it names is not possible yet.
func show_prompt(text: String, enabled := true) -> void:
	_prompt.text = text
	_prompt.modulate.a = 1.0 if enabled else 0.6
	_prompt.visible = true


func hide_prompt() -> void:
	_prompt.visible = false


## The result card. It stays until the challenge closes it (the player pressing interact).
func show_result(time: float, medal: int, medals: TraversalMedals, close_key: String) -> void:
	_result_icon.texture = ICONS[medal]
	_result_time.text = format_time(time)
	_result_medal.text = MEDAL_NAMES[medal]
	if medals == null or medal == TraversalMedals.Medal.GOLD:
		_result_next.text = ""
	else:
		var next_medal: int = medal + 1
		_result_next.text = "NEXT: %s  %s" % [MEDAL_NAMES[next_medal], format_time(medals.target_for(next_medal))]
	_result_hint.text = "%s  CLOSE" % close_key
	_result.visible = true
	_result_open = true


func close_result() -> void:
	_result_open = false
	_result.visible = false


func is_result_open() -> bool:
	return _result_open
