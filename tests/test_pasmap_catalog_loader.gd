extends SceneTree

const Catalog = preload("res://addons/pas_map_runtime/map_catalog.gd")
const Package = preload("res://addons/pas_map_runtime/map_package.gd")
const Loader = preload("res://addons/pas_map_runtime/map_loader.gd")
const Bridge = preload("res://scene/script/network/match_network_bridge.gd")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var failures := 0
	var source := "res://maps/packages/demo_map.pasmap"
	var expected := FileAccess.get_sha256(source)
	var entry: Dictionary = Catalog.resolve("demo_map", expected)
	if not entry.get("ok", false) or entry.sha256 != expected:
		push_error("Catalog did not resolve the built-in package by ID and hash: " +
			str(Package.inspect(source)))
		quit(1)
		return
	if Catalog.resolve("demo_map", "wrong_hash").get("ok", false):
		push_error("Catalog accepted a mismatched map hash")
		failures += 1
	if Catalog.install_confirmed(source, "wrong_hash").get("ok", false):
		push_error("Installer accepted a mismatched map hash")
		failures += 1
	var loaded: Dictionary = Loader.load_map("demo_map", expected)
	if not loaded.get("ok", false):
		push_error("Loader failed: " + str(loaded))
		quit(1)
		return
	var room_counts := {"room_01": 0, "room_02": 0}
	for spawn in loaded.spawns.values():
		room_counts[spawn.room_id] += 1
	if loaded.spawns.size() != 16 or loaded.spawn_candidates.size() != 16 \
			or room_counts.room_01 != 8 or room_counts.room_02 != 8:
		push_error("Loaded map lost outer-room spawn candidates")
		failures += 1
	var map: Node = loaded.map
	root.add_child(map)
	var bridge: Node = Bridge.new()
	bridge.auto_bind_world = false
	root.add_child(bridge)
	bridge.bind_world(map, 0)
	if bridge.get("_world_star_nodes").size() != 4 or \
		bridge.get("_world_point_nodes").size() != 1:
		push_error("Existing bridge did not discover imported map entities")
		failures += 1
	bridge.free()
	map.free()
	print("PASMAP_CATALOG_RESULT: ", failures, " failures")
	quit(0 if failures == 0 else 1)
