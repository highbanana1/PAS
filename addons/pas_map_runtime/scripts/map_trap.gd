@tool
extends Area2D
class_name PASMapTrap
const HazardHit = preload("res://addons/pas_map_runtime/scripts/map_hazard_hit.gd")

## A map hazard preset. Only the host applies damage in network play; the
## gameplay actor decides cell-break invulnerability and nonlethal bounce.
@export_range(0, 999, 1) var damage: int = 15
@export var bounce_velocity: Vector2 = Vector2(0, -280)
@export var affect_players: bool = true
@export var affect_enemies: bool = true
var enabled := true

func _ready() -> void:
	if not Engine.is_editor_hint():
		body_entered.connect(_on_body_entered)

func _on_body_entered(body: Node2D) -> void:
	if not enabled or multiplayer.has_multiplayer_peer() and not multiplayer.is_server():
		return
	var eligible := (affect_players and body.is_in_group("player")) or \
		(affect_enemies and body.is_in_group("enemy"))
	if eligible:
		# A killed enemy can spawn loot. Defer it out of the physics query flush.
		call_deferred("_apply_hazard", body)

func _apply_hazard(body: Node2D) -> void:
	if not enabled or not is_instance_valid(body):
		return
	HazardHit.apply_to(body, damage, bounce_velocity, global_position)
