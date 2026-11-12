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
	pvp._map_panel.select_map("demo_map",
		FileAccess.get_sha256("res://maps/packages/demo_map.pasmap"))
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
	var first_revision := int(state.map_revision)
	var old_map: Node2D = pvp._active_map
	pvp._map_panel._choice.select(0)
	pvp._map_panel.map_selected.emit("", "")
	state = pvp._map_room.get_state()
	if is_instance_valid(pvp._active_map) or not pvp.get_node("TileMapLayer").collision_enabled \
			or old_map.is_inside_tree() or int(state.map_revision) <= first_revision \
			or pvp._map_room.can_start():
		failures += 1
	if not pvp._bridge.get_extraction_state().get("points", {}).is_empty():
		failures += 1
	pvp._map_panel.select_map("demo_map",
		FileAccess.get_sha256("res://maps/packages/demo_map.pasmap"))
	pvp._map_panel.map_selected.emit(String(selected.map_id), String(selected.sha256))
	state = pvp._map_room.get_state()
	if not is_instance_valid(pvp._active_map) \
			or pvp.get_node("TileMapLayer").collision_enabled \
			or int(state.map_revision) <= first_revision + 1 \
			or pvp._map_room.can_start() \
			or pvp._map_room._state.peer_ready(1, first_revision, true):
		failures += 1
	if not pvp._map_room.set_local_ready(true) or not pvp._map_room.can_start():
		failures += 1
	for node in pvp._active_map.find_children("*", "Marker2D", true, false):
		if node.has_method("get_door_id") and String(node.get_parent().room_id) == "room_01":
			node.destination_room_ids = PackedStringArray(["room_02"])
	pvp._on_start_pressed()
	if String(pvp._map_room.get_state().get("phase", "")) != "RUNNING":
		failures += 1
	if String(pvp._bridge.get_match_state().get("phase", "")) != "running":
		failures += 1
	var routes: Dictionary = pvp._map_session_network.get_snapshot()
	if int(routes.get("revision", 0)) != 1 or routes.get("routes", {}).size() != 2:
		failures += 1
	var player_id := String(pvp._session.get_local_identity().player_id)
	var actor: CharacterBody2D = pvp._actors[player_id]
	var star: Dictionary = pvp._bridge.get_authority().get_extraction_state().stars.star_01
	actor.global_position = star.position
	var accepted: bool = pvp._bridge.get_authority().submit_command(
		StringName(player_id), {"type": "star_pickup", "star_id": "star_01",
		"expected_revision": star.revision})
	pvp._map_session_network.poll_star_events()
	if not accepted \
			or int(pvp._map_session_network.get_snapshot().get("revision", 0)) != 2 \
			or not pvp._active_map.get_node("Room01/BridgeReveal").visible:
		failures += 1
	var door: Marker2D
	for node in pvp._active_map.find_children("*", "Marker2D", true, false):
		if node.has_method("get_door_id") and String(node.get_parent().room_id) == "room_01":
			door = node
			break
	if door == null:
		failures += 1
	else:
		actor.global_position = door.global_position
		pvp._map_session_network.set_player_room(player_id, "room_01")
		var landing: Dictionary = preload("res://addons/pas_map_runtime/scripts/safe_floor.gd").find_position(
			pvp._active_map.get_node("Room02"), door.global_position)
		if not pvp._map_session_network.request_nearby_door(player_id, actor.global_position) \
				or actor.global_position.distance_to(door.global_position) < 40.0 \
				or landing.is_empty() or actor.global_position != landing.position \
				or pvp._bridge.get_authority().get_snapshot(StringName(player_id)).position != actor.global_position:
			failures += 1
		actor.global_position = door.global_position
		pvp._map_session_network.set_player_room(player_id, "room_01")
		door.activation_mode = 1
		if pvp._map_session_network.request_nearby_door(player_id, actor.global_position):
			failures += 1
		pvp._map_session_network.poll_touch_doors()
		if pvp._map_session_network.get_player_room(player_id) != "room_02" \
				or actor.global_position != landing.position:
			failures += 1
	print("PVP_IMPORTED_MAP_HOST_RESULT: ", failures, " failures")
	quit(0 if failures == 0 else 1)
