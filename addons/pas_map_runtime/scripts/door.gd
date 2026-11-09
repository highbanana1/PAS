@tool
extends Marker2D

@export var door_id: String = "door_01"
@export var destination_room_ids: PackedStringArray = PackedStringArray()

func get_door_id() -> String:
	return door_id

func _draw() -> void:
	draw_rect(Rect2(-10, -20, 20, 40), Color(0.2, 0.85, 1.0), false, 2.0)
	draw_circle(Vector2.ZERO, 3.0, Color(0.2, 0.85, 1.0))
