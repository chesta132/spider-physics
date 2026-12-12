extends Node3D
## Root of the game scene. It hosts the map and wires the pieces around the player: the music and
## the pause menu. With map_scene set, that scene is instanced under Greybox and the player is moved
## onto its Spawn marker. With it empty, the procedural test map is built instead.

const Soundscape := preload("res://scripts/game/soundscape.gd")
const PauseMenu := preload("res://scripts/game/pause_menu.gd")
const GreyboxMap := preload("res://scripts/world/greybox_map.gd")

@export var map_scene: PackedScene


func _ready() -> void:
	var soundscape := Soundscape.new()
	add_child(soundscape)
	var pause_menu := PauseMenu.new()
	add_child(pause_menu)
	var player_visual: Node3D = $Player/Visual
	var gameplay_camera: Camera3D = $Player/Pivot/Pitch/Arm/Camera
	pause_menu.setup(player_visual, gameplay_camera, soundscape)
	if map_scene:
		var map := map_scene.instantiate()
		$Greybox.add_child(map)
		var spawn := map.get_node_or_null("Spawn") as Node3D
		if spawn:
			$Player.global_position = spawn.global_position
		return
	GreyboxMap.build($Greybox)
