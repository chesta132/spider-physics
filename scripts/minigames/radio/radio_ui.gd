extends Control
## The radio tuning minigame. TUNE moves the frequency across the band, FINE trims the last fraction
## of a MHz, and GAIN has to be turned up before the station comes in. Hold the right frequency with
## enough gain for HOLD_TIME and the radio locks. The layout and looks are in radio_ui.tscn.
##
## Show it by adding the scene to a CanvasLayer. It emits `tuned` once the station locks and `closed`
## on Esc. Call reset() to start a new round with a new hidden frequency.

signal tuned
signal closed

const RadioKnob := preload("res://scripts/minigames/radio/radio_knob.gd")
const RadioSignalBar := preload("res://scripts/minigames/radio/radio_signal_bar.gd")
const LcdNoise := preload("res://scripts/minigames/radio/lcd_noise.gd")

const BAND_MIN := 88.0     # MHz
const BAND_MAX := 108.0    # MHz
const FINE_RANGE := 1.0    # MHz that FINE covers, centred on where TUNE points
const TOLERANCE := 0.1     # MHz either side of the station that still counts as tuned
const FALLOFF := 3.0       # MHz away from the station at which the signal is gone
const GAIN_NEEDED := 0.6   # GAIN below this keeps the station quiet even when it is tuned in
const HOLD_TIME := 1.0     # s to hold the right setting before the radio locks

@export var target_frequency := 0.0  ## 0 picks a random station when the scene starts

var frequency := 0.0
var locked := false

var _hold := 0.0

@onready var _tune: RadioKnob = %Tune
@onready var _fine: RadioKnob = %Fine
@onready var _gain: RadioKnob = %Gain
@onready var _frequency_label: Label = %Frequency
@onready var _status_label: Label = %Status
@onready var _bar: RadioSignalBar = %Bar
@onready var _noise: LcdNoise = %Noise


func _ready() -> void:
	if target_frequency <= 0.0:
		reset()
	_update_display()


## Starts a new round: a new hidden station and the knobs back to a neutral spot.
func reset() -> void:
	target_frequency = snappedf(randf_range(BAND_MIN + 1.0, BAND_MAX - 1.0), 0.1)
	locked = false
	_hold = 0.0
	_tune.value = randf()
	_fine.value = 0.5
	_gain.value = 0.2


func _process(delta: float) -> void:
	if locked:
		return
	_update_display()
	var in_window := _offset() <= TOLERANCE and _gain.value >= GAIN_NEEDED
	_hold = _hold + delta if in_window else 0.0
	if _hold >= HOLD_TIME:
		locked = true
		_update_display()
		tuned.emit()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		closed.emit()
		get_viewport().set_input_as_handled()


func _offset() -> float:
	return absf(frequency - target_frequency)


func _update_display() -> void:
	frequency = BAND_MIN + (BAND_MAX - BAND_MIN) * _tune.value + (_fine.value - 0.5) * FINE_RANGE
	var closeness := clampf(1.0 - _offset() / FALLOFF, 0.0, 1.0)
	var strength := closeness * closeness * lerpf(0.4, 1.0, _gain.value)
	if locked:
		strength = 1.0
	_frequency_label.text = "%.1f" % frequency
	_bar.value = strength
	_noise.noise = 1.0 - strength
	if locked:
		_status_label.text = "LOCKED"
	elif _offset() <= TOLERANCE and _gain.value < GAIN_NEEDED:
		_status_label.text = "LOW GAIN"
	else:
		_status_label.text = "SEARCHING"
