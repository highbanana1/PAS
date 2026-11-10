extends RefCounted
class_name PASTileHazardSystem
const HazardHit = preload("res://addons/pas_map_runtime/scripts/map_hazard_hit.gd")

## Read only authored TileSet custom data. Applying damage is a separate host
## decision, so drawing a tagged tile never lets a client author damage.
static func sample(layer: TileMapLayer, world_position: Vector2) -> Dictionary:
	if layer == null or layer.tile_set == null or not layer.enabled:
		return {}
	var cell := layer.local_to_map(layer.to_local(world_position))
	var data := layer.get_cell_tile_data(cell)
	if data == null or not layer.tile_set.has_custom_data_layer_by_name("preset_tag"):
		return {}
	if String(data.get_custom_data("preset_tag")) != "trap":
		return {}
	var damage := 15
	if layer.tile_set.has_custom_data_layer_by_name("damage"):
		damage = int(data.get_custom_data("damage"))
	if damage <= 0:
		return {}
	return {"tag": "trap", "damage": damage, "cell": cell,
		"bounce_velocity": Vector2(0, -280)}

static func apply_to(body: Node2D, room: Node, is_host: bool) -> bool:
	if not is_host:
		return false
	if not body.is_in_group("player") and not body.is_in_group("enemy"):
		return false
	for node in room.find_children("*", "TileMapLayer", true, false):
		var hazard := sample(node, body.global_position + Vector2(0, 14))
		if not hazard.is_empty():
			return HazardHit.apply_to(body, int(hazard.damage),
				hazard.bounce_velocity, node.global_position)
	return false
