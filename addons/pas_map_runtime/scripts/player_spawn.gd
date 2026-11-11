@tool
extends Marker2D
class_name PASPlayerSpawn

## A numbered candidate position. The match chooses 16 positions per round.
@export_range(1, 256, 1) var seat: int = 1:
	set(value):
		seat = value
		queue_redraw()

func _draw() -> void:
	draw_circle(Vector2.ZERO, 7, Color(0.19, 0.9, 0.55, 0.8))
	draw_line(Vector2(-10, 0), Vector2(10, 0), Color.BLACK, 2)
	draw_line(Vector2(0, -10), Vector2(0, 10), Color.BLACK, 2)
