@tool
extends Node2D
class_name PASMapVariant

## Put replacement TileMapLayers and scene objects under this node. In the
## editor they stay visible for authoring; during play they can be switched.
@export var variant_id: String = "variant_01"
@export var starts_active: bool = false

func _ready() -> void:
	if not Engine.is_editor_hint():
		set_active(starts_active)

func set_active(active: bool) -> void:
	visible = active
	process_mode = Node.PROCESS_MODE_INHERIT if active else Node.PROCESS_MODE_DISABLED
	for node in find_children("*", "CollisionObject2D", true, false):
		if not node.has_meta("initial_collision_layer"):
			node.set_meta("initial_collision_layer", node.collision_layer)
			node.set_meta("initial_collision_mask", node.collision_mask)
		node.collision_layer = int(node.get_meta("initial_collision_layer")) if active else 0
		node.collision_mask = int(node.get_meta("initial_collision_mask")) if active else 0
	for node in find_children("*", "TileMapLayer", true, false):
		node.enabled = active
