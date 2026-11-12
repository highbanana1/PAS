extends RefCounted

## Pick a solid, non-hazard floor cell with clear space above it.
static func find_position(room: Node, preferred: Vector2, actor_half_height: float = 14.0) -> Dictionary:
	var best := {}
	var best_distance := INF
	for node in room.find_children("*", "TileMapLayer", true, false):
		var layer := node as TileMapLayer
		if not _layer_active(layer, room) or layer.tile_set == null \
				or layer.tile_set.get_physics_layers_count() == 0: continue
		for cell in layer.get_used_cells():
			var floor_tile: TileData = layer.get_cell_tile_data(cell)
			if floor_tile == null or floor_tile.get_collision_polygons_count(0) == 0: continue
			if layer.tile_set.has_custom_data_layer_by_name("preset_tag") \
					and String(floor_tile.get_custom_data("preset_tag")) == "trap": continue
			var above: TileData = layer.get_cell_tile_data(cell + Vector2i.UP)
			if above != null and above.get_collision_polygons_count(0) > 0: continue
			var point: Vector2 = layer.to_global(layer.map_to_local(cell)) \
				+ Vector2(0, -float(layer.tile_set.tile_size.y) * 0.5 - actor_half_height - 2.0)
			var distance := absf(point.x - preferred.x) + absf(point.y - preferred.y) * 0.25
			if distance < best_distance:
				best_distance = distance
				best = {"ok": true, "position": point}
	return best

static func lowest_floor_y(room: Node) -> float:
	var bottom := -INF
	for node in room.find_children("*", "TileMapLayer", true, false):
		var layer := node as TileMapLayer
		if not _layer_active(layer, room) or layer.tile_set == null \
				or layer.tile_set.get_physics_layers_count() == 0: continue
		for cell in layer.get_used_cells():
			var tile: TileData = layer.get_cell_tile_data(cell)
			if tile == null or tile.get_collision_polygons_count(0) == 0: continue
			bottom = maxf(bottom, layer.to_global(layer.map_to_local(cell)).y \
				+ layer.tile_set.tile_size.y * 0.5)
	return bottom

static func _layer_active(layer: TileMapLayer, room: Node) -> bool:
	if not layer.enabled: return false
	var node: Node = layer
	while node != room:
		if node is CanvasItem and not (node as CanvasItem).visible: return false
		node = node.get_parent()
	return true
