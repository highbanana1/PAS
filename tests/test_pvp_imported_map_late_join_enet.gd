extends SceneTree

const FIXTURE := "res://tests/fixtures/pvp_map_late_peer.gd"
var _pids: Array[int] = []
var _folder := ""

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	_folder = OS.get_temp_dir().path_join("pas-map-late-%d" % OS.get_process_id())
	DirAccess.make_dir_recursive_absolute(_folder)
	_launch("host")
	var ready: Dictionary = await _wait("ready.json", 15000)
	if int(ready.get("port", 0)) < 1:
		_finish(false, "host failed to start")
		return
	_launch("client")
	var client: Dictionary = await _wait("client.json", 60000)
	var host: Dictionary = await _wait("host_result.json", 10000)
	var ok := String(ready.get("phase", "")) == "running" \
		and bool(ready.get("picked", false)) and int(ready.get("route_revision", 0)) >= 2 \
		and bool(client.get("ok", false)) and bool(client.get("reconnected", false)) \
		and bool(client.get("same_id", false)) and bool(client.get("baseline", false)) \
		and String(client.get("map_id", "")) == "demo_map" \
		and String(client.get("sha256", "")) == String(ready.get("sha256", "")) \
		and int(client.get("actors", 0)) == 2 \
		and int(client.get("route_revision", 0)) >= 2 \
		and bool(client.get("variant_visible", false)) \
		and bool(host.get("ok", false)) and int(host.get("actors", 0)) == 2
	_finish(ok, "ready=" + JSON.stringify(ready) + " client=" + JSON.stringify(client)
		+ " host=" + JSON.stringify(host))

func _launch(role: String) -> void:
	var pid := OS.create_process(OS.get_executable_path(), ["--headless", "--log-file",
		_folder.path_join(role + ".log"), "--path", ProjectSettings.globalize_path("res://"),
		"--script", FIXTURE, "--", role, _folder], false)
	_pids.append(pid)

func _wait(name: String, timeout_ms: int) -> Dictionary:
	var path := _folder.path_join(name)
	var deadline := Time.get_ticks_msec() + timeout_ms
	while Time.get_ticks_msec() < deadline:
		if FileAccess.file_exists(path):
			var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
			if parsed is Dictionary: return parsed
		await create_timer(0.05).timeout
	return {}

func _finish(ok: bool, detail: String) -> void:
	for pid in _pids:
		if pid > 0 and OS.is_process_running(pid): OS.kill(pid)
	print("PVP_IMPORTED_MAP_LATE_JOIN=", "PASS" if ok else "FAIL", " ", detail)
	print("ARTIFACTS=", _folder)
	quit(0 if ok else 1)
