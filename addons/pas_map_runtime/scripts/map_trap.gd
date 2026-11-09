@tool
extends Area2D
class_name PASMapTrap

## A map hazard preset. Only the host applies damage in network play; the
## gameplay actor decides cell-break invulnerability and nonlethal bounce.
@export_range(0, 999, 1) var damage: int = 15
@export var bounce_velocity: Vector2 = Vector2(0, -280)
@export var affect_players: bool = true
@export var affect_enemies: bool = true

func _ready() -> void:
	if not Engine.is_editor_hint():
		body_entered.connect(_on_body_entered)

func _on_body_entered(body: Node2D) -> void:
	if multiplayer.has_multiplayer_peer() and not multiplayer.is_server():
		return
	var eligible := (affect_players and body.is_in_group("player")) or \
		(affect_enemies and body.is_in_group("enemy"))
	if eligible and body.has_method("receive_map_hazard"):
		body.receive_map_hazard(damage, bounce_velocity)
