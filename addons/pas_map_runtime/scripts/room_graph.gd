extends RefCounted

## Each layout maps an exit ID to the ID of the arrival door in another room.
const LAYOUT_IDS := ["a", "b"]

static func validate(layouts: Variant, rooms: Array) -> PackedStringArray:
	if not layouts is Dictionary or layouts.size() != LAYOUT_IDS.size():
		return PackedStringArray(["Room layouts must contain a and b."])
	var door_rooms := {}
	var room_ids := {}
	for room in rooms:
		room_ids[room.id] = true
		for door in room.doors:
			if door_rooms.has(door.id):
				return PackedStringArray(["Duplicate layout door: " + String(door.id)])
			door_rooms[door.id] = room.id
		if _has_variant_doors(room.variants):
			return PackedStringArray(["Layout doors must stay outside structure variants."])
	for layout_id in LAYOUT_IDS:
		var links: Variant = layouts.get(layout_id)
		if not links is Dictionary or links.size() != door_rooms.size():
			return PackedStringArray(["Layout %s must connect every exit." % layout_id])
		var edges := {}
		for room_id in room_ids:
			edges[room_id] = []
		for exit_id in door_rooms:
			var arrival: Variant = links.get(exit_id)
			if not arrival is String or not door_rooms.has(arrival):
				return PackedStringArray(["Layout %s has an unknown entrance for %s." % [layout_id, exit_id]])
			var from_room: String = door_rooms[exit_id]
			var to_room: String = door_rooms[arrival]
			if from_room == to_room:
				return PackedStringArray(["Layout %s sends %s back to its own room." % [layout_id, exit_id]])
			edges[from_room].append(to_room)
		for room_id in room_ids:
			if not _reaches_every_room(room_id, edges):
				return PackedStringArray(["Layout %s isolates rooms from %s." % [layout_id, room_id]])
	if layouts.a == layouts.b:
		return PackedStringArray(["Layouts a and b must differ."])
	return PackedStringArray()

static func _has_variant_doors(variants: Array) -> bool:
	for variant in variants:
		if not variant.doors.is_empty() or _has_variant_doors(variant.variants):
			return true
	return false

static func _reaches_every_room(start: String, edges: Dictionary) -> bool:
	var pending := [start]
	var seen := {start: true}
	while not pending.is_empty():
		for target in edges[pending.pop_back()]:
			if seen.has(target):
				continue
			seen[target] = true
			pending.append(target)
	return seen.size() == edges.size()
