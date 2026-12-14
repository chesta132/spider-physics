@tool
extends Control
## Static over the radio's LCD: random ink cells, more of them the weaker the signal. Cosmetic only.

const REFRESH := 0.06  # s between new patterns

@export_range(0.0, 1.0, 0.01) var noise := 0.0:
	set(new_noise):
		noise = clampf(new_noise, 0.0, 1.0)
		queue_redraw()
@export var cell := 6
@export var ink := Color(0.13, 0.2, 0.1)

var _since_refresh := 0.0


func _process(delta: float) -> void:
	if Engine.is_editor_hint() or noise <= 0.0:
		return
	_since_refresh += delta
	if _since_refresh >= REFRESH:
		_since_refresh = 0.0
		queue_redraw()


func _draw() -> void:
	if noise <= 0.0:
		return
	var columns := ceili(size.x / cell)
	var rows := ceili(size.y / cell)
	for y in rows:
		for x in columns:
			if randf() < noise * 0.35:
				draw_rect(Rect2(x * cell, y * cell, cell, cell), Color(ink, randf_range(0.15, 0.5)))
