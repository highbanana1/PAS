extends SceneTree

## Start the real PvP scene with an editor-exported package selected in the
## visible map chooser, then verify mounting, spawns, readiness, and start.
const Scene: PackedScene = preload("res://scene/pvp_main.tscn")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var pvp := Scene.instantiate()
	pvp.listen_port = 0
	root.add_child(pvp)
	current_scene = pvp
	pvp._map_panel._choice.select(1)
	var selected: Dictionary = pvp._map_panel.get_selection()
	var failures := 0
	if String(selected.get("map_id", "")) != "demo_map": failures += 1
	await pvp._on_host_pressed()
	if not is_instance_valid(pvp._active_map): failures += 1
	if pvp._actors.size() != 1: failures += 1
	if pvp.get_node("TileMapLayer").collision_enabled: failures += 1
	var state: Dictionary = pvp._map_room.get_state()
	if String(state.get("sha256", "")) != String(selected.get("sha256", "")):
		failures += 1
	if not bool(state.get("peers", {}).get(1, {}).get("loaded", false)):
		failures += 1
	if not pvp._map_room.set_local_ready(true): failures += 1
	if not pvp._map_room.can_start(): failures += 1
	pvp._on_start_pressed()
	if String(pvp._map_room.get_state().get("phase", "")) != "RUNNING":
		failures += 1
	if String(pvp._bridge.get_match_state().get("phase", "")) != "running":
		failures += 1
	print("PVP_IMPORTED_MAP_HOST_RESULT: ", failures, " failures")
	quit(0 if failures == 0 else 1)
