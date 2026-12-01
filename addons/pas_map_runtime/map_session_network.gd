class_name PASMapSessionNetwork
extends Node

## Host-authoritative door routes and structural events for an imported map.
## Clients receive the resulting state; neither randomize routes nor teleport
## themselves. The host validates a door request against its live actor.
signal state_applied(snapshot: Dictionary)
signal player_travelled(player_id: String, room_id: String, position: Vector2)

const Logic = preload("res://addons/pas_map_runtime/scripts/map_session.gd")
const SERVER_ID := 1
const DOOR_RANGE := 40.0
const PLATFORM_UPDATE_TICKS := 6

var _session: NetworkSession
var _bridge: MatchNetworkBridge
var _map: Node2D
var _logic: PASMapSession
var _actor_resolver: Callable
var _pending_snapshot: Dictionary = {}
var _platforms: Dictionary = {}
var _last_platform_sent_tick := -PLATFORM_UPDATE_TICKS
var _last_platform_received_tick := -1
var _platform_update_count := 0
var _scripts_enabled := false
var _next_touch_ms: Dictionary = {}

func set_scripts_enabled(enabled: bool) -> void:
	_scripts_enabled = enabled
	if _logic != null: _logic.set_scripts_enabled(enabled)

func configure(session: NetworkSession, bridge: MatchNetworkBridge,
		map_root: Node2D, actor_resolver: Callable = Callable()) -> bool:
	if session == null or bridge == null or map_root == null: return false
	_session = session
	_bridge = bridge
	_map = map_root
	_actor_resolver = actor_resolver
	_logic = Logic.new()
	_logic.set_scripts_enabled(_scripts_enabled)
	_platforms.clear()
	for node in map_root.find_children("*", "AnimatableBody2D", true, false):
		if node is PASMovingPlatform:
			_platforms[String(map_root.get_path_to(node))] = node
	_last_platform_sent_tick = -PLATFORM_UPDATE_TICKS
	_last_platform_received_tick = -1
	_platform_update_count = 0
	_next_touch_ms.clear()
	var seed := int(Time.get_ticks_usec()) if session.is_host() else 0
	if not _logic.configure(map_root, seed, session.is_host()): return false
	if not session.is_host() and not _pending_snapshot.is_empty():
		_apply_snapshot(_pending_snapshot)
		_pending_snapshot.clear()
	return true

func reset_map() -> void:
	_map = null
	_logic = null
	_pending_snapshot.clear()
	_platforms.clear()
	_last_platform_received_tick = -1
	_platform_update_count = 0
	_next_touch_ms.clear()

func get_platform_update_count() -> int:
	return _platform_update_count

func poll_platforms() -> void:
	if _session == null or not _session.is_host() or _map == null \
			or _platforms.is_empty() \
			or String(_bridge.get_match_state().get("phase", "")) != "running":
		return
	var tick: int = _bridge.get_authority().get_tick()
	if tick - _last_platform_sent_tick < PLATFORM_UPDATE_TICKS: return
	_last_platform_sent_tick = tick
	for peer_id in multiplayer.get_peers():
		if not _session.get_identity_for_peer(peer_id).is_empty():
			_send_platforms(peer_id, tick)

func _send_platforms(peer_id: int, tick: int) -> void:
	var positions := {}
	for path in _platforms:
		positions[path] = _platforms[path].position
	_rpc_platforms.rpc_id(peer_id, String(_map.map_id), tick, positions)

func is_configured() -> bool:
	return _logic != null and _map != null

func get_snapshot() -> Dictionary:
	return _logic.get_snapshot() if _logic != null else {}

func start_match() -> bool:
	if _session == null or not _session.is_host() or _logic == null \
			or String(_bridge.get_match_state().get("phase", "")) != "running" \
			or not _logic.start_match():
		return false
	_broadcast()
	return true

func set_player_room(player_id: String, room_id: String,
		broadcast: bool = true) -> bool:
	if _session == null or not _session.is_host() or _logic == null \
			or not _logic.set_player_room(player_id, room_id): return false
	if broadcast and int(_logic.get_snapshot().get("revision", 0)) > 0:
		_rpc_room_assigned.rpc(player_id, room_id)
	return true

func get_player_room(player_id: String) -> String:
	return _logic.get_player_room(player_id) if _logic != null else ""

func announce_player_room(player_id: String, room_id: String, position: Vector2) -> void:
	if _session == null or not _session.is_host(): return
	player_travelled.emit(player_id, room_id, position)
	_rpc_travelled.rpc(player_id, room_id, position)

@rpc("authority", "call_remote", "reliable", 3)
func _rpc_room_assigned(player_id: String, room_id: String) -> void:
	if _session == null or _session.is_host() or _logic == null \
			or multiplayer.get_remote_sender_id() != SERVER_ID: return
	_logic.apply_player_room(player_id, room_id)

## Called on the host after its extraction authority accepts a pickup.
func star_picked(star_id: String) -> bool:
	if _session == null or not _session.is_host() or _logic == null \
			or not _logic.star_picked(star_id):
		return false
	_broadcast()
	return true

func poll_star_events() -> void:
	if _session == null or not _session.is_host() or _logic == null \
			or int(_logic.get_snapshot().get("revision", 0)) == 0:
		return
	var stars: Dictionary = _bridge.get_extraction_state().get("stars", {})
	for star_id in stars:
		var state: Dictionary = stars[star_id]
		if String(state.get("state", "FREE")) != "FREE":
			star_picked(String(star_id))

func send_current_state(peer_id: int) -> bool:
	if _session == null or not _session.is_host() or _logic == null \
			or peer_id <= SERVER_ID or _session.get_identity_for_peer(peer_id).is_empty():
		return false
	var state := _logic.get_snapshot()
	if int(state.get("revision", 0)) <= 0: return false
	_rpc_snapshot.rpc_id(peer_id, state)
	if not _platforms.is_empty():
		_send_platforms(peer_id, _bridge.get_authority().get_tick())
	return true

@rpc("authority", "call_remote", "unreliable_ordered", 2)
func _rpc_platforms(map_id: String, tick: int, positions: Dictionary) -> void:
	if _session == null or _session.is_host() or _map == null \
			or multiplayer.get_remote_sender_id() != SERVER_ID \
			or map_id != String(_map.map_id) or tick <= _last_platform_received_tick:
		return
	_last_platform_received_tick = tick
	_platform_update_count += 1
	for path in positions:
		var platform: PASMovingPlatform = _platforms.get(String(path)) as PASMovingPlatform
		if is_instance_valid(platform) and positions[path] is Vector2:
			platform.apply_network_target(positions[path])

## Called from local F input. The host still checks the authoritative actor
## position and current room before any movement is committed.
func request_nearby_door(player_id: String, actor_position: Vector2) -> bool:
	if _session == null or _logic == null or _map == null: return false
	var nearest_id := ""
	var nearest_distance := DOOR_RANGE
	var current_room := get_player_room(player_id) if _session.is_host() else ""
	for node in _map.find_children("*", "Marker2D", true, false):
		if not node.has_method("get_door_id") or node.activation_mode != 0: continue
		if not _session.is_host() and not node.is_visible_in_tree(): continue
		if not current_room.is_empty() and String(node.get_parent().get_room_id()) != current_room: continue
		var distance := actor_position.distance_to(node.global_position)
		if distance <= nearest_distance:
			nearest_distance = distance
			nearest_id = String(node.get_door_id())
	if nearest_id.is_empty(): return false
	if _session.is_host():
		return _try_enter(player_id, nearest_id)
	_rpc_door.rpc_id(SERVER_ID, nearest_id)
	return true

func poll_touch_doors() -> void:
	if _session == null or not _session.is_host() or _map == null or _logic == null or _bridge == null \
			or String(_bridge.get_match_state().get("phase", "")) != "running": return
	for player_id: StringName in _bridge.get_authority().get_player_ids():
		var key := String(player_id)
		var actor: Node2D = _actor_resolver.call(key) as Node2D
		if not is_instance_valid(actor): continue
		_logic.update_door_contact(key, actor.global_position, 18.0)
		if Time.get_ticks_msec() < int(_next_touch_ms.get(key, 0)): continue
		var current_room := get_player_room(key)
		for door in _map.find_children("*", "Marker2D", true, false):
			if not door.has_method("get_door_id") or door.activation_mode != 1: continue
			if String(door.get_parent().get_room_id()) != current_room: continue
			if actor.global_position.distance_to(door.global_position) > 18.0: continue
			if _try_enter(key, String(door.get_door_id()), true):
				_next_touch_ms[key] = Time.get_ticks_msec() + 800
				break

@rpc("any_peer", "call_remote", "reliable", 3)
func _rpc_snapshot(snapshot: Dictionary) -> void:
	if _session == null or _session.is_host() or multiplayer.get_remote_sender_id() != SERVER_ID:
		return
	if _logic == null:
		if int(snapshot.get("revision", 0)) > int(_pending_snapshot.get("revision", 0)):
			_pending_snapshot = snapshot.duplicate(true)
		return
	_apply_snapshot(snapshot)

@rpc("any_peer", "call_remote", "reliable", 3)
func _rpc_door(door_id: String) -> void:
	if _session == null or not _session.is_host() or door_id.is_empty(): return
	var sender := multiplayer.get_remote_sender_id()
	var player_id := String(_session.get_player_id_for_peer(sender))
	if player_id.is_empty(): return
	_try_enter(player_id, door_id)

@rpc("any_peer", "call_remote", "reliable", 3)
func _rpc_travelled(player_id: String, room_id: String, position: Vector2) -> void:
	if _session == null or _session.is_host() or multiplayer.get_remote_sender_id() != SERVER_ID:
		return
	if not position.is_finite(): return
	if _logic != null: _logic.apply_player_room(player_id, room_id)
	if _scripts_enabled and _logic != null and _map.activate_custom_scripts():
		_map.dispatch_room_enter(player_id, room_id, false)
	if player_id == String(_session.get_local_identity().get("player_id", "")):
		player_travelled.emit(player_id, room_id, position)

func _try_enter(player_id: String, door_id: String, by_touch: bool = false) -> bool:
	if _logic == null or not _actor_resolver.is_valid() \
			or String(_bridge.get_match_state().get("phase", "")) != "running":
		return false
	var actor: Node2D = _actor_resolver.call(player_id) as Node2D
	if not is_instance_valid(actor): return false
	var player: Dictionary = _bridge.get_authority().get_snapshot(StringName(player_id))
	if bool(player.get("dead", true)) or bool(player.get("extracted", false)):
		return false
	var allowed := false
	for door in _map.find_children("*", "Marker2D", true, false):
		if door.has_method("get_door_id") and String(door.get_door_id()) == door_id:
			allowed = door.activation_mode == (1 if by_touch else 0)
			break
	if not allowed: return false
	var result: Dictionary = _logic.try_enter_door(player_id, door_id, actor.global_position)
	if not result.get("ok", false): return false
	actor.global_position = result.position
	actor.set_meta("pas_last_safe_floor", result.position)
	if actor is CharacterBody2D: (actor as CharacterBody2D).velocity = Vector2.ZERO
	if actor.get("spawn_position") != null: actor.set("spawn_position", result.position)
	player_travelled.emit(player_id, String(result.room_id), result.position)
	_rpc_travelled.rpc(player_id, String(result.room_id), result.position)
	return true

func _apply_snapshot(snapshot: Dictionary) -> void:
	if _logic.apply_snapshot(snapshot): state_applied.emit(_logic.get_snapshot())

func _broadcast() -> void:
	if _session == null or not _session.is_host(): return
	var snapshot := _logic.get_snapshot()
	state_applied.emit(snapshot)
	for peer_id in multiplayer.get_peers():
		if not _session.get_identity_for_peer(peer_id).is_empty():
			_rpc_snapshot.rpc_id(peer_id, snapshot)
