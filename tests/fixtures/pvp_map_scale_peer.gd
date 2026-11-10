extends SceneTree

const PvpScene: PackedScene = preload("res://scene/pvp_main.tscn")

var _pvp: Node2D
var _folder := ""
var _index := 0

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 2: quit(2); return
	_folder = args[1]
	_index = int(args[2]) if args.size() > 2 else 0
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
		_write("host_result.json", {"ok": false, "error": "map did not mount"})
		return
	_pvp._map_room.set_local_ready(true)
	_write("ready.json", {"port": _pvp._session.get_port(),
		"sha256": String(_pvp._map_room.get_state().sha256)})
	var ready := await _wait_until(func() -> bool:
		return _pvp._session.get_player_count() == 16 and _pvp._actors.size() == 16 \
			and _pvp._map_room.can_start(), 40000)
	if not ready:
		_write("host_result.json", {"ok": false, "error": "sixteen players not ready",
			"players": _pvp._session.get_player_count(),
			"actors": _pvp._actors.size(), "room": _pvp._map_room.get_state()})
		return
	_pvp._on_start_pressed()
	var state: Dictionary = _pvp._bridge.get_match_state()
	_write("host_started.json", {"ok": String(state.get("phase", "")) == "running",
		"actors": _pvp._actors.size(), "players": _pvp._session.get_player_count(),
		"map_id": String(_pvp._active_map.map_id),
		"map_revision": int(_pvp._map_room.get_state().map_revision),
		"route_revision": int(_pvp._map_session_network.get_snapshot().revision),
		"star_count": _pvp._bridge.get_authority().get_extraction_state().stars.size()})
	var all_done := await _wait_until(func() -> bool:
		for number in range(1, 16):
			if _read("client_%02d.json" % number).is_empty(): return false
		return true, 25000)
	_write("host_result.json", {"ok": all_done and _pvp._session.get_player_count() == 16,
		"players": _pvp._session.get_player_count(), "actors": _pvp._actors.size()})
	await create_timer(1.0).timeout

func _client() -> void:
	_pvp._lobby.set_address("127.0.0.1")
	await _pvp._join_with_identity({})
	var ready := false
	var started := await _wait_until(func() -> bool:
		if not ready and is_instance_valid(_pvp._active_map):
			ready = _pvp._map_room.set_local_ready(true)
		return ready and String(_pvp._bridge.get_match_state().get("phase", "")) == "running" \
			and _pvp._bridge.has_baseline() \
			and _pvp._bridge.get_replica_states().size() == 16 \
			and int(_pvp._map_session_network.get_snapshot().get("revision", 0)) >= 1,
		50000)
	_write("client_%02d.json" % _index, {"ok": started,
		"map_id": String(_pvp._active_map.map_id) if is_instance_valid(_pvp._active_map) else "",
		"map_revision": int(_pvp._map_room.get_state().get("map_revision", 0)),
		"route_revision": int(_pvp._map_session_network.get_snapshot().get("revision", 0)),
		"actors": _pvp._actors.size(),
		"replicas": _pvp._bridge.get_replica_states().size(),
		"baseline": _pvp._bridge.has_baseline()})
	await _wait_until(func() -> bool: return not _read("host_result.json").is_empty(), 25000)

func _wait_until(predicate: Callable, timeout_ms: int) -> bool:
	var until := Time.get_ticks_msec() + timeout_ms
	while Time.get_ticks_msec() < until:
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
