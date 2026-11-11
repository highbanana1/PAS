extends RefCounted

const Catalog = preload("res://addons/pas_map_runtime/map_catalog.gd")
const Package = preload("res://addons/pas_map_runtime/map_package.gd")
const Spawn = preload("res://addons/pas_map_runtime/scripts/player_spawn.gd")
const EdgeRooms = preload("res://addons/pas_map_runtime/map_edge_rooms.gd")

## The returned map is detached. The caller owns it and chooses when to mount
## it, bind MatchNetworkBridge, and spawn actors. Loading never starts a match.
static func load_map(map_id: String, sha256: String = "", match_seed: int = 0) -> Dictionary:
	var entry: Dictionary = Catalog.resolve(map_id, sha256)
	if not entry.get("ok", false): return entry
	var inspected: Dictionary = Package.inspect(String(entry.path))
	if not inspected.get("ok", false): return inspected
	if inspected.sha256 != entry.sha256:
		return {"ok": false, "error": "Map content changed after catalog lookup."}
	var built: Dictionary = Package.instantiate_data(inspected.data)
	if not built.get("ok", false): return built
	var map: Node = built.map
	var candidates: Array[Dictionary] = spawn_candidates(map)
	var outer_rooms: Dictionary = EdgeRooms.find_room_ids(map)
	if candidates.size() < 16:
		map.free()
		return {"ok": false, "error": "Outer rooms need at least 16 spawn candidates."}
	var spawns := assign_spawns(candidates, match_seed)
	return {"ok": true, "map": map, "map_id": inspected.map_id,
		"version": inspected.version, "sha256": inspected.sha256,
		"spawns": spawns, "spawn_candidates": candidates, "outer_rooms": outer_rooms}

## Route changes are host decisions. If fewer than sixteen reachable perimeter
## markers remain, retain the other perimeter markers as a capacity fallback.
static func spawn_candidates(map: Node, routes: Dictionary = {}) -> Array[Dictionary]:
	var outer_rooms: Dictionary = EdgeRooms.find_room_ids(map)
	var reachable: Dictionary = EdgeRooms.find_reachable_room_ids(map, routes)
	var preferred: Array[Dictionary] = []
	var fallback: Array[Dictionary] = []
	for room in map.get_rooms():
		var room_id := String(room.get_room_id())
		if not outer_rooms.has(room_id): continue
		for marker in room.find_children("*", "Marker2D", true, false):
			if marker.get_script() != Spawn: continue
			var entry := {"room_id": room_id, "position": marker.global_position,
				"candidate_id": int(marker.seat)}
			if reachable.has(room_id): preferred.append(entry)
			else: fallback.append(entry)
	if preferred.size() >= 16: return preferred
	preferred.append_array(fallback)
	return preferred

## Every peer uses the same match epoch so the chosen locations agree without RPCs.
static func assign_spawns(candidates: Array[Dictionary], match_seed: int) -> Dictionary:
	var pool: Array[Dictionary] = candidates.duplicate()
	var random := RandomNumberGenerator.new()
	random.seed = match_seed
	var seats := {}
	for seat in range(1, 17):
		if pool.is_empty(): break
		var selected: Dictionary = pool.pop_at(random.randi_range(0, pool.size() - 1))
		seats[seat] = {"room_id": selected.room_id, "position": selected.position,
			"candidate_id": selected.candidate_id}
	return seats
