extends SceneTree

const EdgeRooms = preload("res://addons/pas_map_runtime/map_edge_rooms.gd")
const MapRoot = preload("res://addons/pas_map_runtime/scripts/map_root.gd")
const Room = preload("res://addons/pas_map_runtime/scripts/room.gd")
const Door = preload("res://addons/pas_map_runtime/scripts/door.gd")
const Extraction = preload("res://addons/pas_map_runtime/scripts/extraction_point.gd")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var map: Node2D = MapRoot.new()
	root.add_child(map)
	for y in range(3):
		for x in range(3):
			var room: Node2D = Room.new()
			room.room_id = "room_%d_%d" % [x, y]
			room.name = room.room_id
			room.position = Vector2(x * 100, y * 100)
			map.add_child(room)
	var outer: Dictionary = EdgeRooms.find_room_ids(map)
	var ok := outer.size() == 8 and not outer.has("room_1_1")
	var middle: Node2D = map.get_node("room_1_1")
	var point := Area2D.new()
	point.set_script(Extraction)
	middle.add_child(point)
	var first: Node2D = map.get_node("room_0_0")
	var door := Marker2D.new()
	door.set_script(Door)
	door.door_id = "door_test"
	first.add_child(door)
	var reachable: Dictionary = EdgeRooms.find_reachable_room_ids(map,
		{"door_test": "room_1_1"})
	ok = ok and reachable.size() == 1 and reachable.has("room_0_0")
	reachable = EdgeRooms.find_reachable_room_ids(map, {"door_test": "room_0_0"})
	ok = ok and reachable.is_empty()
	map.free()
	print("PASMAP_OUTER_ROOMS: ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)
