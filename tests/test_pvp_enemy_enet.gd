extends SceneTree

const FIXTURE := "res://tests/fixtures/pvp_enemy_peer.gd"
var _pids: Array[int] = []

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var folder := OS.get_temp_dir().path_join("pas-pvp-enemy-%d" % OS.get_process_id())
	DirAccess.make_dir_recursive_absolute(folder)
	var base := PackedStringArray(["--headless", "--path",
		ProjectSettings.globalize_path("res://"), "--script", FIXTURE, "--"])
	var host_args := base.duplicate()
	host_args.append_array(PackedStringArray(["--role=host", "--port=0",
		"--ready=" + folder.path_join("ready.json"),
		"--result=" + folder.path_join("host.json")]))
	_pids.append(OS.create_process(OS.get_executable_path(), host_args, false))
	var ready: Dictionary = await _wait(folder.path_join("ready.json"), 20000)
	var client: Dictionary = {}
	var host: Dictionary = {}
	if int(ready.get("port", 0)) > 0:
		var client_args := base.duplicate()
		client_args.append_array(PackedStringArray(["--role=client",
			"--port=%d" % int(ready.port),
			"--result=" + folder.path_join("client.json")]))
		_pids.append(OS.create_process(OS.get_executable_path(), client_args, false))
		client = await _wait(folder.path_join("client.json"), 20000)
		host = await _wait(folder.path_join("host.json"), 5000)
	var ok := bool(host.get("ok", false)) and bool(client.get("ok", false))
	print("PVP_ENEMY_ENET=", "PASS" if ok else "FAIL", " host=", host,
		" client=", client, " artifacts=", folder)
	for pid in _pids:
		if pid > 0 and OS.is_process_running(pid): OS.kill(pid)
	quit(0 if ok else 1)

func _wait(path: String, timeout_ms: int) -> Dictionary:
	var deadline := Time.get_ticks_msec() + timeout_ms
	while Time.get_ticks_msec() < deadline:
		if FileAccess.file_exists(path):
			var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
			if data is Dictionary: return data
		await create_timer(0.05).timeout
	return {}
