extends RefCounted

## Rooms touching the outside of the map's overall tile bounds are perimeter rooms.
static func find_room_ids(map: Node) -> Dictionary:
	var entries: Array[Dictionary] = []
	var outer := Rect2()
	for room in map.get_rooms():
		var bounds := _bounds(room)
		entries.append({"id": String(room.get_room_id()), "bounds": bounds})
		outer = bounds if entries.size() == 1 else outer.merge(bounds)
	var result := {}
	for entry in entries:
		var bounds: Rect2 = entry.bounds
		if is_equal_approx(bounds.position.x, outer.position.x) \
				or is_equal_approx(bounds.end.x, outer.end.x) \
				or is_equal_approx(bounds.position.y, outer.position.y) \
				or is_equal_approx(bounds.end.y, outer.end.y):
			result[entry.id] = true
	return result

## A changing door route can strand a perimeter room. Prefer rooms from which
## the current directed routes can reach any extraction point.
static func find_reachable_room_ids(map: Node, routes: Dictionary) -> Dictionary:
	var perimeter := find_room_ids(map)
	if routes.is_empty(): return perimeter
	var incoming := {}
	var reachable := {}
	for room in map.get_rooms():
		var room_id := String(room.get_room_id())
		for point in room.find_children("*", "Area2D", true, false):
			if point is PASExtractionPoint or point.is_in_group("extraction_point"):
				reachable[room_id] = true
		for door in room.find_children("*", "Marker2D", true, false):
			if not door.has_method("get_door_id"): continue
			var destination := String(routes.get(String(door.get_door_id()), ""))
			if not destination.is_empty():
				if not incoming.has(destination): incoming[destination] = []
				incoming[destination].append(room_id)
	var queue: Array = reachable.keys()
	while not queue.is_empty():
		var destination: String = queue.pop_front()
		for origin in incoming.get(destination, []):
			if reachable.has(origin): continue
			reachable[origin] = true
			queue.append(origin)
	var result := {}
	for room_id in perimeter:
		if reachable.has(room_id): result[room_id] = true
	return result

static func _bounds(room: Node2D) -> Rect2:
	var result := Rect2(room.global_position, Vector2.ONE)
	var found := false
	for layer_node in room.find_children("*", "TileMapLayer", true, false):
		var layer := layer_node as TileMapLayer
		if layer.tile_set == null: continue
		var used: Rect2i = layer.get_used_rect()
		if used.size == Vector2i.ZERO: continue
		var size := Vector2(layer.tile_set.tile_size)
		var a: Vector2 = layer.to_global(Vector2(used.position) * size)
		var b: Vector2 = layer.to_global(Vector2(used.end) * size)
		var bounds := Rect2(a.min(b), (b - a).abs())
		result = bounds if not found else result.merge(bounds)
		found = true
	return result
