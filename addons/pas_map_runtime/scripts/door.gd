@tool
extends Marker2D

@export var door_id: String = "door_01"
@export var destination_room_ids: PackedStringArray = PackedStringArray()
@export_enum("按键进入", "触碰进入") var activation_mode: int = 0
var show_editor_gizmo := false

func get_door_id() -> String:
	return door_id

func _draw() -> void:
	if not Engine.is_editor_hint() and not show_editor_gizmo: return
	var color := Color("49d9ff") if activation_mode == 0 else Color("ffad47")
	draw_rect(Rect2(-10, -20, 20, 40), color, false, 2.0)
	if activation_mode == 0:
		draw_rect(Rect2(-4, -4, 8, 8), color)
	else:
		draw_line(Vector2(-6, -6), Vector2(2, 0), color, 2.0)
		draw_line(Vector2(-6, 6), Vector2(2, 0), color, 2.0)
		draw_line(Vector2(2, 0), Vector2(7, 0), color, 2.0)
