extends RefCounted

const Catalog = preload("res://addons/pas_map_runtime/map_catalog.gd")
const Package = preload("res://addons/pas_map_runtime/map_package.gd")
const Spawn = preload("res://addons/pas_map_runtime/scripts/player_spawn.gd")

## The returned map is detached. The caller owns it and chooses when to mount
## it, bind MatchNetworkBridge, and spawn actors. Loading never starts a match.
static func load_map(map_id: String, sha256: String = "") -> Dictionary:
	var entry: Dictionary = Catalog.resolve(map_id, sha256)
	if not entry.get("ok", false): return entry
	var inspected: Dictionary = Package.inspect(String(entry.path))
	if not inspected.get("ok", false): return inspected
	if inspected.sha256 != entry.sha256:
		return {"ok": false, "error": "Map content changed after catalog lookup."}
	var built: Dictionary = Package.instantiate_data(inspected.data)
	if not built.get("ok", false): return built
	var map: Node = built.map
	var spawns := {}
	for room in map.get_rooms():
		for marker in room.find_children("*", "Marker2D", true, false):
			if marker.get_script() != Spawn: continue
			spawns[int(marker.seat)] = {"room_id": String(room.get_room_id()),
				"position": marker.global_position}
	if spawns.size() != 16:
		map.free()
		return {"ok": false, "error": "Loaded map does not provide 16 player seats."}
	return {"ok": true, "map": map, "map_id": inspected.map_id,
		"version": inspected.version, "sha256": inspected.sha256, "spawns": spawns}
