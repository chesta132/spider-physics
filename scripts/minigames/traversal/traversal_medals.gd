class_name TraversalMedals
extends Resource
## Time targets for one traversal challenge. The clock counts up from zero, so a faster run earns a
## better medal. Make one per challenge.

enum Medal { NONE, BRONZE, SILVER, GOLD }  # the order is also the index into the HUD's medal icons

@export var gold := 45.0    ## s, finish at or under this for gold
@export var silver := 60.0  ## s
@export var bronze := 90.0  ## s


func medal_for(time: float) -> Medal:
	if time <= gold:
		return Medal.GOLD
	if time <= silver:
		return Medal.SILVER
	if time <= bronze:
		return Medal.BRONZE
	return Medal.NONE


## The time needed for `medal`, in seconds. NONE has no target.
func target_for(medal: int) -> float:
	match medal:
		Medal.GOLD:
			return gold
		Medal.SILVER:
			return silver
		Medal.BRONZE:
			return bronze
	return 0.0
