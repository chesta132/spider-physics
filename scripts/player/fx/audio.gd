extends RefCounted
## Sound for the player: the touchdown thud and the wind bed. Cosmetic only, nothing reads it.

const Sound := preload("res://scripts/core/sound.gd")

const LAND_SOUND = preload("res://assets/sounds/landing.mp3")
const WIND_SOUND = preload("res://assets/sounds/wind.ogg")

# Touchdown thud: louder and deeper the faster the fall.
const LAND_MIN_SPEED := 5.0    # m/s, touchdowns slower than this stay silent (a tap jump lands at ~4.9)
const LAND_MAX_SPEED := 35.0   # m/s, touchdown speed that plays the loudest thud
const LAND_DB_MIN := -22.0     # dB, softest thud
const LAND_DB_MAX := -4.0      # dB, hardest thud
const LAND_PITCH_HEAVY := 0.85 # pitch of the hardest thud (softest plays at 1.0), harder = deeper
const LAND_PITCH_JITTER := 0.05  # random pitch spread so repeated landings do not sound identical

# Wind bed: swells with airborne speed.
const WIND_MIN_SPEED := 6.0    # m/s, below this airborne speed the wind is silent
const WIND_MAX_SPEED := 32.0   # m/s, airborne speed that plays the wind at full level
const WIND_DB_MIN := -36.0     # dB, wind level just above silent (the clip itself is quiet, ~-28 dBFS)
const WIND_DB_MAX := 3.0       # dB, wind level at full speed
const WIND_PITCH_MIN := 0.85   # pitch at the quietest, rising with speed
const WIND_PITCH_MAX := 1.2    # pitch at full speed
const WIND_FADE_IN := 2.5      # 1/s, how fast the wind swells in
const WIND_FADE_OUT := 4.0     # 1/s, how fast it drops away once on a surface
const WIND_STOP_LEVEL := 0.01  # level under which the loop is stopped

var _wind: AudioStreamPlayer   # looping wind bed, level driven by airborne speed
var _wind_level := 0.0         # 0..1, smoothed


## Adds the looping wind player under `parent`. Call once from the parent's _ready().
func attach(parent: Node) -> void:
	WIND_SOUND.set("loop", true)  # the clip is a seamless bed; loop it here so no import setting is needed
	_wind = AudioStreamPlayer.new()
	_wind.name = "WindSfx"
	_wind.stream = WIND_SOUND
	_wind.volume_db = WIND_DB_MIN
	parent.add_child(_wind)


## One thud per touchdown. `impact` is the downward speed at touchdown in m/s.
func play_landing(impact: float) -> void:
	if impact < LAND_MIN_SPEED:
		return
	var t := clampf(inverse_lerp(LAND_MIN_SPEED, LAND_MAX_SPEED, impact), 0.0, 1.0)
	var player := AudioStreamPlayer.new()
	player.stream = LAND_SOUND
	player.volume_db = lerpf(LAND_DB_MIN, LAND_DB_MAX, t)
	player.pitch_scale = lerpf(1.0, LAND_PITCH_HEAVY, t) * randf_range(1.0 - LAND_PITCH_JITTER, 1.0 + LAND_PITCH_JITTER)
	Sound.play_one_shot_player(player)  # no variance: the pitch is already set above


## Call every physics frame. The wind swells with `speed` while `airborne` (swing, fall, dive, zip,
## super jump) and fades out otherwise. The loop is stopped once it is inaudible.
func update_wind(dt: float, airborne: bool, speed: float) -> void:
	if _wind == null:
		return
	var target := 0.0
	if airborne:
		target = sqrt(clampf(inverse_lerp(WIND_MIN_SPEED, WIND_MAX_SPEED, speed), 0.0, 1.0))
	var rate := WIND_FADE_IN if target > _wind_level else WIND_FADE_OUT
	_wind_level = lerpf(_wind_level, target, 1.0 - exp(-rate * dt))
	if _wind_level < WIND_STOP_LEVEL:
		if _wind.playing:
			_wind.stop()
		return
	if not _wind.playing:
		_wind.play(randf() * WIND_SOUND.get_length())  # random start so it is not the same gust every time
	_wind.volume_db = lerpf(WIND_DB_MIN, WIND_DB_MAX, _wind_level)
	_wind.pitch_scale = lerpf(WIND_PITCH_MIN, WIND_PITCH_MAX, _wind_level)
