extends SceneTree

const PvpScene: PackedScene = preload("res://scene/pvp_main.tscn")
const HookScript = preload("res://addons/pas_map_runtime/scripts/map_event_hook.gd")

var _pvp: Node2D
var _folder := ""
var _map_id := ""
var _sha256 := ""
var _role := ""

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	_role = args[0]
	_folder = args[1]
	_map_id = args[2]
	_sha256 = args[3]
	_pvp = PvpScene.instantiate()
	_pvp.listen_port = 0 if _role == "host" else int(_read("ready.json").get("port", 0))
	root.add_child(_pvp)
	current_scene = _pvp
	_pvp._map_panel._scripts_option.button_pressed = _role != "client_off"
	if _role == "host": await _host()
	else: await _client()
	if is_instance_valid(_pvp._session): _pvp._session.stop()
	quit()

func _host() -> void:
	var selected: bool = _pvp._map_panel.select_map(_map_id, _sha256)
	await _pvp._on_host_pressed()
	if not selected or not is_instance_valid(_pvp._active_map):
		_write("host_result.json", {"ok": false, "error": "map did not mount"})
		return
	_pvp._map_room.set_local_ready(true)
	for node in _pvp._active_map.find_children("*", "Marker2D", true, false):
		if node.has_method("get_door_id") and String(node.get_parent().room_id) == "room_01":
			node.destination_room_ids = PackedStringArray(["room_02"])
	_write("ready.json", {"port": _pvp._session.get_port()})
	var ready := await _wait_until(func() -> bool:
		return _pvp._session.get_player_count() == 3 and _pvp._map_room.can_start(), 25000)
	if not ready:
		_write("host_result.json", {"ok": false, "error": "clients not ready"})
		return
	_pvp._on_start_pressed()
	var hook: Node = _pvp._active_map.get_node("Room01/CustomHook")
	var match_start_ok: bool = hook.get_meta("executed", false)
	var door: Marker2D
	for node in _pvp._active_map.find_children("*", "Marker2D", true, false):
		if node.has_method("get_door_id") and String(node.get_parent().room_id) == "room_01":
			door = node
			break
	var player_id := String(_pvp._session.get_local_identity().player_id)
	var travelled := false
	if door != null:
		_pvp._actors[player_id].global_position = door.global_position
		_pvp._map_session_network.set_player_room(player_id, "room_01")
		travelled = _pvp._map_session_network.request_nearby_door(player_id, door.global_position)
	var entered: String = String(_pvp._active_map.get_node("Room01/EnterHook").get_meta("entered", ""))
	_write("host_started.json", {"ok": hook.get_meta("executed", false) \
		and String(hook.trigger) == "match_start" and match_start_ok,
		"phase": _pvp._bridge.get_match_state().phase,
		"revision": _pvp._map_session_network.get_snapshot().get("revision", -1),
		"event": _pvp._map_session_network.get_snapshot().get("event_name", ""),
		"travel": travelled and entered == "room_02"})
	await _wait_until(func() -> bool:
		return not _read("client_on.json").is_empty() \
			and not _read("client_off.json").is_empty(), 15000)
	_write("host_result.json", {"ok": hook.get_meta("executed", false),
		"players": _pvp._session.get_player_count()})
	await create_timer(0.5).timeout

func _client() -> void:
	_pvp._lobby.set_address("127.0.0.1")
	await _pvp._join_with_identity({})
	var ready := false
	var running := await _wait_until(func() -> bool:
		if not ready and is_instance_valid(_pvp._active_map):
			ready = _pvp._map_room.set_local_ready(true)
		return ready and _pvp._bridge.has_baseline() \
			and int(_pvp._map_session_network.get_snapshot().get("revision", 0)) >= 1,
		35000)
	var executed := false
	if is_instance_valid(_pvp._active_map):
		executed = bool(_pvp._active_map.get_node("Room01/CustomHook").get_meta(
			"executed", false))
	var hook: Node = _pvp._active_map.get_node("Room01/CustomHook") if is_instance_valid(_pvp._active_map) else null
	await _wait_until(func() -> bool: return not _read("host_started.json").is_empty(), 5000)
	await create_timer(0.3).timeout
	var entered := ""
	if is_instance_valid(_pvp._active_map):
		entered = String(_pvp._active_map.get_node("Room01/EnterHook").get_meta("entered", ""))
	_write(_role + ".json", {"ok": running, "executed": executed,
		"entered": entered,
		"trigger": String(hook.trigger) if hook != null else "",
		"base_script": hook.get_script() == HookScript if hook != null else false,
		"map_id": String(_pvp._active_map.map_id) if is_instance_valid(_pvp._active_map) else ""})
	await _wait_until(func() -> bool: return not _read("host_result.json").is_empty(), 15000)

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
