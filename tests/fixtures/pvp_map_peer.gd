extends SceneTree

const PvpScene: PackedScene = preload("res://scene/pvp_main.tscn")

var _pvp: Node2D
var _result_path := ""
var _done := false
var _success := false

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
	if String(args.get("role", "")) == "host":
		await _host(String(args.get("ready", "")))
	else:
		await _client()
	if is_instance_valid(_pvp._session): _pvp._session.stop()
	quit(0 if _success else 1)

func _host(ready_path: String) -> void:
	_pvp._map_panel._choice.select(1)
	await _pvp._on_host_pressed()
	if not is_instance_valid(_pvp._active_map):
		_write_result({"ok": false, "error": "host map mount failed"})
		return
	_pvp._map_room.set_local_ready(true)
	_write_json(ready_path, {"port": _pvp._session.get_port(),
		"sha256": _pvp._map_room.get_state().sha256})
	var deadline := Time.get_ticks_msec() + 25000
	while Time.get_ticks_msec() < deadline and not _done:
		if _pvp._map_room.can_start() and _pvp._actors.size() == 2:
			_pvp._on_start_pressed()
			var match_state: Dictionary = _pvp._bridge.get_match_state()
			_write_result({"ok": String(match_state.get("phase", "")) == "running",
				"map_id": String(_pvp._active_map.map_id),
				"players": _pvp._actors.size(), "phase": match_state.get("phase", ""),
				"map_revision": _pvp._map_room.get_state().map_revision})
			break
		await create_timer(0.05).timeout
	if not _done: _write_result({"ok": false, "error": "host start timeout"})
	await create_timer(1.0).timeout

func _client() -> void:
	_pvp._lobby.set_address("127.0.0.1")
	await _pvp._join_with_identity({})
	var ready_sent := false
	var deadline := Time.get_ticks_msec() + 25000
	while Time.get_ticks_msec() < deadline and not _done:
		if is_instance_valid(_pvp._active_map) and not ready_sent:
			ready_sent = _pvp._map_room.set_local_ready(true)
		var state: Dictionary = _pvp._bridge.get_match_state()
		if ready_sent and _pvp._bridge.has_baseline() \
				and String(state.get("phase", "")) == "running":
			_write_result({"ok": true, "map_id": String(_pvp._active_map.map_id),
				"sha256": _pvp._map_room.get_state().sha256,
				"actors": _pvp._actors.size(), "baseline": true,
				"phase": state.phase})
			break
		await create_timer(0.05).timeout
	if not _done:
		_write_result({"ok": false, "error": "client running timeout",
			"map_loaded": is_instance_valid(_pvp._active_map),
			"baseline": _pvp._bridge.has_baseline(),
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
