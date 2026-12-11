extends RefCounted
## The player's movement states: the enum, a display name and colour for each, and the plain
## ground/air/fly classification that every richer state is refined from.

enum State { IDLE, WALK, RUN, JUMP, FALL, FLY, CHARGE, SUPER, DIVE, FAST_DIVE, LAND, ZIP, WATCHING, SWING_UP, SWING_DOWN, SWING_JUMP, WALL_CRAWL, WALL_RUN, WALL_JUMP, WALL_EDGE_UP, WALL_EDGE_DOWN }

## Display name per State, in enum order. Shown on the debug label and the F3 HUD.
const NAMES := ["IDLE", "WALK", "RUN", "JUMP", "FALL", "DEV-FLY", "CHARGE", "SUPER JUMP", "DIVE", "FAST DIVE", "LAND", "ZIP", "WATCHING", "SWING UP", "SWING DOWN", "SWING JUMP", "WALL CRAWL", "WALL RUN", "WALL JUMP", "WALL EDGE UP", "WALL EDGE DOWN"]

## Debug colour per State, in enum order. Tints the state label and the placeholder body.
const COLORS := [
	Color(0.6, 0.6, 0.6), Color(0.2, 0.8, 0.3), Color(1.0, 0.55, 0.0),
	Color(0.2, 0.8, 1.0), Color(0.9, 0.2, 0.8), Color(1.0, 1.0, 1.0),
	Color(1.0, 0.9, 0.1), Color(0.6, 0.1, 1.0), Color(0.1, 0.3, 1.0),
	Color(1.0, 0.1, 0.1), Color(0.5, 0.3, 0.1), Color(0.0, 0.95, 0.85), Color(0.55, 0.35, 0.95),
	Color(0.35, 0.8, 1.0), Color(0.1, 0.35, 0.9), Color(0.95, 1.0, 0.35),
	Color(0.75, 0.55, 1.0), Color(0.95, 0.35, 0.65), Color(1.0, 1.0, 0.75),
	Color(0.6, 0.95, 0.6), Color(0.55, 0.7, 0.85),
]


## The basic state from raw motion alone. The controller refines it with web, wall, zip and landing context.
static func from_motion(fly_on: bool, on_floor: bool, vy: float, moving: bool, run: bool) -> State:
	if fly_on:
		return State.FLY
	if not on_floor:
		return State.JUMP if vy > 0.0 else State.FALL
	if not moving:
		return State.IDLE
	return State.RUN if run else State.WALK

