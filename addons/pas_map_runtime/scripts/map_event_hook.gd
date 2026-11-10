extends Node
class_name PASMapEventHook

## Extend this script in a trusted local map script and override _on_map_event.
## Network play must invoke dispatch only after host validation/opt-in.
@export_enum("match_start", "star_pickup", "room_enter") var trigger: String = "star_pickup"
@export var run_on_host: bool = true
@export var run_on_client: bool = false
@export var script_id: String = "hook_01"
@export_multiline var script_source: String = "extends PASMapEventHook\n\nfunc _on_map_event(context: Dictionary) -> void:\n\tprint(\"Map event: \", context)\n"

func activate_script() -> bool:
	var compiled := GDScript.new()
	compiled.source_code = script_source
	if compiled.reload() != OK: return false
	var settings := [trigger, run_on_host, run_on_client, script_id, script_source]
	set_script(compiled)
	set("trigger", settings[0])
	set("run_on_host", settings[1])
	set("run_on_client", settings[2])
	set("script_id", settings[3])
	set("script_source", settings[4])
	return true

func dispatch(event_name: String, context: Dictionary, is_host: bool) -> void:
	if event_name != trigger:
		return
	if (is_host and not run_on_host) or (not is_host and not run_on_client):
		return
	_on_map_event(context)

func _on_map_event(_context: Dictionary) -> void:
	pass
