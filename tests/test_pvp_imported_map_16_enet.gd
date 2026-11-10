extends SceneTree

const FIXTURE := "res://tests/fixtures/pvp_map_scale_peer.gd"
var _pids: Array[int] = []
var _folder := ""

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	_folder = OS.get_temp_dir().path_join("pas-map-16-%d" % OS.get_process_id())
	DirAccess.make_dir_recursive_absolute(_folder)
	_launch("host", 0)
	var ready: Dictionary = await _wait("ready.json", 15000)
	if int(ready.get("port", 0)) < 1:
		_finish(false, "host did not open map room")
		return
	for number in range(1, 16): _launch("client", number)
	var started: Dictionary = await _wait("host_started.json", 55000)
	var ok := bool(started.get("ok", false)) and int(started.get("players", 0)) == 16 \
		and int(started.get("actors", 0)) == 16 \
		and String(started.get("map_id", "")) == "demo_map" \
		and int(started.get("map_revision", 0)) == 1 \
		and int(started.get("route_revision", 0)) == 1 \
		and int(started.get("star_count", 0)) == 4
	var failures := []
	for number in range(1, 16):
		var client: Dictionary = await _wait("client_%02d.json" % number, 10000)
		if not bool(client.get("ok", false)) \
				or String(client.get("map_id", "")) != "demo_map" \
				or int(client.get("map_revision", 0)) != 1 \
				or int(client.get("route_revision", 0)) < 1 \
				or int(client.get("actors", 0)) != 16 \
				or int(client.get("replicas", 0)) != 16 \
				or not bool(client.get("baseline", false)):
			failures.append(number)
	var host: Dictionary = await _wait("host_result.json", 10000)
	ok = ok and failures.is_empty() and bool(host.get("ok", false)) \
		and int(host.get("players", 0)) == 16
	_finish(ok, "host=" + JSON.stringify(host) + " failed_clients=" + str(failures))

func _launch(role: String, number: int) -> void:
	var label := role if role == "host" else "client_%02d" % number
	var pid := OS.create_process(OS.get_executable_path(), ["--headless", "--log-file",
		_folder.path_join(label + ".log"), "--path", ProjectSettings.globalize_path("res://"),
		"--script", FIXTURE, "--", role, _folder, str(number)], false)
	_pids.append(pid)

func _wait(name: String, timeout_ms: int) -> Dictionary:
	var path := _folder.path_join(name)
	var until := Time.get_ticks_msec() + timeout_ms
	while Time.get_ticks_msec() < until:
		if FileAccess.file_exists(path):
			var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
			if data is Dictionary: return data
		await create_timer(0.05).timeout
	return {}

func _finish(ok: bool, detail: String) -> void:
	for pid in _pids:
		if pid > 0 and OS.is_process_running(pid): OS.kill(pid)
	print("PVP_IMPORTED_MAP_16_ENET=", "PASS" if ok else "FAIL", " ", detail)
	print("ARTIFACTS=", _folder)
	quit(0 if ok else 1)
