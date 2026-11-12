extends SceneTree

## Exercise the real host actor and existing CombatReceiver rather than a
## duplicate test health model. Tagged tiles also need a host-only cooldown.
const PvpScene: PackedScene = preload("res://scene/pvp_main.tscn")
const EnemyScene: PackedScene = preload("res://scene/enemy.tscn")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var failures := 0
	var pvp: Node2D = PvpScene.instantiate()
	pvp.listen_port = 0
	root.add_child(pvp)
	current_scene = pvp
	pvp._map_panel._choice.select(1)
	await pvp._on_host_pressed()
	var map: Node2D = pvp._active_map
	if not is_instance_valid(map):
		push_error("Imported map did not mount")
		quit(1)
		return
	var actor: Player = pvp._actors.values()[0] as Player
	var trap: PASMapTrap = map.get_node("Room02/SpikeTrap") as PASMapTrap
	var initial_health := float(actor.get("real_hp"))
	trap._on_body_entered(actor)
	if float(actor.get("real_hp")) != initial_health or (trap.collision_mask & 2) == 0 \
			or (trap.collision_mask & 8) == 0:
		push_error("Trap affected waiting player or collision masks changed")
		failures += 1
	pvp._map_room.set_local_ready(true)
	pvp._on_start_pressed()
	if not trap.enabled:
		push_error("Trap did not enable at match start")
		failures += 1
	trap._on_body_entered(actor)
	var returned_to_floor: bool = actor.global_position == actor.get_meta("pas_last_safe_floor")
	await process_frame
	if float(actor.get("real_hp")) != initial_health - 15.0 \
			or not returned_to_floor:
		push_error("Trap did not damage and return player to safe floor")
		failures += 1
	trap._on_body_entered(actor)
	trap._on_body_entered(actor)
	await process_frame
	if float(actor.get("real_hp")) != initial_health - 30.0:
		push_error("Repeated trap damage changed")
		failures += 1
	var enemy: Enemy = EnemyScene.instantiate() as Enemy
	enemy.global_position = trap.global_position
	root.add_child(enemy)
	var enemy_dead := false
	for i in range(4):
		await physics_frame
		if not is_instance_valid(enemy):
			enemy_dead = true
			break
		if float(enemy.get_health_component().current) <= 0.0:
			enemy_dead = true
			break
	if not enemy_dead:
		push_error("Trap did not kill enemy")
		failures += 1
	actor.get_combat_receiver().reset_cell_invincibility()
	var player_id := String(pvp._actors.keys()[0])
	var room_id: String = pvp._map_session_network.get_player_room(player_id)
	var room: Node2D
	for candidate in map.get_rooms():
		if candidate.get_room_id() == room_id: room = candidate
	var ground: TileMapLayer = room.get_node("Ground")
	var tagged := TileMapLayer.new()
	tagged.name = "TestTaggedTrap"
	tagged.tile_set = ground.tile_set.duplicate(true)
	tagged.collision_enabled = false
	room.add_child(tagged)
	tagged.global_position = actor.global_position + Vector2(0, 14)
	tagged.set_cell(Vector2i.ZERO, 0, Vector2i.ZERO)
	var atlas: TileSetAtlasSource = tagged.tile_set.get_source(0)
	atlas.get_tile_data(Vector2i.ZERO, 0).set_custom_data("preset_tag", "trap")
	atlas.get_tile_data(Vector2i.ZERO, 0).set_custom_data("damage", 5)
	var before_tile := float(actor.get("real_hp"))
	pvp._map_hazards._physics_process(1.0 / 60.0)
	pvp._map_hazards._physics_process(1.0 / 60.0)
	if float(actor.get("real_hp")) != before_tile - 5.0:
		push_error("Tagged tile damage changed in current room")
		failures += 1
	print("PASMAP_HAZARDS_RESULT: ", failures, " failures")
	quit(0 if failures == 0 else 1)
