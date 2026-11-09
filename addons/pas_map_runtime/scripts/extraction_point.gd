@tool
extends Area2D
class_name PASExtractionPoint

## Map-authored extraction point. MatchAuthority owns the countdown and result.
@export var point_id: String = "point_01"
@export_range(1.0, 512.0, 1.0, "suffix:px") var extraction_radius: float = 48.0:
	set(value):
		extraction_radius = value
		queue_redraw()

func _draw() -> void:
	draw_arc(Vector2.ZERO, extraction_radius, 0, TAU, 48, Color(0.2, 0.85, 1), 2)
	draw_rect(Rect2(-14, -6, 28, 12), Color(0.2, 0.85, 1, 0.65))
