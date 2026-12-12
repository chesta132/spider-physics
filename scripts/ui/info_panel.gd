extends ColorRect
## Modal info panel for the help and credits screens: a dimmed overlay with a bevelled popup holding
## a heading, an optional hint, one InfoRow per entry and a close button. Layout and looks are in
## info_panel.tscn; this script only fills it in.

signal close_requested

const InfoRow := preload("res://scenes/info_row.tscn")


## `rows_data` entries are [key, action] or [key, action, url].
func show_content(heading_text: String, hint_text: String, rows_data: Array, close_text := "CLOSE  (ESC)") -> void:
	%Heading.text = heading_text
	%Hint.text = hint_text
	%Hint.visible = not hint_text.is_empty()
	%Close.text = close_text
	for row in rows_data:
		var line = InfoRow.instantiate()
		%Rows.add_child(line)
		line.setup(row)


func _on_close_pressed() -> void:
	close_requested.emit()
