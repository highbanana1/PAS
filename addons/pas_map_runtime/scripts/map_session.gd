extends RefCounted
class_name PASMapSession
const SafeFloor = preload("res://addons/pas_map_runtime/scripts/safe_floor.gd")

## Owns one match's door routing and structure state. Only the host calls
## start_match, star_picked and try_enter_door. Clients apply snapshots.
var _map: Node2D
var _authority: bool = false
var _rng := RandomNumberGenerator.new()
var _rooms := {}
var _doors := {}
var _variants := {}
var _routes := {}
var _layouts := {}
var _layout_id := ""
var _player_rooms := {}
var _arrival_contacts := {}
var _picked_stars := {}
var _stars_picked_count: int = 0
var _revision: int = 0
var _scripts_enabled := false
var _last_event := ""

func set_scripts_enabled(enabled: bool) -> void:
	_scripts_enabled = enabled

func configure(map_root: Node2D, seed: int, is_authority: bool) -> bool:
	if map_root == null or not map_root.has_method("get_rooms"): return false
	_map = map_root
	_authority = is_authority
	_rng.seed = seed
	_rooms.clear()
	_doors.clear()
	_variants.clear()
	_routes.clear()
	_layouts = map_root.room_layouts.duplicate(true)
	_layout_id = ""
	_player_rooms.clear()
	_arrival_contacts.clear()
	_picked_stars.clear()
	_stars_picked_count = 0
	_revision = 0
	_last_event = ""
	for room in _map.get_rooms():
		var room_id := String(room.get_room_id())
		if room_id.is_empty() or _rooms.has(room_id): return false
		_rooms[room_id] = room
		for node in room.find_children("*", "Marker2D", true, false):
			if not node.has_method("get_door_id"): continue
			var door_id := String(node.get_door_id())
			if door_id.is_empty() or _doors.has(door_id): return false
			_doors[door_id] = {"node": node, "room_id": room_id}
		for node in room.find_children("*", "Node2D", true, false):
			if not node is PASMapVariant: continue
			if node.variant_id.is_empty() or _variants.has(node.variant_id): return false
			_variants[node.variant_id] = node
	return not _rooms.is_empty()

func start_match() -> bool:
	if not _authority or _map == null or _revision != 0: return false
	if _scripts_enabled and not _map.activate_custom_scripts(): return false
	if _layouts.is_empty():
		_map.apply_event("match_start", 0, _rng, _reroll_routes, true)
	else:
		_select_layout("a")
		_map.apply_event("match_start", 0, _rng, _keep_layout, true)
	_revision = 1
	_last_event = "match_start"
	return true

func star_picked(star_id: String) -> bool:
	if not _authority or _revision == 0 or star_id.is_empty() or _picked_stars.has(star_id):
		return false
	_picked_stars[star_id] = true
	_stars_picked_count = _picked_stars.size()
	if _layouts.is_empty():
		_map.apply_event("star_pickup", _stars_picked_count, _rng, _reroll_routes, true)
	else:
		var actions: PackedStringArray = _map.apply_event(
			"star_pickup", _stars_picked_count, _rng, _keep_layout, true)
		if actions.has("reroll_doors"):
			_select_layout("b" if _layout_id == "a" else "a")
	_revision += 1
	_last_event = "star_pickup"
	return true

func set_player_room(player_id: String, room_id: String) -> bool:
	if not _authority or player_id.is_empty() or not _rooms.has(room_id): return false
	_player_rooms[player_id] = room_id
	_arrival_contacts.erase(player_id)
	return true

func get_player_room(player_id: String) -> String:
	return String(_player_rooms.get(player_id, ""))

func apply_player_room(player_id: String, room_id: String) -> void:
	if not _authority and _rooms.has(room_id): _player_rooms[player_id] = room_id

## A touch door used as an entrance re-arms after the player leaves its radius.
func update_door_contact(player_id: String, actor_position: Vector2, radius: float) -> void:
	if not _arrival_contacts.has(player_id): return
	var door: Marker2D = _doors[_arrival_contacts[player_id]].node
	if actor_position.distance_to(door.global_position) > radius:
		_arrival_contacts.erase(player_id)

func try_enter_door(player_id: String, door_id: String, actor_position: Vector2) -> Dictionary:
	if not _authority or not _player_rooms.has(player_id) or not _doors.has(door_id):
		return {"ok": false, "error": "Unknown player or door."}
	var entry: Dictionary = _doors[door_id]
	var door: Marker2D = entry.node
	if _arrival_contacts.get(player_id) == door_id:
		return {"ok": false, "error": "Leave the arrival door before re-entering."}
	if entry.room_id != _player_rooms[player_id] or \
		actor_position.distance_to(door.global_position) > 40.0:
		return {"ok": false, "error": "Player is not at this door."}
	var destination := String(_routes.get(door_id, ""))
	if not _rooms.has(destination): return {"ok": false, "error": "Door has no route."}
	var room: Node = _rooms[destination]
	var preferred := actor_position
	var arrival: Marker2D
	if not _layout_id.is_empty():
		var arrival_id: String = _layouts[_layout_id][door_id]
		arrival = _doors[arrival_id].node
		preferred = arrival.global_position
	var landing: Dictionary = SafeFloor.find_position(room, preferred)
	if landing.is_empty(): return {"ok": false, "error": "Destination has no walkable floor."}
	_player_rooms[player_id] = destination
	_arrival_contacts.erase(player_id)
	if arrival != null and arrival.activation_mode == 1:
		_arrival_contacts[player_id] = String(arrival.get_door_id())
	_map.dispatch_room_enter(player_id, destination, true)
	return {"ok": true, "room_id": destination, "position": landing.position,
		"revision": _revision}

func get_snapshot() -> Dictionary:
	var variants := {}
	for variant_id in _variants:
		variants[variant_id] = bool(_variants[variant_id].visible)
	return {"map_id": String(_map.map_id) if _map != null else "",
		"revision": _revision, "routes": _routes.duplicate(true),
		"variants": variants, "stars_picked": _stars_picked_count,
		"event_name": _last_event, "player_rooms": _player_rooms.duplicate(true),
		"layout_id": _layout_id}

func apply_snapshot(snapshot: Dictionary) -> bool:
	if _authority or _map == null or String(snapshot.get("map_id", "")) != String(_map.map_id):
		return false
	var revision := int(snapshot.get("revision", 0))
	var stars_picked := int(snapshot.get("stars_picked", -1))
	var routes = snapshot.get("routes", null)
	var variants = snapshot.get("variants", null)
	var player_rooms = snapshot.get("player_rooms", {})
	var layout_id := String(snapshot.get("layout_id", ""))
	var event_name := String(snapshot.get("event_name", ""))
	if revision <= _revision or stars_picked < 0 or stars_picked > 256 or \
			not routes is Dictionary or not variants is Dictionary \
			or not player_rooms is Dictionary:
		return false
	if routes.size() != _doors.size() or variants.size() != _variants.size(): return false
	if _layouts.is_empty():
		if not layout_id.is_empty(): return false
	elif not _layouts.has(layout_id) or routes != _room_routes(layout_id):
		return false
	for door_id in _doors:
		if not routes.has(door_id) or not _rooms.has(String(routes[door_id])): return false
	for variant_id in _variants:
		if not variants.has(variant_id) or not variants[variant_id] is bool: return false
	for player_id in player_rooms:
		if not _rooms.has(String(player_rooms[player_id])): return false
	if not event_name in ["", "match_start", "star_pickup"]: return false
	if _scripts_enabled and _revision == 0 and not _map.activate_custom_scripts(): return false
	var previous_revision := _revision
	_routes = routes.duplicate(true)
	_layout_id = layout_id
	_player_rooms = player_rooms.duplicate(true)
	for variant_id in _variants:
		_variants[variant_id].set_active(variants[variant_id])
	_revision = revision
	_stars_picked_count = stars_picked
	_last_event = event_name
	if _scripts_enabled and ((previous_revision == 0 and revision == 1)
			or previous_revision > 0):
		_map.dispatch_client_event(event_name, stars_picked)
	return true

func _reroll_routes() -> void:
	var ids: Array = _doors.keys()
	ids.sort()
	for door_id in ids:
		var door: Node = _doors[door_id].node
		var choices: PackedStringArray = door.destination_room_ids
		var other_rooms := PackedStringArray()
		for choice in choices:
			if choice != String(_doors[door_id].room_id): other_rooms.append(choice)
		if other_rooms.is_empty(): other_rooms = choices
		if other_rooms.is_empty(): continue
		_routes[door_id] = other_rooms[_rng.randi_range(0, other_rooms.size() - 1)]

func _keep_layout() -> void:
	pass

func _select_layout(layout_id: String) -> void:
	_routes = _room_routes(layout_id)
	_layout_id = layout_id

func _room_routes(layout_id: String) -> Dictionary:
	var routes := {}
	var links: Dictionary = _layouts[layout_id]
	for exit_id in links:
		routes[exit_id] = _doors[links[exit_id]].room_id
	return routes
