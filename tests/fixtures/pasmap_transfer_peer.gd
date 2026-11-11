extends SceneTree

const Session = preload("res://scene/script/network/network_session.gd")
const Transfer = preload("res://addons/pas_map_runtime/map_transfer.gd")
const Catalog = preload("res://addons/pas_map_runtime/map_catalog.gd")

var _session: NetworkSession
var _transfer: PASMapTransfer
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
	_session = Session.new()
	_session.name = "NetworkSession"
	root.add_child(_session)
	_transfer = Transfer.new()
	_transfer.name = "MapTransfer"
	root.add_child(_transfer)
	_transfer.configure(_session)
	if String(args.get("role", "")) == "host":
		await _host(String(args.get("ready", "")))
	else:
		await _client(int(args.get("port", "0")))
	_session.stop()
	quit(0 if _success else 1)

func _host(ready_path: String) -> void:
	if _session.host(0, {"seats": 2, "match_epoch": 43001}) != OK:
		_write_result({"ok": false, "error": "host failed"})
		return
	var entry: Dictionary = Catalog.resolve("demo_map",
		FileAccess.get_sha256("res://maps/packages/demo_map.pasmap"))
	if not entry.get("ok", false):
		_write_result(entry)
		return
	var selected: Dictionary = _transfer.set_host_map("demo_map", String(entry.sha256))
	if not selected.get("ok", false):
		_write_result(selected)
		return
	_transfer.peer_ready.connect(func(peer_id: int, sha: String) -> void:
		_write_result({"ok": true, "peer_id": peer_id, "sha256": sha}))
	_write_json(ready_path, {"port": _session.get_port(), "sha256": entry.sha256})
	await _wait_until_done(15000)

func _client(port: int) -> void:
	if _session.join("127.0.0.1", port) != OK:
		_write_result({"ok": false, "error": "join failed"})
		return
	_transfer.offer_received.connect(func(offer: Dictionary) -> void:
		_start_download.call_deferred(offer))
	_transfer.map_ready.connect(func(result: Dictionary) -> void:
		_write_result({"ok": true, "sha256": result.sha256,
			"path": result.path, "bytes_received": result.get("bytes_received", 0)}))
	_transfer.map_failed.connect(func(reason: String) -> void:
		_write_result({"ok": false, "error": reason}))
	await _wait_until_done(15000)
	# Leave one network frame for the reliable ready acknowledgement.
	await create_timer(0.2).timeout

func _start_download(offer: Dictionary) -> void:
	# The test explicitly accepts after receiving the offer. Force a transfer
	# even though the built-in demo map is also present in this fixture project.
	if not _transfer.accept_offer(String(offer.sha256), true):
		_write_result({"ok": false, "error": "accept failed"})

func _wait_until_done(timeout_ms: int) -> void:
	var deadline := Time.get_ticks_msec() + timeout_ms
	while not _done and Time.get_ticks_msec() < deadline:
		await create_timer(0.05).timeout
	if not _done:
		_write_result({"ok": false, "error": "peer timeout"})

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
