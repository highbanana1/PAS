extends SceneTree

const PvpScene: PackedScene = preload("res://scene/pvp_main.tscn")

var _pvp: Node2D
var _folder := ""

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	_folder = args[1]
	_pvp = PvpScene.instantiate()
	_pvp.listen_port = 0 if args[0] == "host" else int(_read("ready.json").get("port", 0))
	root.add_child(_pvp)
	current_scene = _pvp
	if args[0] == "host": await _host()
	else: await _client()
	if is_instance_valid(_pvp._session): _pvp._session.stop()
	quit()

func _host() -> void:
	_pvp._map_panel._choice.select(1)
	await _pvp._on_host_pressed()
	if not is_instance_valid(_pvp._active_map):
		_write("host_result.json", {"ok": false, "error": "map not mounted"})
		return
	_pvp._map_room.set_local_ready(true)
	_pvp._on_start_pressed()
	var match_state: Dictionary = _pvp._bridge.get_match_state()
	var star: Dictionary = _pvp._bridge.get_authority().get_extraction_state().stars.star_01
	var player_id := String(_pvp._session.get_local_identity().player_id)
	_pvp._actors[player_id].global_position = star.position
	var picked: bool = _pvp._bridge.get_authority().submit_command(StringName(player_id),
		{"type": "star_pickup", "star_id": "star_01", "expected_revision": star.revision})
	_pvp._map_session_network.poll_star_events()
	_write("ready.json", {"port": _pvp._session.get_port(),
		"sha256": String(_pvp._map_room.get_state().sha256),
		"route_revision": int(_pvp._map_session_network.get_snapshot().revision),
		"phase": String(match_state.get("phase", "")), "picked": picked})
	var done := await _wait_until(func() -> bool:
		return not _read("client.json").is_empty(), 55000)
	_write("host_result.json", {"ok": done and _pvp._actors.size() == 2,
		"actors": _pvp._actors.size(), "phase": _pvp._bridge.get_match_state().phase})
	await create_timer(0.5).timeout

func _client() -> void:
	_pvp._lobby.set_address("127.0.0.1")
	await _pvp._join_with_identity({})
	var loaded := await _wait_until(func() -> bool:
		return is_instance_valid(_pvp._active_map) and _pvp._bridge.has_baseline() \
			and _pvp._actors.size() == 2 \
			and int(_pvp._map_session_network.get_snapshot().get("revision", 0)) >= 2,
		25000)
	var original_id := String(_pvp._session.get_local_identity().get("player_id", ""))
	var had_saved_identity: bool = not _pvp._saved_identity.is_empty()
	if loaded:
		_pvp._session.stop()
		await create_timer(0.2).timeout
		await _pvp._on_reconnect_pressed()
	var active_after_request: bool = is_instance_valid(_pvp._session) and _pvp._session.is_active()
	var reconnected := loaded and await _wait_until(func() -> bool:
		return is_instance_valid(_pvp._active_map) and _pvp._bridge.has_baseline() \
			and _pvp._actors.size() == 2 \
			and String(_pvp._session.get_local_identity().get("player_id", "")) == original_id \
			and int(_pvp._map_session_network.get_snapshot().get("revision", 0)) >= 2,
		25000)
	_write("client.json", {"ok": loaded and reconnected, "initial_loaded": loaded,
		"saved_identity": had_saved_identity, "active_after_request": active_after_request,
		"reconnected": reconnected,
		"same_id": not original_id.is_empty() and String(_pvp._session.get_local_identity().get("player_id", "")) == original_id,
		"map_id": String(_pvp._active_map.map_id) if is_instance_valid(_pvp._active_map) else "",
		"sha256": String(_pvp._map_room.get_state().get("sha256", "")),
		"actors": _pvp._actors.size(), "baseline": _pvp._bridge.has_baseline(),
		"route_revision": int(_pvp._map_session_network.get_snapshot().get("revision", 0)),
		"variant_visible": _pvp._active_map.get_node("Room01/BridgeReveal").visible if is_instance_valid(_pvp._active_map) else false})
	await _wait_until(func() -> bool: return not _read("host_result.json").is_empty(), 10000)

func _wait_until(predicate: Callable, timeout_ms: int) -> bool:
	var deadline := Time.get_ticks_msec() + timeout_ms
	while Time.get_ticks_msec() < deadline:
		if predicate.call(): return true
		await create_timer(0.05).timeout
	return bool(predicate.call())

func _read(name: String) -> Dictionary:
	var path := _folder.path_join(name)
	if not FileAccess.file_exists(path): return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}

func _write(name: String, data: Dictionary) -> void:
	var path := _folder.path_join(name)
	var file := FileAccess.open(path + ".tmp", FileAccess.WRITE)
	file.store_string(JSON.stringify(data))
	file.close()
	DirAccess.rename_absolute(path + ".tmp", path)
