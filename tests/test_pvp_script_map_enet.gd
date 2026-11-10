extends SceneTree

const Catalog = preload("res://addons/pas_map_runtime/map_catalog.gd")
const FIXTURE := "res://tests/fixtures/pvp_script_map_peer.gd"
var _pids: Array[int] = []
var _folder := ""
var _source := ""
var _installed := ""

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	_folder = OS.get_temp_dir().path_join("pas-script-map-%d" % OS.get_process_id())
	DirAccess.make_dir_recursive_absolute(_folder)
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(
		"res://maps/packages/demo_map.pasmap"))
	var map_id := "script_map_test_%d" % OS.get_process_id()
	data.map_id = map_id
	data.script_files = [{"id": "test_hook", "source":
		"extends PASMapEventHook\nfunc _on_map_event(_context: Dictionary) -> void:\n\tset_meta(\"executed\", true)\n"},
		{"id": "enter_hook", "source":
		"extends PASMapEventHook\nfunc _on_map_event(context: Dictionary) -> void:\n\tset_meta(\"entered\", context.room_id)\n"}]
	data.rooms[0].hooks = [{"name": "CustomHook", "script_id": "test_hook",
		"trigger": "match_start", "host": true, "client": true},
		{"name": "EnterHook", "script_id": "enter_hook",
		"trigger": "room_enter", "host": true, "client": true}]
	_source = _folder.path_join("test.pasmap")
	var file := FileAccess.open(_source, FileAccess.WRITE)
	file.store_string(JSON.stringify(data))
	file.close()
	var sha256 := FileAccess.get_sha256(_source)
	var installed: Dictionary = Catalog.install_confirmed(_source, sha256)
	if not installed.get("ok", false):
		_finish(false, "test map install failed")
		return
	_installed = String(installed.path)
	_launch("host", map_id, sha256)
	var ready: Dictionary = await _wait("ready.json", 15000)
	if int(ready.get("port", 0)) < 1:
		_finish(false, "host did not open map room")
		return
	_launch("client_on", map_id, sha256)
	_launch("client_off", map_id, sha256)
	var started: Dictionary = await _wait("host_started.json", 35000)
	var on: Dictionary = await _wait("client_on.json", 20000)
	var off: Dictionary = await _wait("client_off.json", 20000)
	var host: Dictionary = await _wait("host_result.json", 10000)
	var ok := bool(started.get("ok", false)) and String(started.get("phase", "")) == "running" \
		and String(started.get("event", "")) == "match_start" \
		and bool(started.get("travel", false)) \
		and bool(host.get("ok", false)) and int(host.get("players", 0)) == 3 \
		and bool(on.get("ok", false)) and bool(on.get("executed", false)) \
		and String(on.get("entered", "")) == "room_02" \
		and String(on.get("trigger", "")) == "match_start" \
		and not bool(on.get("base_script", true)) \
		and String(on.get("map_id", "")) == map_id \
		and bool(off.get("ok", false)) and not bool(off.get("executed", true)) \
		and String(off.get("entered", "")) == "" \
		and bool(off.get("base_script", false)) \
		and String(off.get("map_id", "")) == map_id
	_finish(ok, "host=" + JSON.stringify(host) + " on=" + JSON.stringify(on) \
		+ " off=" + JSON.stringify(off))

func _launch(role: String, map_id: String, sha256: String) -> void:
	var pid := OS.create_process(OS.get_executable_path(), ["--headless", "--log-file",
		_folder.path_join(role + ".log"), "--path", ProjectSettings.globalize_path("res://"),
		"--script", FIXTURE, "--", role, _folder, map_id, sha256], false)
	_pids.append(pid)

func _wait(name: String, timeout_ms: int) -> Dictionary:
	var path := _folder.path_join(name)
	var until := Time.get_ticks_msec() + timeout_ms
	while Time.get_ticks_msec() < until:
		if FileAccess.file_exists(path):
			var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
			if parsed is Dictionary: return parsed
		await create_timer(0.05).timeout
	return {}

func _finish(ok: bool, detail: String) -> void:
	for pid in _pids:
		if pid > 0 and OS.is_process_running(pid): OS.kill(pid)
	if not _installed.is_empty(): DirAccess.remove_absolute(ProjectSettings.globalize_path(_installed))
	if not _source.is_empty(): DirAccess.remove_absolute(_source)
	print("PVP_SCRIPT_MAP_ENET=", "PASS" if ok else "FAIL", " ", detail)
	print("ARTIFACTS=", _folder)
	quit(0 if ok else 1)
