extends SceneTree

const PvpScene: PackedScene = preload("res://scene/pvp_main.tscn")
const DYNAMIC_TIMEOUT_MS := 8000

var _pvp: Node2D
var _result_path := ""
var _done := false
var _success := false
var _travel: Dictionary = {}
var _saw_original_after_switch := false

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := {}
	for arg in OS.get_cmdline_user_args():
		var pair := String(arg).split("=", true, 1)
		if pair.size() == 2: args[pair[0].trim_prefix("--")] = pair[1]
	_result_path = String(args.get("result", ""))
	_pvp = PvpScene.instantiate()
	_pvp.listen_port = int(args.get("port", "0"))
	root.add_child(_pvp)
	current_scene = _pvp
	var hosting := String(args.get("role", "")) == "host"
	if args.get("map") == "dynamic_room_demo":
		if hosting:
			await _host_dynamic(String(args.get("ready", "")))
		else:
			await _client_dynamic()
	elif hosting:
		await _host(String(args.get("ready", "")))
	else:
		await _client()
	if is_instance_valid(_pvp._session): _pvp._session.stop()
	quit(0 if _success else 1)

func _host_dynamic(ready_path: String) -> void:
	_pvp._map_panel.select_map("dynamic_room_demo",
		FileAccess.get_sha256("res://maps/packages/dynamic_room_demo.pasmap"))
	await _pvp._on_host_pressed()
	if not is_instance_valid(_pvp._active_map):
		_write_result({"ok": false, "error": "host map mount failed"})
		return
	_pvp._map_room.set_local_ready(true)
	_write_json(ready_path, {"port": _pvp._session.get_port()})
	var deadline := Time.get_ticks_msec() + 12000
	while not _pvp._map_room.can_start() or _pvp._actors.size() != 2:
		if Time.get_ticks_msec() >= deadline:
			_write_result({"ok": false, "error": "players did not ready"})
			return
		await create_timer(0.05).timeout
	_pvp._on_start_pressed()
	var network: Node = _pvp._map_session_network
	var opening: Dictionary = network.get_snapshot()
	var authority: MatchAuthority = _pvp._bridge.get_authority()
	var host_id := String(_pvp._session.get_local_identity().player_id)
	var remote_id := ""
	for player_id in _pvp._actors:
		if player_id != host_id: remote_id = player_id
	var stars: Dictionary = authority.get_extraction_state().stars
	if opening.get("layout_id") != "a" or stars.size() != 1 or remote_id.is_empty():
		_write_result({"ok": false, "error": "expected layout A, one active star and a client"})
		return
	var first_room: Node2D = _pvp._active_map.get_node("Room01")
	var exit: Marker2D = first_room.get_node("Door_right")
	var star: Dictionary = stars.values()[0]
	var host_actor: CharacterBody2D = _pvp._actors[host_id]
	var client_actor: CharacterBody2D = _pvp._actors[remote_id]
	# Arrange the starting positions. All travel and pickups below use gameplay.
	host_actor.global_position = first_room.to_global(Vector2(-180, 64))
	host_actor.velocity = Vector2.ZERO
	var trips: Array[Dictionary] = []
	network.player_travelled.connect(func(player_id: String, room_id: String, position: Vector2) -> void:
		if player_id == remote_id:
			trips.append({"room": room_id, "x": position.x, "y": position.y}))
	_place_dynamic_client(network, remote_id, client_actor, exit)
	if not await _wait_until(func() -> bool: return trips.size() == 1):
		_write_result({"ok": false, "error": "host did not accept the layout A door request", "trips": trips})
		return
	var folder := _result_path.get_base_dir()
	if not await _wait_until(func() -> bool: return FileAccess.file_exists(folder.path_join("arrival-a.json"))):
		_write_result({"ok": false, "error": "client did not verify its layout A arrival", "trips": trips})
		return
	_place_dynamic_client(network, remote_id, client_actor, exit)
	host_actor.global_position = star.position
	host_actor.velocity = Vector2.ZERO
	if not await _wait_until(func() -> bool: return network.get_snapshot().get("layout_id") == "b"):
		_write_result({"ok": false, "error": "automatic star pickup did not switch the host to layout B"})
		return
	var latest: Dictionary = network.get_snapshot()
	if not await _wait_until(func() -> bool: return trips.size() == 2):
		_write_result({"ok": false, "error": "host did not accept the layout B door request", "trips": trips})
		return
	var ok: bool = opening.routes.r1_right == "room_02" and latest.routes.r1_right == "room_04" \
		and trips[0].room == "room_02" and trips[1].room == "room_04"
	_write_result({"ok": ok, "opening": opening.layout_id, "active": latest.layout_id,
		"routes": latest.routes, "trips": trips, "stars_picked": latest.stars_picked})
	await _wait_until(func() -> bool: return FileAccess.file_exists(folder.path_join("client.json")))

func _place_dynamic_client(network: Node, player_id: String, actor: CharacterBody2D,
		exit: Marker2D) -> void:
	network.set_player_room(player_id, "room_01")
	actor.global_position = exit.global_position
	actor.velocity = Vector2.ZERO

func _client_dynamic() -> void:
	_pvp._lobby.set_address("127.0.0.1")
	await _pvp._join_with_identity({})
	if not await _wait_until(func() -> bool: return is_instance_valid(_pvp._active_map) \
			and _pvp._map_room.set_local_ready(true)):
		_write_result({"ok": false, "error": "client could not load and ready the map"})
		return
	var trips: Array[Dictionary] = []
	_pvp._map_session_network.player_travelled.connect(func(_id: String, room_id: String, position: Vector2) -> void:
		trips.append({"room": room_id, "x": position.x, "y": position.y}))
	var exit: Marker2D = _pvp._active_map.get_node("Room01/Door_right")
	var room_ids := ["room_02", "room_04"]
	for i in range(room_ids.size()):
		var layout := "a" if i == 0 else "b"
		var destination: String = room_ids[i]
		var arrival: Marker2D = _pvp._active_map.get_node("%s/Door_left" % destination.to_pascal_case())
		if not await _wait_until(func() -> bool: return _can_enter_dynamic_door(layout, exit)):
			_write_result({"ok": false, "error": "client never reached the exit in layout " + layout, "trips": trips})
			return
		_press_door_key()
		if not await _wait_until(func() -> bool: return trips.size() == i + 1 \
				and _pvp._visible_room_id == destination and not _pvp._room_fade.visible):
			_write_result({"ok": false, "error": "client did not finish transitioning to " + destination, "trips": trips})
			return
		var position := Vector2(trips[i].x, trips[i].y)
		if trips[i].room != destination or position.distance_to(arrival.global_position) > 24.0:
			_write_result({"ok": false, "error": "client landed at the wrong entrance", "trips": trips})
			return
		if i == 0: _write_json(_result_path.get_base_dir().path_join("arrival-a.json"), trips[i])
	var latest: Dictionary = _pvp._map_session_network.get_snapshot()
	_write_result({"ok": _pvp._active_map.get_rooms().size() == 4, "active": latest.layout_id,
		"routes": latest.routes, "trips": trips, "stars_picked": latest.stars_picked})

func _can_enter_dynamic_door(layout: String, exit: Marker2D) -> bool:
	var local_id := String(_pvp._session.get_local_identity().get("player_id", ""))
	var actor: Node2D = _pvp._actors.get(local_id)
	return _pvp._bridge.has_baseline() and is_instance_valid(actor) \
		and _pvp._map_session_network.get_snapshot().get("layout_id") == layout \
		and _pvp._visible_room_id == "room_01" \
		and actor.global_position.distance_to(exit.global_position) < 35.0

func _press_door_key() -> void:
	var event := InputEventKey.new()
	event.keycode = KEY_F
	event.pressed = true
	Input.parse_input_event(event)
	var release := event.duplicate() as InputEventKey
	release.pressed = false
	Input.parse_input_event(release)

func _wait_until(predicate: Callable) -> bool:
	var deadline := Time.get_ticks_msec() + DYNAMIC_TIMEOUT_MS
	while Time.get_ticks_msec() < deadline:
		if predicate.call(): return true
		await create_timer(0.025).timeout
	return false

func _host(ready_path: String) -> void:
	_pvp._map_panel.select_map("demo_map",
		FileAccess.get_sha256("res://maps/packages/demo_map.pasmap"))
	await _pvp._on_host_pressed()
	if not is_instance_valid(_pvp._active_map):
		_write_result({"ok": false, "error": "host map mount failed"})
		return
	for node in _pvp._active_map.find_children("*", "Marker2D", true, false):
		if node.has_method("get_door_id") and String(node.get_parent().room_id) == "room_01":
			node.destination_room_ids = PackedStringArray(["room_02"])
	_pvp._map_room.set_local_ready(true)
	_pvp._map_session_network.player_travelled.connect(func(player_id: String,
			room_id: String, position: Vector2) -> void:
		_travel = {"player_id": player_id, "room_id": room_id,
			"position": position})
	_write_json(ready_path, {"port": _pvp._session.get_port(),
		"sha256": _pvp._map_room.get_state().sha256})
	var deadline := Time.get_ticks_msec() + 25000
	var switched := false
	while Time.get_ticks_msec() < deadline and not _done:
		if _pvp._map_room.can_start() and _pvp._actors.size() == 2:
			if not switched:
				_pvp._map_panel.map_selected.emit("", "")
				if is_instance_valid(_pvp._active_map) or _pvp._map_room.can_start():
					_write_result({"ok": false, "error": "original map switch failed"})
					break
				await create_timer(0.15).timeout
				_pvp._map_panel.map_selected.emit("demo_map",
					FileAccess.get_sha256("res://maps/packages/demo_map.pasmap"))
				if not is_instance_valid(_pvp._active_map):
					_write_result({"ok": false, "error": "reselected map not mounted"})
					break
				for node in _pvp._active_map.find_children("*", "Marker2D", true, false):
					if node.has_method("get_door_id") and String(node.get_parent().room_id) == "room_01":
						node.destination_room_ids = PackedStringArray(["room_02"])
				_pvp._map_room.set_local_ready(true)
				switched = true
				continue
			_pvp._on_start_pressed()
			var match_state: Dictionary = _pvp._bridge.get_match_state()
			var player_id := String(_pvp._session.get_local_identity().player_id)
			var star: Dictionary = _pvp._bridge.get_authority().get_extraction_state().stars.star_01
			_pvp._actors[player_id].global_position = star.position
			var picked: bool = _pvp._bridge.get_authority().submit_command(
				StringName(player_id), {"type": "star_pickup", "star_id": "star_01",
				"expected_revision": star.revision})
			_pvp._map_session_network.poll_star_events()
			var door: Marker2D
			for node in _pvp._active_map.find_children("*", "Marker2D", true, false):
				if node.has_method("get_door_id") and String(node.get_parent().room_id) == "room_01":
					door = node
					break
			if door == null or not picked:
				_write_result({"ok": false, "error": "cannot prepare door request"})
				break
			for id in _pvp._actors:
				if id != player_id:
					_pvp._map_session_network.set_player_room(String(id), "room_01")
					_pvp._actors[id].global_position = door.global_position
			var travel_deadline := Time.get_ticks_msec() + 10000
			while _travel.is_empty() and Time.get_ticks_msec() < travel_deadline:
				await create_timer(0.05).timeout
			# Compare platform positions after the client records its own result.
			var client_path := _result_path.get_base_dir().path_join("client.json")
			var client_deadline := Time.get_ticks_msec() + 5000
			while not FileAccess.file_exists(client_path) and Time.get_ticks_msec() < client_deadline:
				await create_timer(0.05).timeout
			var platform: PASMovingPlatform = _pvp._active_map.get_node("Room02/MovingPlatform")
			_write_result({"ok": switched and int(_pvp._map_room.get_state().map_revision) == 3 \
				and String(match_state.get("phase", "")) == "running" \
					and not _travel.is_empty(), "map_id": String(_pvp._active_map.map_id),
				"players": _pvp._actors.size(), "phase": match_state.get("phase", ""),
				"map_revision": _pvp._map_room.get_state().map_revision,
				"route_revision": _pvp._map_session_network.get_snapshot().revision,
				"platform_x": platform.position.x, "platform_speed": platform.speed,
				"platform_tick": _pvp._bridge.get_authority().get_tick(),
				"travel_room": _travel.get("room_id", "")})
			break
		await create_timer(0.05).timeout
	if not _done: _write_result({"ok": false, "error": "host start timeout"})
	await create_timer(1.0).timeout

func _client() -> void:
	_pvp._lobby.set_address("127.0.0.1")
	await _pvp._join_with_identity({})
	_pvp._map_room.state_changed.connect(func(snapshot: Dictionary) -> void:
		if int(snapshot.get("map_revision", 0)) > 0 \
				and String(snapshot.get("map_id", "")).is_empty():
			_saw_original_after_switch = true)
	_pvp._map_session_network.player_travelled.connect(func(player_id: String,
			room_id: String, position: Vector2) -> void:
		_travel = {"player_id": player_id, "room_id": room_id,
			"position": position})
	var ready_revision := 0
	var door_requested := false
	var deadline := Time.get_ticks_msec() + 25000
	while Time.get_ticks_msec() < deadline and not _done:
		var map_revision := int(_pvp._map_room.get_state().get("map_revision", 0))
		if is_instance_valid(_pvp._active_map) and map_revision > ready_revision:
			if _pvp._map_room.set_local_ready(true): ready_revision = map_revision
		var state: Dictionary = _pvp._bridge.get_match_state()
		if ready_revision == 3 and _saw_original_after_switch \
				and _pvp._bridge.has_baseline() \
				and _pvp._map_session_network.get_platform_update_count() > 0 \
				and String(state.get("phase", "")) == "running" \
				and int(_pvp._map_session_network.get_snapshot().get("revision", 0)) >= 2 \
				and _pvp._active_map.get_node("Room01/BridgeReveal").visible:
			if not door_requested:
				var door: Marker2D
				for node in _pvp._active_map.find_children("*", "Marker2D", true, false):
					if node.has_method("get_door_id") and String(node.get_parent().room_id) == "room_01":
						door = node
						break
				if door != null:
					var id := String(_pvp._session.get_local_identity().player_id)
					_pvp._actors[id].global_position = door.global_position
					door_requested = _pvp._map_session_network.request_nearby_door(
						id, door.global_position)
			if not door_requested or _travel.is_empty():
				await create_timer(0.05).timeout
				continue
			await create_timer(0.35).timeout
			var local_id := String(_pvp._session.get_local_identity().player_id)
			var room_display_ok: bool = _pvp._visible_room_id == "room_02" \
				and _pvp._active_map.get_node("Room02").visible \
				and not _pvp._active_map.get_node("Room01").visible
			for actor_id in _pvp._actors:
				if actor_id != local_id and _pvp._map_session_network.get_player_room(
						actor_id) != "room_02" and _pvp._actors[actor_id].visible:
					room_display_ok = false
			var platform: PASMovingPlatform = _pvp._active_map.get_node("Room02/MovingPlatform")
			_write_result({"ok": room_display_ok, "map_id": String(_pvp._active_map.map_id),
				"sha256": _pvp._map_room.get_state().sha256,
				"map_revision": map_revision,
				"saw_original": _saw_original_after_switch,
				"platform_updates": _pvp._map_session_network.get_platform_update_count(),
				"platform_x": platform._network_target.x,
				"platform_tick": _pvp._map_session_network._last_platform_received_tick,
				"actors": _pvp._actors.size(), "baseline": true,
				"phase": state.phase,
				"route_revision": _pvp._map_session_network.get_snapshot().revision,
				"travel_room": _travel.room_id,
				"room_display_ok": room_display_ok,
				"visible_room": _pvp._visible_room_id,
				"room01_visible": _pvp._active_map.get_node("Room01").visible,
				"room02_visible": _pvp._active_map.get_node("Room02").visible})
			break
		await create_timer(0.05).timeout
	if not _done:
		_write_result({"ok": false, "error": "client running timeout",
			"map_loaded": is_instance_valid(_pvp._active_map),
			"baseline": _pvp._bridge.has_baseline(),
			"ready_revision": ready_revision,
			"saw_original": _saw_original_after_switch,
			"platform_updates": _pvp._map_session_network.get_platform_update_count(),
			"route_revision": _pvp._map_session_network.get_snapshot().get("revision", 0),
			"door_requested": door_requested,
			"travel": _travel,
			"phase": _pvp._bridge.get_match_state().get("phase", ""),
			"room": _pvp._map_room.get_state()})

func _write_result(data: Dictionary) -> void:
	if _done: return
	_done = true
	_success = bool(data.get("ok", false))
	_write_json(_result_path, data)

func _write_json(path: String, data: Dictionary) -> void:
	var temporary := path + ".tmp"
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null: return
	file.store_string(JSON.stringify(data))
	file.close()
	DirAccess.rename_absolute(temporary, path)
