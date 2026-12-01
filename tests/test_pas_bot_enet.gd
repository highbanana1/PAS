extends SceneTree

const PVP = preload("res://scene/pvp_main.tscn")
const DEMO := "res://maps/packages/dynamic_room_demo.pasmap"
var _bot_pid := -1

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var host := PVP.instantiate()
	host.listen_port = 0
	root.add_child(host)
	current_scene = host
	host._map_panel.select_map("dynamic_room_demo", FileAccess.get_sha256(DEMO))
	await host._on_host_pressed()
	if not is_instance_valid(host._active_map) or not host._map_room.set_local_ready(true):
		_finish(false, "host could not ready the map")
		return
	var log_path := OS.get_temp_dir().path_join("pas-bot-%d.log" % OS.get_process_id())
	_bot_pid = OS.create_process(OS.get_executable_path(), PackedStringArray([
		"--headless", "--path", ProjectSettings.globalize_path("res://"), "--log-file", log_path,
		"--script", "res://tests/pas_bot.gd", "--", "--port=%d" % host._session.get_port()]))
	if _bot_pid <= 0 or not await _wait_until(func() -> bool: return host._actors.size() == 2 \
			and host._map_room.can_start()):
		_finish(false, "bot did not join and ready: " + log_path)
		return
	host._on_start_pressed()
	var host_id := String(host._session.get_local_identity().player_id)
	var bot_id := ""
	for id in host._actors:
		if id != host_id: bot_id = id
	var bot: CharacterBody2D = host._actors[bot_id]
	var player: CharacterBody2D = host._actors[host_id]
	var room: Node2D = host._active_map.get_node("Room02")
	for id in [host_id, bot_id]:
		host._map_session_network.set_player_room(id, "room_02")
	bot.global_position = room.to_global(Vector2(-220, 64))
	player.global_position = room.to_global(Vector2(-80, 64))
	var start_x := bot.global_position.x
	var authority: MatchAuthority = host._bridge.get_authority()
	var moved := await _wait_until(func() -> bool: return bot.global_position.x > start_x + 12.0)
	var fired := await _wait_until(func() -> bool: return authority.get_combat_state().shotgun_revision > 0)
	host._session.stop()
	var disconnected := await _wait_until(func() -> bool: return not OS.is_process_running(_bot_pid))
	_finish(moved and fired and disconnected, "joined=2 moved=%s fired=%s disconnected=%s log=%s"
		% [moved, fired, disconnected, log_path])

func _wait_until(predicate: Callable) -> bool:
	var deadline := Time.get_ticks_msec() + 8000
	while Time.get_ticks_msec() < deadline:
		if predicate.call(): return true
		if _bot_pid > 0 and not OS.is_process_running(_bot_pid): break
		await create_timer(0.05).timeout
	return false

func _finish(ok: bool, detail: String) -> void:
	if _bot_pid > 0 and OS.is_process_running(_bot_pid): OS.kill(_bot_pid)
	print("PAS_BOT_ENET=", "PASS " if ok else "FAIL ", detail)
	quit(0 if ok else 1)
