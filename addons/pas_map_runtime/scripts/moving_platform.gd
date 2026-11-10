@tool
extends AnimatableBody2D
class_name PASMovingPlatform

## End offset is relative to the authored position. Physics runs only during
## play so the Inspector and 2D view keep the platform at its start point.
@export var end_offset: Vector2 = Vector2(128, 0)
@export_range(1.0, 1000.0, 1.0) var speed: float = 48.0
@export_range(0.0, 10.0, 0.1) var pause_seconds: float = 0.0

var _origin: Vector2
var _toward_end := true
var _pause_left := 0.0
var _network_target: Vector2
var _network_received := false

func _ready() -> void:
	_origin = position

func _physics_process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	if multiplayer.has_multiplayer_peer() and not multiplayer.is_server():
		if _network_received:
			position = position.move_toward(_network_target, speed * delta * 2.0)
		return
	if _pause_left > 0.0:
		_pause_left -= delta
		return
	var destination := _origin + end_offset if _toward_end else _origin
	position = position.move_toward(destination, speed * delta)
	if position.distance_to(destination) <= 0.01:
		_toward_end = not _toward_end
		_pause_left = pause_seconds

func apply_network_target(target: Vector2) -> void:
	if not _network_received:
		position = target
		_network_received = true
	_network_target = target
