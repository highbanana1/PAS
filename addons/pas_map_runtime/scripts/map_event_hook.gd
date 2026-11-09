extends Node
class_name PASMapEventHook

## Extend this script in a trusted local map script and override _on_map_event.
## Network play must invoke dispatch only after host validation/opt-in.
@export_enum("match_start", "star_pickup", "room_enter") var trigger: String = "star_pickup"
@export var run_on_host: bool = true
@export var run_on_client: bool = false

func dispatch(event_name: String, context: Dictionary, is_host: bool) -> void:
	if event_name != trigger:
		return
	if (is_host and not run_on_host) or (not is_host and not run_on_client):
		return
	_on_map_event(context)

func _on_map_event(_context: Dictionary) -> void:
	pass
