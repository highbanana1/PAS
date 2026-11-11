@tool
extends RefCounted

const Spawn = preload("res://addons/pas_map_runtime/scripts/player_spawn.gd")
const EnemySpawn = preload("res://addons/pas_map_runtime/scripts/enemy_spawn.gd")
const EdgeRooms = preload("res://addons/pas_map_runtime/map_edge_rooms.gd")
const Extraction = preload("res://addons/pas_map_runtime/scripts/extraction_point.gd")

static func validate_map(map_root: Node) -> PackedStringArray:
	var errors := PackedStringArray()
	if map_root == null or not map_root.has_method("get_rooms"):
		errors.append("Open a PAS map scene before validating.")
		return errors
	if String(map_root.get("map_id")).strip_edges().is_empty():
		errors.append("Map ID is empty.")
	var rooms: Array[Node] = map_root.get_rooms()
	if rooms.is_empty(): errors.append("Map has no rooms.")
	var room_ids := {}
	var door_ids := {}
	var star_ids := {}
	var enemy_spawn_ids := {}
	var variant_ids := {}
	for room in rooms:
		var room_id := String(room.get_room_id()).strip_edges()
		if room_id.is_empty() or room_ids.has(room_id):
			errors.append("Room ID is empty or duplicated: %s" % room_id)
		room_ids[room_id] = true
		var layers := room.find_children("*", "TileMapLayer", true, false)
		if layers.is_empty():
			errors.append("%s needs a TileMapLayer." % room_id)
		elif layers[0].tile_set == null:
			errors.append("%s has no TileSet on its first TileMapLayer." % room_id)
		var safe_points: Array[Node] = room.find_children("*", "Marker2D", true, false).filter(
			func(node: Node) -> bool: return node.is_in_group("safe_point"))
		if safe_points.is_empty(): errors.append("%s needs a safe point." % room_id)
		for star in room.find_children("*", "Node2D", true, false):
			if not star.is_in_group("map_star"): continue
			var star_id := String(star.get("network_entity_id")) if star.is_in_group("network_star") else String(star.get("star_id"))
			if star_id.is_empty() or star_ids.has(star_id):
				errors.append("Star ID is empty or duplicated: %s" % star_id)
			star_ids[star_id] = true
		for marker in room.find_children("*", "Marker2D", true, false):
			if marker.get_script() != EnemySpawn: continue
			var enemy_id := String(marker.spawn_id)
			if enemy_id.is_empty() or enemy_spawn_ids.has(enemy_id):
				errors.append("Enemy spawn ID is empty or duplicated: %s" % enemy_id)
			enemy_spawn_ids[enemy_id] = true
		for variant in room.find_children("*", "Node2D", true, false):
			if not variant is PASMapVariant: continue
			if variant.variant_id.is_empty() or variant_ids.has(variant.variant_id):
				errors.append("Variant ID is empty or duplicated: %s" % variant.variant_id)
			variant_ids[variant.variant_id] = true
	for room in rooms:
		for node in room.find_children("*", "Marker2D", true, false):
			if not node.has_method("get_door_id"): continue
			var door_id := String(node.get_door_id())
			if door_id.is_empty() or door_ids.has(door_id):
				errors.append("Door ID is empty or duplicated: %s" % door_id)
			door_ids[door_id] = true
			var destinations: PackedStringArray = node.get("destination_room_ids")
			if destinations.is_empty(): errors.append("%s has no door destinations." % node.name)
			for destination in destinations:
				if not room_ids.has(destination):
					errors.append("%s points to missing room %s." % [node.name, destination])
	for rule in map_root.event_rules:
		if rule == null:
			errors.append("Map has an empty event rule.")
		elif rule.action == "activate_variant" or rule.action == "deactivate_variant":
			if not variant_ids.has(rule.variant_id):
				errors.append("Event rule points to missing variant %s." % rule.variant_id)
	return errors

## Publishing a map for a 16-seat match requires 16 candidates, four candidate
## stars (the maximum opening quota), and at least one extraction point.
## Keeping this separate from validate_map permits room-by-room drafts/tests.
static func validate_network_ready(map_root: Node) -> PackedStringArray:
	var errors := validate_map(map_root)
	if map_root == null or not map_root.has_method("get_rooms"):
		return errors
	var seats := {}
	var outer_rooms: Dictionary = EdgeRooms.find_room_ids(map_root)
	var outer_count := 0
	var point_ids := {}
	var star_count := 0
	var point_count := 0
	for room in map_root.get_rooms():
		var room_spawns: Array[Node] = []
		for node in room.find_children("*", "Marker2D", true, false):
			if node.get_script() != Spawn: continue
			if seats.has(node.seat):
				errors.append("Player seat %d is duplicated." % node.seat)
			seats[node.seat] = true
			if outer_rooms.has(String(room.get_room_id())): outer_count += 1
			for other in room_spawns:
				if node.global_position.distance_to(other.global_position) < 16.0:
					errors.append("Player spawns are too close in %s." % room.get_room_id())
			room_spawns.append(node)
		for node in room.find_children("*", "Node2D", true, false):
			if node.is_in_group("map_star"): star_count += 1
		for node in room.find_children("*", "Area2D", true, false):
			if node.get_script() != Extraction and not node.is_in_group("table"): continue
			point_count += 1
			var point_id := String(node.get("network_entity_id")) if node.is_in_group("table") else String(node.point_id)
			if point_id.is_empty() or point_ids.has(point_id):
				errors.append("Extraction point ID is empty or duplicated: %s" % point_id)
			point_ids[point_id] = true
			if node.extraction_radius <= 0.0:
				errors.append("Extraction point radius must be positive.")
	if seats.size() < 16: errors.append("A 16-seat map needs at least 16 spawn candidates.")
	if outer_count < 16: errors.append("Outer rooms need at least 16 spawn candidates.")
	if star_count < 4: errors.append("A 16-seat map needs at least four candidate stars.")
	if point_count < 1: errors.append("Map needs at least one extraction point.")
	return errors
