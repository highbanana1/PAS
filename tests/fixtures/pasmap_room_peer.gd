extends SceneTree

const Session = preload("res://scene/script/network/network_session.gd")
const Bridge = preload("res://scene/script/network/match_network_bridge.gd")
const Transfer = preload("res://addons/pas_map_runtime/map_transfer.gd")
const RoomNetwork = preload("res://addons/pas_map_runtime/map_room_network.gd")
const Loader = preload("res://addons/pas_map_runtime/map_loader.gd")
const Catalog = preload("res://addons/pas_map_runtime/map_catalog.gd")

var _session: NetworkSession
var _bridge: MatchNetworkBridge
var _transfer: PASMapTransfer
var _room: Node
var _result_path := ""
var _done := false
var _success := false
var _loaded := false
var _mounted_map: Node2D
var _loaded_count := 0
var _saw_blank := false
var _old_ack_rejected := false

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := {}
	for arg in OS.get_cmdline_user_args():
		var pair := String(arg).split("=", true, 1)
		if pair.size() == 2: args[pair[0].trim_prefix("--")] = pair[1]
	_result_path = String(args.get("result", ""))
	_session = Session.new()
	_session.name = "NetworkSession"
	root.add_child(_session)
	_bridge = Bridge.new()
	_bridge.name = "MatchNetworkBridge"
	_bridge.auto_bind_world = false
	root.add_child(_bridge)
	_transfer = Transfer.new()
	_transfer.name = "MapTransfer"
	root.add_child(_transfer)
	_room = RoomNetwork.new()
	_room.name = "MapRoomNetwork"
	root.add_child(_room)
	_room.map_load_requested.connect(_on_map_load_requested)
	_room.state_changed.connect(_on_room_changed)
	_room.map_error.connect(func(message: String) -> void:
		_write_result({"ok": false, "error": message}))
	if String(args.get("role", "")) == "host":
		await _host(String(args.get("ready", "")))
	else:
		await _client(int(args.get("port", "0")))
	_session.stop()
	quit(0 if _success else 1)

func _host(ready_path: String) -> void:
	if _session.host(0, {"seats": 2, "match_epoch": 43002}) != OK \
			or not _bridge.configure(_session):
		_write_result({"ok": false, "error": "host setup failed"})
		return
	_transfer.configure(_session)
	_room.configure(_session, _transfer, _bridge)
	var entry: Dictionary = Catalog.resolve("demo_map",
		FileAccess.get_sha256("res://maps/packages/demo_map.pasmap"))
	if not entry.get("ok", false) or not _room.select_host_map("demo_map", String(entry.get("sha256", ""))).get("ok", false):
		_write_result({"ok": false, "error": "map selection failed"})
		return
	_room.set_local_ready(true)
	_write_json(ready_path, {"port": _session.get_port(), "sha256": entry.sha256})
	var deadline := Time.get_ticks_msec() + 15000
	var switched := false
	while not _done and Time.get_ticks_msec() < deadline:
		var state: Dictionary = _room.get_state()
		if _room.can_start() and state.peers.size() == 2:
			if not switched:
				var old_revision := int(state.map_revision)
				if not _room.clear_host_map():
					_write_result({"ok": false, "error": "clear map failed"})
					break
				_old_ack_rejected = not _room._state.peer_loaded(2,
					old_revision, String(entry.sha256)) and not _room.can_start()
				await create_timer(0.15).timeout
				if not _room.select_host_map("demo_map", String(entry.sha256)).get("ok", false):
					_write_result({"ok": false, "error": "map reselect failed"})
					break
				_room.set_local_ready(true)
				switched = true
				continue
			_write_result({"ok": true, "phase": state.phase,
				"map_revision": state.map_revision, "peers": state.peers,
				"loaded": _loaded, "loaded_count": _loaded_count,
				"saw_blank": _saw_blank, "old_ack_rejected": _old_ack_rejected})
			break
		await create_timer(0.05).timeout
	if not _done: _write_result({"ok": false, "error": "host readiness timeout"})
	await create_timer(0.2).timeout

func _client(port: int) -> void:
	if _session.join("127.0.0.1", port) != OK or not _bridge.configure(_session):
		_write_result({"ok": false, "error": "client setup failed"})
		return
	_transfer.configure(_session)
	_room.configure(_session, _transfer, _bridge)
	var deadline := Time.get_ticks_msec() + 15000
	while not _done and Time.get_ticks_msec() < deadline:
		var state: Dictionary = _room.get_state()
		if _loaded and _saw_blank and int(state.map_revision) >= 3 \
				and state.peers.size() == 2 \
				and bool(state.peers.get(_session.multiplayer.get_unique_id(), {}).get("ready", false)):
			_write_result({"ok": true, "map_id": state.map_id,
				"sha256": state.sha256, "loaded": _loaded,
				"map_revision": state.map_revision,
				"loaded_count": _loaded_count, "saw_blank": _saw_blank})
			break
		await create_timer(0.05).timeout
	if not _done: _write_result({"ok": false, "error": "client readiness timeout"})
	await create_timer(0.2).timeout

func _on_map_load_requested(map_id: String, sha256: String, revision: int) -> void:
	var built: Dictionary = Loader.load_map(map_id, sha256)
	if not built.get("ok", false):
		_write_result({"ok": false, "error": String(built.get("error", "map load failed"))})
		return
	if is_instance_valid(_mounted_map):
		root.remove_child(_mounted_map)
		_mounted_map.queue_free()
	_mounted_map = built.map
	root.add_child(_mounted_map)
	_loaded = true
	_loaded_count += 1
	if not _room.confirm_map_loaded(revision, sha256) or not _room.set_local_ready(true):
		_write_result({"ok": false, "error": "map load acknowledgement failed"})

func _on_room_changed(snapshot: Dictionary) -> void:
	if int(snapshot.get("map_revision", 0)) <= 0 \
			or not String(snapshot.get("map_id", "")).is_empty(): return
	_saw_blank = true
	_loaded = false
	if is_instance_valid(_mounted_map):
		root.remove_child(_mounted_map)
		_mounted_map.queue_free()
		_mounted_map = null

func _write_result(data: Dictionary) -> void:
	if _done: return
	_done = true
	_success = bool(data.get("ok", false))
	_write_json(_result_path, data)

func _write_json(path: String, data: Dictionary) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null: return
	file.store_string(JSON.stringify(data))
	file.close()
