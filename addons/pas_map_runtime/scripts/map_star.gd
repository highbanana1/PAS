@tool
extends Node2D

@export var star_id: String = "star_01"

func _draw() -> void:
	var points := PackedVector2Array([
		Vector2(0, -12), Vector2(5, -5), Vector2(12, 0), Vector2(5, 5),
		Vector2(0, 12), Vector2(-5, 5), Vector2(-12, 0), Vector2(-5, -5)])
	draw_colored_polygon(points, Color(1.0, 0.78, 0.12))
