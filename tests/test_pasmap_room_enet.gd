extends SceneTree

## Two real Godot peers verify map announcement, local map mounting, revisioned
## load/ready acknowledgements, and the host's start gate.
const FIXTURE := "res://tests/fixtures/pasmap_room_peer.gd"

var _host_pid := -1
var _client_pid := -1

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var folder := OS.get_temp_dir().path_join("pas-map-room-%d" % OS.get_process_id())
	DirAccess.make_dir_recursive_absolute(folder)
	var ready_path := folder.path_join("ready.json")
	var host_path := folder.path_join("host.json")
	var client_path := folder.path_join("client.json")
	var base := PackedStringArray(["--headless", "--path",
		ProjectSettings.globalize_path("res://"), "--script", FIXTURE, "--"])
	var host_args := base.duplicate()
	host_args.append_array(PackedStringArray(["--role=host", "--ready=" + ready_path,
		"--result=" + host_path]))
	_host_pid = OS.create_process(OS.get_executable_path(), host_args, false)
	var ready: Dictionary = await _wait_json(ready_path, 15000)
	if _host_pid <= 0 or int(ready.get("port", 0)) <= 0:
		_finish(false, "host did not publish a port", folder)
		return
	var client_args := base.duplicate()
	client_args.append_array(PackedStringArray(["--role=client",
		"--port=%d" % int(ready.port), "--result=" + client_path]))
	_client_pid = OS.create_process(OS.get_executable_path(), client_args, false)
	var client: Dictionary = await _wait_json(client_path, 20000)
	var host: Dictionary = await _wait_json(host_path, 5000)
	var hash := String(ready.get("sha256", ""))
	var peers: Dictionary = host.get("peers", {})
	var ok := bool(client.get("ok", false)) and bool(host.get("ok", false)) \
		and bool(client.get("loaded", false)) and bool(host.get("loaded", false)) \
		and String(client.get("sha256", "")) == hash \
		and String(client.get("map_id", "")) == "demo_map" \
		and String(host.get("phase", "")) == "LOBBY" \
		and int(host.get("map_revision", 0)) == int(client.get("map_revision", -1)) \
		and int(host.get("map_revision", 0)) == 3 \
		and int(host.get("loaded_count", 0)) == 2 \
		and int(client.get("loaded_count", 0)) == 2 \
		and bool(host.get("saw_blank", false)) \
		and bool(client.get("saw_blank", false)) \
		and bool(host.get("old_ack_rejected", false)) \
		and peers.size() == 2
	_finish(ok, "host=" + JSON.stringify(host) + " client=" + JSON.stringify(client), folder)

func _wait_json(path: String, timeout_ms: int) -> Dictionary:
	var deadline := Time.get_ticks_msec() + timeout_ms
	while Time.get_ticks_msec() < deadline:
		if FileAccess.file_exists(path):
			var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
			if data is Dictionary: return data
		await create_timer(0.05).timeout
	return {}

func _finish(ok: bool, detail: String, folder: String) -> void:
	print("PASMAP_ROOM_ENET=", "PASS" if ok else "FAIL", " ", detail)
	print("ARTIFACTS=", folder)
	for pid in [_host_pid, _client_pid]:
		if pid > 0 and OS.is_process_running(pid): OS.kill(pid)
	quit(0 if ok else 1)
