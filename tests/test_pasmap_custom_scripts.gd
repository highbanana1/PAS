extends SceneTree

const Package = preload("res://addons/pas_map_runtime/map_package.gd")
const Session = preload("res://addons/pas_map_runtime/scripts/map_session.gd")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(
		"res://maps/packages/demo_map.pasmap"))
	data.script_files = [{"id": "test_hook", "source":
		"extends PASMapEventHook\nfunc _on_map_event(context: Dictionary) -> void:\n\tset_meta(\"seen\", context.stars_picked)\n"}]
	data.rooms[0].hooks = [{"name": "CustomHook", "script_id": "test_hook",
		"trigger": "star_pickup", "host": true, "client": true}]
	var host_built: Dictionary = Package.instantiate_data(data)
	var client_built: Dictionary = Package.instantiate_data(data)
	var disabled_built: Dictionary = Package.instantiate_data(data)
	if not host_built.get("ok", false) or not client_built.get("ok", false) \
			or not disabled_built.get("ok", false):
		push_error("Script package could not be loaded")
		quit(1)
		return
	var host_map: Node2D = host_built.map
	var client_map: Node2D = client_built.map
	var disabled_map: Node2D = disabled_built.map
	root.add_child(host_map)
	root.add_child(client_map)
	root.add_child(disabled_map)
	var host = Session.new()
	var client = Session.new()
	var disabled = Session.new()
	host.set_scripts_enabled(true)
	client.set_scripts_enabled(true)
	var ok: bool = host.configure(host_map, 20, true) \
		and client.configure(client_map, 0, false) \
		and disabled.configure(disabled_map, 0, false) \
		and host.start_match() and host.star_picked("star_01")
	var snapshot: Dictionary = host.get_snapshot()
	ok = ok and client.apply_snapshot(snapshot) and disabled.apply_snapshot(snapshot)
	ok = ok and int(host_map.get_node("Room01/CustomHook").get_meta("seen", -1)) == 1
	# A late join receives state, but does not replay the earlier pickup event.
	ok = ok and not client_map.get_node("Room01/CustomHook").has_meta("seen")
	ok = ok and not disabled_map.get_node("Room01/CustomHook").has_meta("seen")
	ok = ok and host.star_picked("star_02")
	snapshot = host.get_snapshot()
	ok = ok and client.apply_snapshot(snapshot) and disabled.apply_snapshot(snapshot)
	ok = ok and int(client_map.get_node("Room01/CustomHook").get_meta("seen", -1)) == 2
	ok = ok and not disabled_map.get_node("Room01/CustomHook").has_meta("seen")
	host_map.free()
	client_map.free()
	disabled_map.free()
	print("PASMAP_CUSTOM_SCRIPTS_RESULT: ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)
