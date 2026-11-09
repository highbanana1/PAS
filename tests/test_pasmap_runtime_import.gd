extends SceneTree

const Package = preload("res://addons/pas_map_runtime/map_package.gd")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var failures := 0
	var path := "res://maps/packages/demo_map.pasmap"
	var inspected: Dictionary = Package.inspect(path)
	if not inspected.get("ok", false):
		push_error("PAS could not inspect the editor package: " + str(inspected))
		quit(1)
		return
	if inspected.map_id != "demo_map" or inspected.rooms != 2 or inspected.data.schema != 2:
		push_error("Imported map identity changed")
		failures += 1
	var decoded: Dictionary = Package.instantiate_data(inspected.data)
	if not decoded.get("ok", false):
		push_error("PAS could not instantiate the editor package: " + str(decoded))
		quit(1)
		return
	var map: Node = decoded.map
	root.add_child(map)
	var point: Node = map.get_node("Room01/ExtractionPoint")
	if point.get("network_entity_id") != "extraction_01" or not point.is_in_group("table"):
		push_error("Extraction point changed on import")
		failures += 1
	if map.get_node("Room02/Spawn16").seat != 16 or \
		not map.get_node("Room02/Spawn16").is_in_group("player_spawn"):
		push_error("Player seat changed on import")
		failures += 1
	var star: Node = map.get_node("Room01/Star01")
	if star.get("network_entity_id") != "star_01" or \
		not star.is_in_group("network_star") or not star.has_method("apply_network_star"):
		push_error("Star is not a PAS network entity")
		failures += 1
	if map.get_node("Room02/Ground").get_used_cells().size() != 82:
		push_error("Tile cells changed on import")
		failures += 1
	var unapproved_script: Dictionary = inspected.data.duplicate(true)
	unapproved_script.script_files = ["res://unsafe.gd"]
	if Package.validate_data(unapproved_script).is_empty():
		push_error("Unapproved package script passed preflight")
		failures += 1
	map.free()
	print("PASMAP_RUNTIME_RESULT: ", failures, " failures")
	quit(0 if failures == 0 else 1)
