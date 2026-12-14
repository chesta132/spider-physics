@tool
extends Control
## A pixel-style level meter: a row of square-edged segments that light up from the left.

@export_range(0.0, 1.0, 0.01) var value := 0.0:
	set(new_value):
		value = clampf(new_value, 0.0, 1.0)
		queue_redraw()
@export var segments := 12:
	set(new_segments):
		segments = maxi(new_segments, 1)
		queue_redraw()
@export var gap := 3.0
@export var ink := Color(0.13, 0.2, 0.1)


func _draw() -> void:
	var seg_width := floorf((size.x - gap * (segments - 1)) / segments)
	var lit := roundi(value * segments)
	for i in segments:
		var color := ink if i < lit else Color(ink, 0.15)
		draw_rect(Rect2(i * (seg_width + gap), 0.0, seg_width, size.y), color)
