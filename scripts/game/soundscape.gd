extends Node
## The two music beds. The city ambience plays while the game runs; the menu music plays only while
## the pause menu is open. Both keep running through a pause (process mode ALWAYS) and are muted
## or unmuted by set_game_paused().

const MENU_MUSIC = preload("res://assets/sounds/background_music.mp3")
const AMBIENT = preload("res://assets/sounds/city_ambient.mp3")
const VOLUME_DB := -15.0

var _menu: AudioStreamPlayer
var _ambient: AudioStreamPlayer


func _ready() -> void:
	_menu = _start_bed(MENU_MUSIC)
	_menu.stream_paused = true
	_ambient = _start_bed(AMBIENT)


## While the game is paused, swap the ambience for the menu music, and back.
func set_game_paused(paused: bool) -> void:
	_ambient.stream_paused = paused
	_menu.stream_paused = not paused


func _start_bed(stream: AudioStream) -> AudioStreamPlayer:
	stream.set("loop", true)
	var player := AudioStreamPlayer.new()
	player.stream = stream
	player.volume_db = VOLUME_DB
	player.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(player)
	player.play()
	return player
