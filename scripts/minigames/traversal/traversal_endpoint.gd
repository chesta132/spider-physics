extends Node3D
## One end of a traversal challenge: a table that can hold the scouter, and a zone that reports the
## player coming and going. Either end can start a run. The challenge says which end is the origin
## (the table the scouter is on) and which is the destination; this script only shows or hides the
## scouter for the phase of the run and that role.

signal player_entered(body: Node3D)
signal player_exited(body: Node3D)

enum Phase { IDLE, RUNNING, FINISHED }
enum Role { ORIGIN, DESTINATION }

const NO_COLLISION_GROUP := &"no_map_collision"  # see map_collision.gd

## While a run is going the destination table shows a scouter too, as the goal to bring it back to.
@export var show_scouter_at_destination_during_run := true

@onready var scouter: Node3D = get_node_or_null("Model/Scouter")


func _ready() -> void:
	if scouter:
		scouter.add_to_group(NO_COLLISION_GROUP)  # it is a prop, not a wall: no collision, no web anchor


## Idle: only the origin holds the scouter. After a run it has moved to the destination.
func scouter_visible_for(phase: Phase, role: Role) -> bool:
	match phase:
		Phase.IDLE:
			return role == Role.ORIGIN
		Phase.RUNNING:
			return role == Role.DESTINATION and show_scouter_at_destination_during_run
	return role == Role.DESTINATION


func apply_phase(phase: Phase, role: Role) -> void:
	if scouter:
		scouter.visible = scouter_visible_for(phase, role)


func _on_zone_body_entered(body: Node3D) -> void:
	if body is CharacterBody3D:
		player_entered.emit(body)


func _on_zone_body_exited(body: Node3D) -> void:
	if body is CharacterBody3D:
		player_exited.emit(body)
