extends Node3D
## One end of a traversal challenge: a table with a scouter on it and a zone that reports the player
## coming and going. The challenge decides the phase; this script only shows or hides the scouter for
## it. The starter shows it while idle, the finisher shows it once the run has begun (see the exports).

signal player_entered(body: Node3D)
signal player_exited(body: Node3D)

enum Phase { IDLE, RUNNING, FINISHED }

const NO_COLLISION_GROUP := &"no_map_collision"  # see map_collision.gd

@export var idle_visible := true       ## scouter on the table before the run
@export var running_visible := false   ## ... while the run is going
@export var finished_visible := false  ## ... after the run

@onready var scouter: Node3D = get_node_or_null("Model/Scouter")


func _ready() -> void:
	if scouter:
		scouter.add_to_group(NO_COLLISION_GROUP)  # it is a prop, not a wall: no collision, no web anchor


func scouter_visible_for(phase: Phase) -> bool:
	match phase:
		Phase.IDLE:
			return idle_visible
		Phase.RUNNING:
			return running_visible
	return finished_visible


func apply_phase(phase: Phase) -> void:
	if scouter:
		scouter.visible = scouter_visible_for(phase)


func _on_zone_body_entered(body: Node3D) -> void:
	if body is CharacterBody3D:
		player_entered.emit(body)


func _on_zone_body_exited(body: Node3D) -> void:
	if body is CharacterBody3D:
		player_exited.emit(body)
