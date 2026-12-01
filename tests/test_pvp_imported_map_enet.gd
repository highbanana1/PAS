extends SceneTree

## Host and client each run the real PvP scene. The map must be mounted and
## acknowledged before the client receives baseline or the host starts.
const FIXTURE := "res://tests/fixtures/pvp_map_peer.gd"

var _host_pid := -1
var _client_pid := -1

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var dynamic := "--dynamic-layouts" in OS.get_cmdline_user_args()
	var artifact_root := OS.get_environment("PAS_TEST_ARTIFACTS")
	if artifact_root.is_empty(): artifact_root = OS.get_temp_dir()
	var folder := artifact_root.path_join("pas-pvp-map-%d" % OS.get_process_id())
	if DirAccess.make_dir_recursive_absolute(folder) != OK:
		_finish(false, "cannot create artifact directory", folder)
		return
	var ready_path := folder.path_join("ready.json")
	var host_path := folder.path_join("host.json")
	var client_path := folder.path_join("client.json")
	var base := PackedStringArray(["--headless", "--path",
		ProjectSettings.globalize_path("res://"), "--script", FIXTURE])
	var host_args := base.duplicate()
	var client_args := base.duplicate()
	host_args.append_array(PackedStringArray(["--log-file", folder.path_join("host.log"), "--"]))
	client_args.append_array(PackedStringArray(["--log-file", folder.path_join("client.log"), "--"]))
	if dynamic:
		host_args.append("--map=dynamic_room_demo")
		client_args.append("--map=dynamic_room_demo")
	host_args.append_array(PackedStringArray(["--role=host", "--port=0",
		"--ready=" + ready_path, "--result=" + host_path]))
	_host_pid = OS.create_process(OS.get_executable_path(), host_args, false)
	var ready: Dictionary = await _wait_json(ready_path, 20000)
	if _host_pid <= 0 or int(ready.get("port", 0)) <= 0:
		_finish(false, "host did not publish a port", folder)
		return
	client_args.append_array(PackedStringArray(["--role=client",
		"--port=%d" % int(ready.port), "--result=" + client_path]))
	_client_pid = OS.create_process(OS.get_executable_path(), client_args, false)
	var client: Dictionary = await _wait_json(client_path, 30000)
	var host: Dictionary = await _wait_json(host_path, 5000)
	if dynamic:
		var layout_ok: bool = client.get("ok", false) and host.get("ok", false) \
			and client.get("routes") == host.get("routes") \
			and client.get("trips") == host.get("trips") \
			and int(host.get("stars_picked", 0)) == 1 and int(client.get("stars_picked", 0)) == 1
		_finish(layout_ok, "host=" + JSON.stringify(host) + " client=" + JSON.stringify(client), folder)
		return
	var hash := String(ready.get("sha256", ""))
	var tick_gap := int(host.get("platform_tick", -1)) - int(client.get("platform_tick", -1))
	# The host is sampled after the client writes its result. Compare the last
	# received target against how far the platform can move in the elapsed ticks.
	var platform_tolerance := 3.0 + float(host.get("platform_speed", 0.0)) * float(tick_gap) / 60.0
	var ok := bool(client.get("ok", false)) and bool(host.get("ok", false)) \
		and String(client.get("map_id", "")) == "demo_map" \
		and String(host.get("map_id", "")) == "demo_map" \
		and String(client.get("sha256", "")) == hash \
		and int(host.get("players", 0)) == 2 \
		and int(client.get("actors", 0)) == 2 \
		and int(host.get("map_revision", 0)) == 3 \
		and int(client.get("map_revision", 0)) == 3 \
		and bool(client.get("saw_original", false)) \
		and int(client.get("platform_updates", 0)) > 0 \
		and tick_gap >= 0 and tick_gap <= 60 \
		and absf(float(host.get("platform_x", -1000.0)) \
			- float(client.get("platform_x", 1000.0))) <= platform_tolerance \
		and bool(client.get("baseline", false)) \
		and String(host.get("travel_room", "")) == "room_02" \
		and String(host.get("travel_room", "")) == String(client.get("travel_room", "")) \
		and bool(client.get("room_display_ok", false))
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
	var summary := FileAccess.open(folder.path_join("summary.json"), FileAccess.WRITE)
	if summary != null:
		summary.store_string(JSON.stringify({"ok": ok, "detail": detail}))
		summary.close()
	print("PVP_IMPORTED_MAP_ENET=", "PASS" if ok else "FAIL", " ", detail)
	print("ARTIFACTS=", folder)
	for pid in [_host_pid, _client_pid]:
		if pid > 0 and OS.is_process_running(pid): OS.kill(pid)
	quit(0 if ok else 1)
