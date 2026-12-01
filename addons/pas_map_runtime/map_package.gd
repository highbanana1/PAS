@tool
extends RefCounted

const Validator = preload("res://addons/pas_map_runtime/map_validator.gd")
const MapRoot = preload("res://addons/pas_map_runtime/scripts/map_root.gd")
const Room = preload("res://addons/pas_map_runtime/scripts/room.gd")
const Door = preload("res://addons/pas_map_runtime/scripts/door.gd")
const Star = preload("res://addons/pas_map_runtime/scripts/map_star.gd")
const Variant = preload("res://addons/pas_map_runtime/scripts/map_variant.gd")
const Rule = preload("res://addons/pas_map_runtime/scripts/map_event_rule.gd")
const Trap = preload("res://addons/pas_map_runtime/scripts/map_trap.gd")
const Platform = preload("res://addons/pas_map_runtime/scripts/moving_platform.gd")
const Spawn = preload("res://addons/pas_map_runtime/scripts/player_spawn.gd")
const EnemySpawn = preload("res://addons/pas_map_runtime/scripts/enemy_spawn.gd")
const Extraction = preload("res://addons/pas_map_runtime/scripts/extraction_point.gd")
const Hook = preload("res://addons/pas_map_runtime/scripts/map_event_hook.gd")
const RoomGraph = preload("res://addons/pas_map_runtime/scripts/room_graph.gd")
const RuntimeStar = preload("res://scene/script/winning_point.gd")
const RuntimeTable: PackedScene = preload("res://scene/wtable.tscn")
const StarTexture: Texture2D = preload("res://asset/pic/Star.png")

const SCHEMA := 2
const LAYOUT_SCHEMA := 3
const MAX_BYTES := 16 * 1024 * 1024
const MAX_ROOMS := 64
const MAX_CELLS := 200000

## .pasmap is deliberately JSON plus embedded PNG data. Inspecting it never
## calls ResourceLoader on downloaded scenes or GDScript.
static func export_scene(map_root: Node, path: String) -> Dictionary:
	var errors: PackedStringArray = Validator.validate_network_ready(map_root)
	if not errors.is_empty():
		return {"ok": false, "errors": errors}
	var data := {"schema": SCHEMA, "map_id": String(map_root.map_id),
		"version": int(map_root.version), "test_seed": int(map_root.test_seed),
		"rooms": [], "event_rules": [], "script_files": []}
	for rule in map_root.event_rules:
		data.event_rules.append({"trigger": rule.trigger, "action": rule.action,
			"variant_id": rule.variant_id, "minimum_stars": rule.minimum_stars,
			"chance": rule.chance})
	for room in map_root.get_rooms():
		var encoded := _encode_room(room, data.script_files)
		if encoded.has("error"):
			return {"ok": false, "errors": PackedStringArray([encoded.error])}
		data.rooms.append(encoded)
	if not map_root.room_layouts.is_empty():
		data.schema = LAYOUT_SCHEMA
		data.room_layouts = map_root.room_layouts
		var graph_errors := RoomGraph.validate(data.room_layouts, data.rooms)
		if not graph_errors.is_empty():
			return {"ok": false, "errors": graph_errors}
	var text_data := JSON.stringify(data)
	if text_data.to_utf8_buffer().size() > MAX_BYTES:
		return {"ok": false, "errors": PackedStringArray(["Map package exceeds 16 MiB."])}
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return {"ok": false, "errors": PackedStringArray(["Cannot write package (%d)." % FileAccess.get_open_error()])}
	file.store_string(text_data)
	file.close()
	return {"ok": true, "path": path, "bytes": text_data.to_utf8_buffer().size(),
		"sha256": FileAccess.get_sha256(path), "rooms": data.rooms.size()}

static func inspect(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {"ok": false, "error": "Cannot open package."}
	var size := file.get_length()
	if size > MAX_BYTES:
		file.close()
		return {"ok": false, "error": "Package exceeds 16 MiB."}
	var text_data := file.get_as_text()
	file.close()
	var data = JSON.parse_string(text_data)
	var errors := validate_data(data)
	if not errors.is_empty():
		return {"ok": false, "error": "\n".join(errors)}
	return {"ok": true, "map_id": data.map_id, "version": data.version,
		"rooms": data.rooms.size(), "bytes": size,
		"sha256": FileAccess.get_sha256(path), "script_files": data.script_files,
		"data": data}

static func validate_data(data: Variant) -> PackedStringArray:
	var errors := PackedStringArray()
	if not data is Dictionary:
		return PackedStringArray(["Map package is not an object."])
	var schema: Variant = data.get("schema", -1)
	if schema != SCHEMA and schema != LAYOUT_SCHEMA:
		errors.append("Unsupported map schema.")
	var map_id := String(data.get("map_id", ""))
	if not _safe_id(map_id): errors.append("Map ID is invalid.")
	if not _is_intlike(data.get("version")) or int(data.version) < 1:
		errors.append("Map version must be a positive integer.")
	if not _is_intlike(data.get("test_seed")):
		errors.append("Map seed must be an integer.")
	var rules = data.get("event_rules", null)
	if not rules is Array or rules.size() > 256:
		errors.append("Invalid event rules.")
	else:
		for rule in rules:
			if not rule is Dictionary:
				errors.append("Invalid event rule record.")
				continue
			if not String(rule.get("trigger", "")) in ["match_start", "star_pickup"]:
				errors.append("Invalid event trigger.")
			if not String(rule.get("action", "")) in ["reroll_doors", "activate_variant", "deactivate_variant"]:
				errors.append("Invalid event action.")
			if not _is_intlike(rule.get("minimum_stars")) or int(rule.minimum_stars) < 0:
				errors.append("Invalid event minimum_stars.")
			if not _is_number(rule.get("chance")) or float(rule.chance) < 0 or float(rule.chance) > 1:
				errors.append("Invalid event chance.")
	var rooms = data.get("rooms", null)
	if not rooms is Array or rooms.is_empty() or rooms.size() > MAX_ROOMS:
		errors.append("Room count must be 1–64.")
		return errors
	var seen_rooms := {}
	for room in rooms:
		if not room is Dictionary or not _safe_id(String(room.get("id", ""))):
			errors.append("Invalid room record or ID.")
			continue
		if seen_rooms.has(room.id): errors.append("Duplicate room ID: " + room.id)
		seen_rooms[room.id] = true
	for room in rooms:
		if room is Dictionary:
			errors.append_array(_validate_content(room, seen_rooms, 0))
	if not errors.is_empty(): return errors
	if schema == LAYOUT_SCHEMA:
		errors.append_array(RoomGraph.validate(data.get("room_layouts"), rooms))
	elif data.has("room_layouts"):
		errors.append("Room layouts require map schema 3.")
	if errors.is_empty():
		var cell_count := 0
		for room in rooms: cell_count += _count_cells(room)
		if cell_count > MAX_CELLS: errors.append("Too many tile cells.")
	var scripts = data.get("script_files", null)
	if not scripts is Array or scripts.size() > 128:
		errors.append("Invalid script list.")
	else:
		var script_ids := {}
		for record in scripts:
			if not record is Dictionary or not _safe_id(String(record.get("id", ""))) \
					or not record.get("source") is String \
					or String(record.source).to_utf8_buffer().size() > 65536 \
					or not String(record.source).strip_edges().begins_with("extends PASMapEventHook"):
				errors.append("Invalid custom script.")
				continue
			if script_ids.has(record.id): errors.append("Duplicate script ID: " + String(record.id))
			script_ids[record.id] = true
		for room in rooms:
			if room is Dictionary: _validate_hook_refs(room, script_ids, errors)
	if errors.is_empty():
		var seats := {}
		var point_ids := {}
		var counts := {"stars": 0, "points": 0, "enemies": 0}
		for room in rooms:
			_collect_network_entities(room, seats, point_ids, counts, errors)
		if seats.size() < 16: errors.append("A 16-seat map needs at least 16 spawn candidates.")
		if counts.stars < 4:
			errors.append("A 16-seat map needs at least four candidate stars.")
		if counts.points < 1:
			errors.append("Map needs at least one extraction point.")
		if counts.enemies > 64: errors.append("Map has more than 64 enemy spawn points.")
	return errors

static func _validate_hook_refs(content: Dictionary, script_ids: Dictionary,
		errors: PackedStringArray) -> void:
	for hook in content.get("hooks", []):
		if hook is Dictionary and not script_ids.has(String(hook.get("script_id", ""))):
			errors.append("Hook refers to a missing script: " + String(hook.get("script_id", "")))
	for variant in content.get("variants", []):
		if variant is Dictionary: _validate_hook_refs(variant, script_ids, errors)

static func _collect_network_entities(content: Dictionary, seats: Dictionary,
		point_ids: Dictionary, counts: Dictionary, errors: PackedStringArray) -> void:
	for spawn in content.spawns:
		var seat := int(spawn.seat)
		if seats.has(seat): errors.append("Duplicate player seat %d." % seat)
		seats[seat] = true
	for spawn in content.get("enemy_spawns", []):
		counts.enemies += 1
		var key := "enemy:" + String(spawn.id)
		if point_ids.has(key): errors.append("Duplicate enemy spawn ID: " + String(spawn.id))
		point_ids[key] = true
	for point in content.extraction_points:
		counts.points += 1
		if point_ids.has(point.id): errors.append("Duplicate extraction point ID: " + String(point.id))
		point_ids[point.id] = true
	counts.stars += content.stars.size()
	for variant in content.variants:
		_collect_network_entities(variant, seats, point_ids, counts, errors)

static func _validate_content(content: Dictionary, room_ids: Dictionary, depth: int) -> PackedStringArray:
	var errors := PackedStringArray()
	if depth > 3:
		return PackedStringArray(["Too many nested structure variants."])
	if not _is_vec(content.get("position")):
		errors.append("Invalid room or variant position.")
	var layers = content.get("layers", null)
	if not layers is Array or layers.size() > 32:
		errors.append("Invalid layer list.")
	else:
		if depth == 0 and layers.is_empty(): errors.append("Room has no tile layers.")
		for layer in layers: errors.append_array(_validate_layer(layer))
	for key in ["safe_points", "spawns", "enemy_spawns", "extraction_points", "doors", "stars", "traps", "platforms", "variants"]:
		var objects = content.get(key, [] if key == "enemy_spawns" else null)
		if not objects is Array or objects.size() > 256:
			errors.append("Invalid or oversized list: " + key)
	var hooks = content.get("hooks", [])
	if not hooks is Array or hooks.size() > 128:
		errors.append("Invalid hook list.")
	if not errors.is_empty(): return errors
	for hook in hooks:
		if not hook is Dictionary or not _safe_id(String(hook.get("script_id", ""))) \
				or not String(hook.get("trigger", "")) in ["match_start", "star_pickup", "room_enter"] \
				or not hook.get("host") is bool or not hook.get("client") is bool:
			errors.append("Invalid event hook.")
	for point in content.safe_points:
		if not _is_vec(point): errors.append("Invalid safe point.")
	for spawn in content.spawns:
		if not spawn is Dictionary or not _is_intlike(spawn.get("seat")) or \
			int(spawn.seat) < 1 or int(spawn.seat) > 256 or not _is_vec(spawn.get("position")):
			errors.append("Invalid player spawn.")
	for spawn in content.get("enemy_spawns", []):
		if not spawn is Dictionary or not _safe_id(String(spawn.get("id", ""))) \
				or String(spawn.get("type", "")) != "basic" or not _is_vec(spawn.get("position")) \
				or not spawn.get("enabled", true) is bool:
			errors.append("Invalid enemy spawn.")
	for point in content.extraction_points:
		if not point is Dictionary or not _safe_id(String(point.get("id", ""))) or \
			not _is_vec(point.get("position")) or not _is_number(point.get("radius")) or \
			float(point.radius) <= 0.0 or float(point.radius) > 512.0:
			errors.append("Invalid extraction point.")
	for door in content.doors:
		if not door is Dictionary or not _safe_id(String(door.get("id", ""))) or not _is_vec(door.get("position")):
			errors.append("Invalid door.")
			continue
		if not int(door.get("activation_mode", 0)) in [0, 1]: errors.append("Invalid door activation mode.")
		var destinations = door.get("destinations", null)
		if not destinations is Array or destinations.is_empty() or destinations.size() > MAX_ROOMS:
			errors.append("Invalid door destinations.")
			continue
		for destination in destinations:
			if not room_ids.has(destination): errors.append("Unknown door destination: " + String(destination))
	for star in content.stars:
		if not star is Dictionary or not _safe_id(String(star.get("id", ""))) or not _is_vec(star.get("position")):
			errors.append("Invalid star.")
	for trap in content.traps:
		if not trap is Dictionary or not _is_vec(trap.get("position")) or not _is_vec(trap.get("bounce")) or \
			not _is_intlike(trap.get("damage")) or int(trap.damage) < 0:
			errors.append("Invalid trap.")
	for platform in content.platforms:
		if not platform is Dictionary or not _is_vec(platform.get("position")) or \
			not _is_vec(platform.get("end_offset")) or not _is_number(platform.get("speed")) or \
			float(platform.speed) <= 0 or not _is_number(platform.get("pause_seconds")):
			errors.append("Invalid moving platform.")
	for variant in content.variants:
		if not variant is Dictionary or not _safe_id(String(variant.get("id", ""))):
			errors.append("Invalid structure variant.")
		else:
			errors.append_array(_validate_content(variant, room_ids, depth + 1))
	return errors

static func _validate_layer(layer: Variant) -> PackedStringArray:
	var errors := PackedStringArray()
	if not layer is Dictionary:
		return PackedStringArray(["Invalid tile layer record."])
	if not _is_vec(layer.get("position")) or not _is_vec(layer.get("tile_size")):
		errors.append("Invalid tile layer coordinates or size.")
	else:
		if float(layer.tile_size[0]) < 1 or float(layer.tile_size[1]) < 1:
			errors.append("Tile size must be positive.")
	var sources = layer.get("sources", null)
	var cells = layer.get("cells", null)
	if not sources is Array or sources.size() > 16 or not cells is Array or cells.size() > MAX_CELLS:
		errors.append("Invalid tile sources or cells.")
		return errors
	var tile_keys := {}
	for source in sources:
		if not source is Dictionary or not _is_intlike(source.get("id")) or \
			not _is_vec(source.get("region_size")) or not source.get("png_base64") is String or \
			String(source.png_base64).length() > 8 * 1024 * 1024:
			errors.append("Invalid atlas source.")
			continue
		if float(source.region_size[0]) < 1 or float(source.region_size[1]) < 1:
			errors.append("Invalid atlas tile size.")
		var tiles = source.get("tiles", null)
		if not tiles is Array or tiles.size() > 4096:
			errors.append("Invalid atlas tiles.")
			continue
		for tile in tiles:
			if not tile is Dictionary or not _is_vec(tile.get("coords")) or \
				not tile.get("preset_tag") is String or not _is_intlike(tile.get("damage")) or \
				not tile.get("collisions") is Array:
				errors.append("Invalid tile metadata.")
				continue
			if tile.collisions.size() > 8:
				errors.append("Too many collision polygons.")
			for polygon in tile.collisions:
				if not polygon is Array or polygon.size() < 3 or polygon.size() > 64:
					errors.append("Invalid collision polygon.")
					continue
				for point in polygon:
					if not _is_vec(point): errors.append("Invalid collision point.")
			tile_keys["%d:%d:%d" % [source.id, int(tile.coords[0]), int(tile.coords[1])]] = true
	for cell in cells:
		if errors.size() >= 20: break
		if not cell is Array or cell.size() != 5:
			errors.append("Invalid tile cell.")
			continue
		var valid := true
		for value in cell:
			if not _is_intlike(value): valid = false
		if not valid:
			errors.append("Tile cell coordinates must be integers.")
			continue
		if not tile_keys.has("%d:%d:%d" % [cell[2], cell[3], cell[4]]):
			errors.append("Tile cell references missing atlas tile.")
	return errors

static func _count_cells(content: Dictionary) -> int:
	var count := 0
	for layer in content.layers: count += layer.cells.size()
	for variant in content.variants: count += _count_cells(variant)
	return count

static func instantiate_data(data: Dictionary, local_preview: bool = false) -> Dictionary:
	if not local_preview or data.get("schema") == LAYOUT_SCHEMA:
		var errors := validate_data(data)
		if not errors.is_empty(): return {"ok": false, "errors": errors}
	var map := Node2D.new()
	map.name = String(data.map_id).to_pascal_case()
	map.set_script(MapRoot)
	map.map_id = String(data.map_id)
	if int(data.get("schema", SCHEMA)) == LAYOUT_SCHEMA:
		map.room_layouts = data.room_layouts.duplicate(true)
	map.version = int(data.get("version", 1))
	map.test_seed = int(data.get("test_seed", 42))
	var authored_rules: Array[PASMapEventRule] = []
	for rule_data in data.get("event_rules", []):
		var rule := Rule.new()
		rule.trigger = String(rule_data.get("trigger", "star_pickup"))
		rule.action = String(rule_data.get("action", "reroll_doors"))
		rule.variant_id = String(rule_data.get("variant_id", ""))
		rule.minimum_stars = int(rule_data.get("minimum_stars", 0))
		rule.chance = clampf(float(rule_data.get("chance", 1)), 0, 1)
		authored_rules.append(rule)
	map.event_rules = authored_rules
	var sources := {}
	for record in data.script_files: sources[String(record.id)] = String(record.source)
	for room_data in data.rooms:
		var room := Node2D.new()
		room.name = String(room_data.id).to_pascal_case()
		room.set_script(Room)
		room.room_id = String(room_data.id)
		room.position = _from_vec(room_data.get("position", [0, 0]))
		map.add_child(room)
		room.owner = map
		var result := _decode_content(room, room_data, map, sources)
		if not result.is_empty():
			map.free()
			return {"ok": false, "errors": PackedStringArray([result])}
	if not local_preview:
		var map_errors: PackedStringArray = Validator.validate_network_ready(map)
		if not map_errors.is_empty():
			map.free()
			return {"ok": false, "errors": map_errors}
	return {"ok": true, "map": map}

static func _encode_room(room: Node, scripts: Array) -> Dictionary:
	var data := {"id": String(room.get_room_id()), "position": _vec(room.position),
		"layers": [], "safe_points": [], "spawns": [], "enemy_spawns": [], "extraction_points": [], "doors": [], "stars": [],
		"traps": [], "platforms": [], "variants": [], "hooks": []}
	var error := _encode_content(room, data, scripts)
	if not error.is_empty(): return {"error": error}
	return data

static func _encode_content(parent: Node, data: Dictionary, scripts: Array) -> String:
	for node in parent.get_children():
		if node is TileMapLayer:
			var layer := _encode_layer(node)
			if layer.has("error"): return String(layer.error)
			data.layers.append(layer)
		elif node is PASMapVariant:
			var variant := {"id": node.variant_id, "name": node.name, "position": _vec(node.position),
				"starts_active": node.starts_active, "layers": [], "safe_points": [],
				"spawns": [], "enemy_spawns": [], "extraction_points": [],
				"doors": [], "stars": [], "traps": [], "platforms": [], "variants": [], "hooks": []}
			var error := _encode_content(node, variant, scripts)
			if not error.is_empty(): return error
			data.variants.append(variant)
		elif node.is_in_group("safe_point") and node is Marker2D:
			data.safe_points.append(_vec(node.position))
		elif node.get_script() == Spawn:
			data.spawns.append({"seat": node.seat, "position": _vec(node.position)})
		elif node.get_script() == EnemySpawn:
			data.enemy_spawns.append({"id": node.spawn_id, "type": node.enemy_type,
				"enabled": node.enabled,
				"position": _vec(node.position)})
		elif node.get_script() == Extraction or node.is_in_group("table"):
			var point_id := String(node.network_entity_id) if node.is_in_group("table") else String(node.point_id)
			data.extraction_points.append({"id": point_id, "name": node.name,
				"position": _vec(node.position), "radius": node.extraction_radius})
		elif node.has_method("get_door_id"):
			data.doors.append({"id": node.get_door_id(), "name": node.name, "position": _vec(node.position),
				"destinations": Array(node.destination_room_ids), "activation_mode": node.activation_mode})
		elif node.is_in_group("map_star"):
			var star_id := String(node.network_entity_id) if node.is_in_group("network_star") else String(node.star_id)
			data.stars.append({"id": star_id, "name": node.name, "position": _vec(node.position)})
		elif node is PASMapTrap:
			data.traps.append({"name": node.name, "position": _vec(node.position), "damage": node.damage,
				"bounce": _vec(node.bounce_velocity), "players": node.affect_players,
				"enemies": node.affect_enemies})
		elif node is PASMovingPlatform:
			data.platforms.append({"name": node.name, "position": _vec(node.position),
				"end_offset": _vec(node.end_offset), "speed": node.speed,
				"pause_seconds": node.pause_seconds})
		elif node is PASMapEventHook:
			data.hooks.append({"name": node.name, "script_id": node.script_id,
				"trigger": node.trigger, "host": node.run_on_host,
				"client": node.run_on_client})
			scripts.append({"id": node.script_id, "source": node.script_source})
		else:
			return "Unsupported map node: " + String(node.get_path())
	return ""

static func _encode_layer(layer: TileMapLayer) -> Dictionary:
	if layer.tile_set == null: return {"error": "Layer has no TileSet: " + layer.name}
	var data := {"name": layer.name, "position": _vec(layer.position),
		"tile_size": _vec(Vector2(layer.tile_set.tile_size)), "sources": [], "cells": []}
	var used := {}
	for cell in layer.get_used_cells():
		var source_id := layer.get_cell_source_id(cell)
		var coords := layer.get_cell_atlas_coords(cell)
		var alternative := layer.get_cell_alternative_tile(cell)
		if alternative != 0:
			return {"error": "Alternative atlas tiles are not supported yet: " + layer.name}
		data.cells.append([cell.x, cell.y, source_id, coords.x, coords.y])
		var key := str(source_id)
		if not used.has(key): used[key] = {}
		used[key]["%d,%d" % [coords.x, coords.y]] = coords
	for key in used.keys():
		var source_id := int(key)
		var source = layer.tile_set.get_source(source_id)
		if not source is TileSetAtlasSource:
			return {"error": "Only PNG atlas TileSet sources are supported: " + layer.name}
		var png: PackedByteArray = source.texture.get_image().save_png_to_buffer()
		if png.is_empty(): return {"error": "Cannot encode atlas texture: " + layer.name}
		var source_data := {"id": source_id, "region_size": _vec(Vector2(source.texture_region_size)),
			"png_base64": Marshalls.raw_to_base64(png), "tiles": []}
		for coords in used[key].values():
			var tile: TileData = source.get_tile_data(coords, 0)
			var tile_record := {"coords": _vec(Vector2(coords)),
				"preset_tag": String(tile.get_custom_data("preset_tag")) if layer.tile_set.has_custom_data_layer_by_name("preset_tag") else "",
				"damage": int(tile.get_custom_data("damage")) if layer.tile_set.has_custom_data_layer_by_name("damage") else 0,
				"collisions": []}
			if layer.tile_set.get_physics_layers_count() > 0:
				for polygon_index in range(tile.get_collision_polygons_count(0)):
					var points := []
					for point in tile.get_collision_polygon_points(0, polygon_index):
						points.append(_vec(point))
					tile_record.collisions.append(points)
			source_data.tiles.append(tile_record)
		data.sources.append(source_data)
	return data

static func _decode_content(parent: Node, data: Dictionary, map: Node,
		sources: Dictionary) -> String:
	for layer_data in data.get("layers", []):
		var decoded := _decode_layer(layer_data)
		if decoded.has("error"): return String(decoded.error)
		var layer: TileMapLayer = decoded.layer
		parent.add_child(layer)
		layer.owner = map
	for point_data in data.get("safe_points", []):
		var point := Marker2D.new()
		point.name = "SafePoint"
		point.position = _from_vec(point_data)
		point.add_to_group("safe_point", true)
		parent.add_child(point)
		point.owner = map
	for spawn_data in data.get("spawns", []):
		var spawn := Marker2D.new()
		spawn.name = "Spawn%02d" % int(spawn_data.seat)
		spawn.position = _from_vec(spawn_data.position)
		spawn.set_script(Spawn)
		spawn.seat = int(spawn_data.seat)
		spawn.add_to_group("player_spawn", true)
		parent.add_child(spawn)
		spawn.owner = map
	for spawn_data in data.get("enemy_spawns", []):
		var marker := Marker2D.new()
		marker.name = String(spawn_data.id).to_pascal_case()
		marker.position = _from_vec(spawn_data.position)
		marker.set_script(EnemySpawn)
		marker.spawn_id = String(spawn_data.id)
		marker.enemy_type = String(spawn_data.type)
		marker.enabled = bool(spawn_data.get("enabled", true))
		parent.add_child(marker)
		marker.owner = map
	for point_data in data.get("extraction_points", []):
		var point := RuntimeTable.instantiate() as Area2D
		point.name = String(point_data.get("name", String(point_data.id).to_pascal_case()))
		point.position = _from_vec(point_data.position)
		point.network_entity_id = String(point_data.id)
		point.extraction_radius = float(point_data.radius)
		point.add_to_group("extraction_point", true)
		parent.add_child(point)
		point.owner = map
	for door_data in data.get("doors", []):
		var door := Marker2D.new()
		door.name = String(door_data.get("name", String(door_data.id).to_pascal_case()))
		door.position = _from_vec(door_data.position)
		door.set_script(Door)
		door.door_id = String(door_data.id)
		door.destination_room_ids = PackedStringArray(door_data.destinations)
		door.activation_mode = int(door_data.get("activation_mode", 0))
		door.add_to_group("room_door", true)
		parent.add_child(door)
		door.owner = map
	for star_data in data.get("stars", []):
		var star := Area2D.new()
		star.name = String(star_data.get("name", String(star_data.id).to_pascal_case()))
		star.position = _from_vec(star_data.position)
		star.collision_layer = 32
		star.collision_mask = 2
		star.set_script(RuntimeStar)
		star.network_entity_id = String(star_data.id)
		star.add_to_group("map_star", true)
		star.add_to_group("network_star", true)
		parent.add_child(star)
		star.owner = map
		var sprite := Sprite2D.new()
		sprite.name = "Sprite2D"
		sprite.texture = StarTexture
		star.add_child(sprite)
		sprite.owner = map
		var collision := CollisionShape2D.new()
		collision.name = "CollisionShape2D"
		var shape := CircleShape2D.new()
		shape.radius = 12.0
		collision.shape = shape
		star.add_child(collision)
		collision.owner = map
	for trap_data in data.get("traps", []):
		var trap := Area2D.new()
		trap.name = String(trap_data.get("name", "Trap"))
		trap.position = _from_vec(trap_data.position)
		trap.set_script(Trap)
		trap.damage = int(trap_data.damage)
		trap.bounce_velocity = _from_vec(trap_data.bounce)
		trap.affect_players = bool(trap_data.players)
		trap.affect_enemies = bool(trap_data.enemies)
		trap.collision_layer = 0
		trap.collision_mask = 11 # Editor avatar, PAS player and enemy layers.
		parent.add_child(trap)
		trap.owner = map
		_add_shape(trap, Vector2(32, 16), Color(0.95, 0.2, 0.17), map)
	for platform_data in data.get("platforms", []):
		var platform := AnimatableBody2D.new()
		platform.name = String(platform_data.get("name", "MovingPlatform"))
		platform.position = _from_vec(platform_data.position)
		platform.set_script(Platform)
		platform.end_offset = _from_vec(platform_data.end_offset)
		platform.speed = float(platform_data.speed)
		platform.pause_seconds = float(platform_data.pause_seconds)
		parent.add_child(platform)
		platform.owner = map
		_add_shape(platform, Vector2(48, 12), Color(0.5, 0.67, 0.82), map)
	for hook_data in data.get("hooks", []):
		var hook := Node.new()
		hook.name = String(hook_data.get("name", "EventHook"))
		hook.set_script(Hook)
		hook.script_id = String(hook_data.script_id)
		hook.script_source = String(sources[hook.script_id])
		hook.trigger = String(hook_data.trigger)
		hook.run_on_host = bool(hook_data.host)
		hook.run_on_client = bool(hook_data.client)
		parent.add_child(hook)
		hook.owner = map
	for variant_data in data.get("variants", []):
		var variant := Node2D.new()
		variant.name = String(variant_data.get("name", String(variant_data.id).to_pascal_case()))
		variant.position = _from_vec(variant_data.position)
		variant.set_script(Variant)
		variant.variant_id = String(variant_data.id)
		variant.starts_active = bool(variant_data.starts_active)
		parent.add_child(variant)
		variant.owner = map
		var error := _decode_content(variant, variant_data, map, sources)
		if not error.is_empty(): return error
	return ""

static func _decode_layer(data: Dictionary) -> Dictionary:
	var layer := TileMapLayer.new()
	layer.name = String(data.get("name", "Ground"))
	layer.position = _from_vec(data.get("position", [0, 0]))
	var tile_set := TileSet.new()
	tile_set.tile_size = Vector2i(_from_vec(data.tile_size))
	tile_set.add_physics_layer()
	tile_set.set_physics_layer_collision_layer(0, 1)
	tile_set.set_physics_layer_collision_mask(0, 1)
	tile_set.add_custom_data_layer()
	tile_set.set_custom_data_layer_name(0, "preset_tag")
	tile_set.set_custom_data_layer_type(0, TYPE_STRING)
	tile_set.add_custom_data_layer()
	tile_set.set_custom_data_layer_name(1, "damage")
	tile_set.set_custom_data_layer_type(1, TYPE_INT)
	for source_data in data.get("sources", []):
		var bytes := Marshalls.base64_to_raw(String(source_data.png_base64))
		var image := Image.new()
		if image.load_png_from_buffer(bytes) != OK:
			return {"error": "Package contains an invalid PNG."}
		var atlas := TileSetAtlasSource.new()
		atlas.texture = ImageTexture.create_from_image(image)
		atlas.texture_region_size = Vector2i(_from_vec(source_data.region_size))
		tile_set.add_source(atlas, int(source_data.id))
		for tile_data in source_data.tiles:
			var coords := Vector2i(_from_vec(tile_data.coords))
			atlas.create_tile(coords)
			var tile: TileData = atlas.get_tile_data(coords, 0)
			tile.set_custom_data("preset_tag", String(tile_data.get("preset_tag", "")))
			tile.set_custom_data("damage", int(tile_data.get("damage", 0)))
			for polygon in tile_data.get("collisions", []):
				var points := PackedVector2Array()
				for point in polygon: points.append(_from_vec(point))
				tile.add_collision_polygon(0)
				tile.set_collision_polygon_points(0, tile.get_collision_polygons_count(0) - 1, points)
	layer.tile_set = tile_set
	for cell in data.get("cells", []):
		layer.set_cell(Vector2i(int(cell[0]), int(cell[1])), int(cell[2]),
			Vector2i(int(cell[3]), int(cell[4])))
	return {"layer": layer}

static func _add_shape(body: CollisionObject2D, size: Vector2, color: Color, map: Node) -> void:
	var collision := CollisionShape2D.new()
	var rectangle := RectangleShape2D.new()
	rectangle.size = size
	collision.shape = rectangle
	body.add_child(collision)
	collision.owner = map
	var visual := Polygon2D.new()
	visual.color = color
	visual.polygon = PackedVector2Array([Vector2(-size.x / 2, -size.y / 2),
		Vector2(size.x / 2, -size.y / 2), Vector2(size.x / 2, size.y / 2),
		Vector2(-size.x / 2, size.y / 2)])
	body.add_child(visual)
	visual.owner = map

static func _vec(value: Vector2) -> Array:
	return [value.x, value.y]

static func _from_vec(value: Array) -> Vector2:
	return Vector2(float(value[0]), float(value[1]))

static func _is_number(value: Variant) -> bool:
	return typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT

static func _is_intlike(value: Variant) -> bool:
	return _is_number(value) and absf(float(value)) <= 2147483647.0 and \
		floorf(float(value)) == float(value)

static func _is_vec(value: Variant) -> bool:
	if not value is Array or value.size() != 2:
		return false
	return _is_number(value[0]) and _is_number(value[1]) and \
		absf(float(value[0])) <= 1000000.0 and absf(float(value[1])) <= 1000000.0

static func _safe_id(value: String) -> bool:
	if value.is_empty() or value.length() > 64: return false
	for character in value:
		if not (character >= "a" and character <= "z") and not \
			(character >= "A" and character <= "Z") and not \
			(character >= "0" and character <= "9") and character != "_" and character != "-":
			return false
	return true
