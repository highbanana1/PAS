extends SceneTree

const Package = preload("res://addons/pas_map_runtime/map_package.gd")
const Session = preload("res://addons/pas_map_runtime/scripts/map_session.gd")
const DEMO := "res://maps/packages/dynamic_room_demo.pasmap"

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var inspected := Package.inspect(DEMO)
	if not _check(inspected.get("ok", false) and inspected.get("rooms") == 4, str(inspected.get("error", ""))):
		return
	var data: Dictionary = inspected.data
	var broken := data.duplicate(true)
	broken.room_layouts.b.r1_right = "missing_door"
	if not _check(not Package.validate_data(broken).is_empty(), "A missing entrance must fail validation."):
		return
	broken = data.duplicate(true)
	broken.room_layouts.b.merge({
		"r1_left": "r2_right", "r1_right": "r2_left", "r2_left": "r1_right", "r2_right": "r1_left",
		"r3_left": "r4_right", "r3_right": "r4_left", "r4_left": "r3_right", "r4_right": "r3_left"
	}, true)
	if not _check("isolates rooms" in "\n".join(Package.validate_data(broken)), "A disconnected layout must fail validation."):
		return
	var host_load := Package.instantiate_data(data)
	var client_load := Package.instantiate_data(data)
	if not _check(host_load.ok and client_load.ok, str(host_load.get("errors", []))):
		return
	root.add_child(host_load.map)
	root.add_child(client_load.map)
	var round_trip := "user://room_layout_round_trip_%d.pasmap" % OS.get_process_id()
	var exported := Package.export_scene(host_load.map, round_trip)
	if not _check(exported.ok, str(exported.get("errors", []))):
		return
	var reopened := Package.inspect(round_trip)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(round_trip))
	if not _check(reopened.ok and reopened.data.room_layouts == data.room_layouts,
			"The exported map must retain both complete layouts."):
		return
	var host := Session.new()
	var client := Session.new()
	if not _check(host.configure(host_load.map, 1, true) and client.configure(client_load.map, 2, false)
			and host.start_match(), "Could not start the authoritative layout."):
		return
	var opening := host.get_snapshot()
	var exit: Marker2D = host_load.map.get_node("Room01/Door_right")
	var entrance_a: Marker2D = host_load.map.get_node("Room02/Door_left")
	var entrance_b: Marker2D = host_load.map.get_node("Room04/Door_left")
	if not _check(client.apply_snapshot(opening) and _travel(host, exit, entrance_a, "room_02"),
			"Layout A must land at the room 2 entrance."):
		return
	if not _check(not host.try_enter_door("p1", "r2_left", entrance_a.global_position).ok,
			"A touch entrance must wait until the arriving player has left it."):
		return
	host.update_door_contact("p1", entrance_a.global_position + Vector2(30, 0), 18)
	if not _check(host.try_enter_door("p1", "r2_left", entrance_a.global_position).ok,
			"The touch entrance must work again after leaving its radius."):
		return
	for i in range(100):
		var expected := "b" if i % 2 == 0 else "a"
		if not _check(host.star_picked("test_star_%d" % i), "Host rejected a unique pickup."):
			return
		var snapshot := host.get_snapshot()
		if not _check(snapshot.layout_id == expected and client.apply_snapshot(snapshot)
				and client.get_snapshot().routes == snapshot.routes, "Layout diverged at switch %d." % i):
			return
		if not _check(_travel(host, exit, entrance_b if expected == "b" else entrance_a,
				"room_04" if expected == "b" else "room_02"), "The same exit missed its selected entrance."):
			return
	if not _check(not client.apply_snapshot(opening), "The client accepted an obsolete layout."):
		return
	print("DYNAMIC_ROOM_LAYOUTS=PASS switches=100 rooms=4")
	quit(0)

func _travel(host: RefCounted, exit: Marker2D, entrance: Marker2D, destination: String) -> bool:
	if not host.set_player_room("p1", "room_01"): return false
	var trip: Dictionary = host.try_enter_door("p1", "r1_right", exit.global_position)
	return trip.ok and trip.room_id == destination and trip.position.distance_to(entrance.global_position) <= 24

func _check(condition: bool, detail: String) -> bool:
	if not condition:
		push_error(detail)
		quit(1)
	return condition
