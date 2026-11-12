extends SceneTree

const Loader = preload("res://addons/pas_map_runtime/map_loader.gd")
const Session = preload("res://addons/pas_map_runtime/scripts/map_session.gd")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var failures := 0
	var expected := FileAccess.get_sha256("res://maps/packages/demo_map.pasmap")
	var host_loaded: Dictionary = Loader.load_map("demo_map", expected)
	var client_loaded: Dictionary = Loader.load_map("demo_map", expected)
	if not host_loaded.get("ok", false) or not client_loaded.get("ok", false):
		push_error("Cannot load a matching map on both peers")
		quit(1)
		return
	var host_map: Node2D = host_loaded.map
	var client_map: Node2D = client_loaded.map
	root.add_child(host_map)
	root.add_child(client_map)
	var host = Session.new()
	var client = Session.new()
	if not host.configure(host_map, 2718, true) or not client.configure(client_map, 0, false):
		push_error("Map session setup failed")
		quit(1)
		return
	if not host.set_player_room("player_1", "room_01"):
		push_error("Host could not assign the starting room")
		failures += 1
	if not host.start_match():
		push_error("Host could not start map routing")
		failures += 1
	var first: Dictionary = host.get_snapshot()
	if first.routes.size() != 2 or not client.apply_snapshot(first) \
			or client.get_player_room("player_1") != "room_01":
		push_error("Client did not accept initial door routes")
		failures += 1
	var floor_before: Dictionary = preload("res://addons/pas_map_runtime/scripts/safe_floor.gd").find_position(
		host_map.get_node("Room01"), Vector2(-136, 0))
	if not host.star_picked("star_01"):
		push_error("Host did not accept a star pickup")
		failures += 1
	var second: Dictionary = host.get_snapshot()
	var floor_after: Dictionary = preload("res://addons/pas_map_runtime/scripts/safe_floor.gd").find_position(
		host_map.get_node("Room01"), Vector2(-136, 0))
	if floor_before.is_empty() or floor_after.is_empty() \
			or floor_after.position.y >= floor_before.position.y:
		push_error("Structural bridge changed landing incorrectly")
		failures += 1
	if not client.apply_snapshot(second) or client.get_snapshot().stars_picked != 1 or \
		not client_map.get_node("Room01/BridgeReveal").visible:
		push_error("Client map event state diverged")
		failures += 1
	if client.apply_snapshot(first) or client.star_picked("star_02"):
		push_error("Client accepted stale state or acted as authority")
		failures += 1
	host_map.free()
	client_map.free()
	print("PASMAP_SESSION_RESULT: ", failures, " failures")
	quit(0 if failures == 0 else 1)
