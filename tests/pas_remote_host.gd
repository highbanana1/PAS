extends SceneTree

## Automated host for the portable Windows test package.
const PVP = preload("res://scene/pvp_main.tscn")
const DEMO := "res://maps/packages/dynamic_room_demo.pasmap"

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var port := 24577
	var wait_seconds := 180
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--port="): port = argument.trim_prefix("--port=").to_int()
		if argument.begins_with("--wait-seconds="): wait_seconds = argument.trim_prefix("--wait-seconds=").to_int()
	if port < 0 or port > 65535 or wait_seconds < 1:
		_finish({"ok": false, "stage": "invalid_arguments"})
		return
	var host := PVP.instantiate()
	host.listen_port = port
	host.max_players = 2
	root.add_child(host)
	current_scene = host
	host._map_panel.select_map("dynamic_room_demo", FileAccess.get_sha256(DEMO))
	await host._on_host_pressed()
	if not is_instance_valid(host._active_map) or not host._map_room.set_local_ready(true):
		_finish({"ok": false, "stage": "host_setup"})
		return
	print("HOST_READY port=", host._session.get_port(), " udp=true")
	var deadline := Time.get_ticks_msec() + wait_seconds * 1000
	while Time.get_ticks_msec() < deadline:
		if host._actors.size() == 2 and host._map_room.can_start(): break
		await create_timer(0.05).timeout
	if host._actors.size() != 2 or not host._map_room.can_start():
		_finish({"ok": false, "stage": "waiting_for_bot"})
		return
	host._on_start_pressed()
	var host_id := String(host._session.get_local_identity().player_id)
	var bot_id: String = ""
	for id in host._actors:
		if id != host_id: bot_id = id
	var actor: CharacterBody2D = host._actors[bot_id]
	# Set a repeatable starting lane. All movement thereafter comes from input.
	var room: Node2D = host._active_map.get_node("Room02")
	host._map_session_network.set_player_room(bot_id, "room_02")
	actor.global_position = room.to_global(Vector2(-96, 65))
	actor.velocity = Vector2.ZERO
	var start_pos := actor.global_position
	var authority: MatchAuthority = host._bridge.get_authority()
	var moved := false
	var jumped := false
	var shot := false
	print("HOST_MATCH_STARTED peers=2")
	deadline = Time.get_ticks_msec() + 14000
	while Time.get_ticks_msec() < deadline and is_instance_valid(actor):
		moved = moved or absf(actor.global_position.x - start_pos.x) > 10.0
		jumped = jumped or actor.velocity.y < -15.0
		if not shot:
			for event in authority.get_combat_state().get("events", []):
				for pellet in event.get("pellets", []):
					if pellet.get("player_id") == bot_id: shot = true
		await create_timer(0.03).timeout
	print("HOST_INPUT_CHECK moved=", moved, " jumped=", jumped, " shot=", shot)
	host._session.stop()
	_finish({"ok": moved and jumped and shot, "stage": "input_checks",
		"moved": moved, "jumped": jumped, "shot": shot})

func _finish(result: Dictionary) -> void:
	print("HOST_RESULT=", JSON.stringify(result))
	quit(0 if result.ok else 1)
