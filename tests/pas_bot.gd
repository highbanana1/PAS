extends SceneTree

## Joins the same PvP scene as a human client and drives regular input events.
const PVP = preload("res://scene/pvp_main.tscn")
const PlayerInputs = preload("res://tests/pas_player_inputs.gd")
const JOIN_TIMEOUT_MS := 20000
const THINK_INTERVAL := 0.1
const FIRE_RANGE := 200.0

var _game: Node2D
var _inputs := PlayerInputs.new()
var _scripted := false
var _script_start_ms := 0
var _script_reported := false
var _script_moved := false
var _script_jumped := false
var _script_fired := false
var _script_origin := Vector2.ZERO
var _started_ms := 0
var _joined := false
var _ready_revision := -1
var _playing := false
var _time_left := 0.0
var _shot_delay := 0.0
var _patrol_left := 0.0
var _patrol_direction := 1.0

func _initialize() -> void:
	_join.call_deferred()

func _join() -> void:
	var address := "127.0.0.1"
	var port := 24577
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--address="): address = argument.trim_prefix("--address=")
		if argument.begins_with("--port="): port = argument.trim_prefix("--port=").to_int()
		if argument == "--scripted": _scripted = true
	if address.is_empty() or port < 1 or port > 65535:
		print("BOT_ERROR invalid_address_or_port")
		quit(2)
		return
	_game = PVP.instantiate()
	_game.listen_port = port
	root.add_child(_game)
	current_scene = _game
	_game._lobby.set_address(address)
	await _game._join_with_identity({})
	_started_ms = Time.get_ticks_msec()
	_game._session.join_failed.connect(func(reason: String) -> void:
		print("BOT_ERROR join_failed=", reason)
		quit(3))
	_game._session.session_closed.connect(func() -> void:
		_inputs.release()
		print("BOT_DISCONNECTED")
		quit(0 if _joined and (not _scripted or _script_reported and _script_moved and _script_jumped and _script_fired) else 3))

func _process(delta: float) -> bool:
	if _started_ms == 0:
		return false
	var identity: Dictionary = _game._session.get_local_identity()
	if identity.is_empty():
		if Time.get_ticks_msec() - _started_ms > JOIN_TIMEOUT_MS:
			print("BOT_ERROR join_timeout")
			quit(3)
		return false
	var player_id := String(identity.player_id)
	if not _joined:
		_joined = true
		print("BOT_JOINED seat=", identity.seat)
	var room: Dictionary = _game._map_room.get_state()
	var revision := int(room.get("map_revision", -1))
	if not String(room.get("map_id", "")).is_empty() and not is_instance_valid(_game._active_map):
		if not _game._map_transfer.get_pending_offer().is_empty():
			print("BOT_ERROR map_not_installed")
			quit(4)
		return false
	if revision != _ready_revision and is_instance_valid(_game._active_map):
		if _game._map_room.set_local_ready(true):
			_ready_revision = revision
			print("BOT_READY map_revision=", revision)
	_shot_delay = maxf(_shot_delay - delta, 0.0)
	_time_left -= delta
	_patrol_left -= delta
	if _time_left > 0.0:
		return false
	_time_left = THINK_INTERVAL
	var bridge: MatchNetworkBridge = _game._bridge
	if not bridge.has_baseline() or bridge.get_match_state().get("phase") != "running":
		_inputs.release()
		return false
	var own: Dictionary = bridge.get_replica_state(StringName(player_id))
	if own.is_empty() or own.get("dead", false) or own.get("extracted", false):
		_inputs.release()
		return false
	if not _playing:
		_playing = true
		print("BOT_PLAYING")
	if _scripted: _play_script(bridge, player_id, own)
	else: _play(bridge, player_id, own.position)
	return false

func _play_script(bridge: MatchNetworkBridge, player_id: String, own: Dictionary) -> void:
	if _script_reported: return
	var position: Vector2 = own.position
	if _script_start_ms == 0:
		_script_start_ms = Time.get_ticks_msec()
		_script_origin = position
		print("BOT_INPUT_SEQUENCE=A,D,SPACE,MOUSE_LEFT")
	var elapsed := Time.get_ticks_msec() - _script_start_ms
	_script_moved = _script_moved or absf(position.x - _script_origin.x) > 10.0
	_script_jumped = _script_jumped or own.get("velocity", Vector2.ZERO).y < -15.0
	if not _script_fired:
		for event in bridge.combat_replica.get_state().get("events", []):
			for pellet in event.get("pellets", []):
				if pellet.get("player_id") == player_id: _script_fired = true
	if elapsed >= 8000:
		_inputs.release()
		_script_reported = true
		print("BOT_RESULT=", JSON.stringify({"ok": _script_moved and _script_jumped and _script_fired,
			"moved": _script_moved, "jumped": _script_jumped, "shot": _script_fired}))
		return
	var cycle := elapsed % 1600
	_inputs.move(1.0 if cycle < 380 else (-1.0 if cycle >= 800 and cycle < 1180 else 0.0))
	_inputs.key(KEY_SPACE, cycle >= 420 and cycle < 640)
	var actor: Node2D = _game._actors.get(player_id)
	if is_instance_valid(actor):
		_inputs.aim(actor.get_global_transform_with_canvas().origin + Vector2(100, -24))
	_inputs.fire(cycle >= 500 and cycle < 780)

func _play(bridge: MatchNetworkBridge, player_id: String, position: Vector2) -> void:
	var room_id: String = _game._map_session_network.get_player_room(player_id)
	var closest := Vector2.ZERO
	var distance := FIRE_RANGE
	var others := bridge.get_replica_states()
	for id in others:
		if id == player_id or others[id].get("dead", false) or others[id].get("extracted", false):
			continue
		if _game._map_session_network.get_player_room(id) != room_id:
			continue
		var offset: Vector2 = others[id].position - position
		if offset.length() < distance:
			closest = offset
			distance = offset.length()
	if closest.is_zero_approx():
		if _patrol_left <= 0.0:
			_patrol_direction *= -1.0
			_patrol_left = 0.8
			_inputs.key(KEY_SPACE, true)
		else: _inputs.key(KEY_SPACE, false)
		_inputs.move(_patrol_direction)
		_inputs.fire(false)
		return
	var direction := signf(closest.x) if absf(closest.x) > 56.0 else 0.0
	_inputs.move(direction)
	_inputs.key(KEY_SPACE, false)
	var actor: Node2D = _game._actors.get(player_id)
	if is_instance_valid(actor):
		_inputs.aim(actor.get_global_transform_with_canvas().origin + closest)
	_inputs.fire(_shot_delay <= 0.0)
	if _shot_delay <= 0.0:
		_shot_delay = 1.0
