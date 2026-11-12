class_name PASMapEnemyNetwork
extends Node

## The host owns enemy movement, damage and death. Clients render snapshots of
## the same PAS enemy scene without collisions or gameplay processing.
const EnemyScene: PackedScene = preload("res://scene/enemy.tscn")
const EnemySpawn = preload("res://addons/pas_map_runtime/scripts/enemy_spawn.gd")
const SYNC_INTERVAL := 6

var _session: NetworkSession
var _map: Node2D
var _enemies: Dictionary = {}
var _revision := 0
var _last_received := 0
var _frame := 0
var _started := false
var _active_markers: Dictionary = {}

func configure(session: NetworkSession, map_root: Node2D) -> void:
	reset_map()
	_session = session
	_map = map_root

func reset_map() -> void:
	_started = false
	for enemy in _enemies.values():
		if is_instance_valid(enemy): enemy.queue_free()
	_enemies.clear()
	_active_markers.clear()
	_map = null
	_session = null
	_revision = 0
	_last_received = 0
	_frame = 0

func start_match() -> void:
	if _session == null or not _session.is_host() or _map == null or _started: return
	_started = true
	refresh_spawns()

## Structure events may reveal or hide spawn markers after a star is taken.
## A killed enemy stays dead while its marker remains active.
func refresh_spawns() -> void:
	if not _started or _session == null or not _session.is_host(): return
	var visible := {}
	for room in _map.get_rooms():
		for marker in room.find_children("*", "Marker2D", true, false):
			if marker.get_script() != EnemySpawn or not marker.enabled \
					or not _marker_enabled_in_room(marker, room): continue
			var id := String(marker.spawn_id)
			visible[id] = true
			if not _active_markers.has(id):
				_spawn_enemy(id, String(marker.enemy_type), marker.global_position)
	for id in _active_markers.keys():
		if visible.has(id): continue
		var enemy: Enemy = _enemies.get(id) as Enemy
		_enemies.erase(id)
		if is_instance_valid(enemy): enemy.queue_free()
	_active_markers = visible
	_send_state()

func _marker_enabled_in_room(marker: Node, room: Node) -> bool:
	var current := marker
	while current != room:
		if current is CanvasItem and not (current as CanvasItem).visible: return false
		current = current.get_parent()
	return true

func get_targets() -> Dictionary:
	var targets := {}
	if _session == null or not _session.is_host(): return targets
	for id in _enemies:
		var enemy: Enemy = _enemies[id]
		if not is_instance_valid(enemy) or enemy.is_queued_for_deletion(): continue
		targets[StringName("enemy:" + String(id))] = {
			"actor": enemy, "life_id": 1, "dead": false, "guard": null}
	return targets

func send_current_state(peer_id: int) -> void:
	if _session == null or not _session.is_host() or not _started or peer_id <= 1: return
	_rpc_baseline.rpc_id(peer_id, String(_map.map_id), _revision, _snapshot())

func _physics_process(_delta: float) -> void:
	if not _started or _session == null or not _session.is_host(): return
	_frame += 1
	if _frame % SYNC_INTERVAL == 0: _send_state()

func _spawn_enemy(id: String, kind: String, position: Vector2) -> void:
	if id.is_empty() or kind != "basic" or _enemies.has(id): return
	var enemy := EnemyScene.instantiate() as Enemy
	enemy.name = "MapEnemy_" + id
	enemy.scale = Vector2(0.03, 0.03)
	enemy.health_item_drop_chance = 0.0 # Network loot needs the item authority.
	enemy.set_meta("map_enemy_id", id)
	_map.add_child(enemy)
	enemy.global_position = position
	_enemies[id] = enemy

func _snapshot() -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	for id in _enemies:
		var enemy: Enemy = _enemies[id]
		if not is_instance_valid(enemy) or enemy.is_queued_for_deletion(): continue
		entries.append({"id": String(id), "type": "basic",
			"position": enemy.global_position, "health": enemy.health,
			"flip_h": enemy.animated_sprite.flip_h})
	return entries

func _send_state() -> void:
	if _session == null or not _session.is_host() or _map == null: return
	_revision += 1
	var entries := _snapshot()
	for peer_id in multiplayer.get_peers():
		if not _session.get_identity_for_peer(peer_id).is_empty():
			_rpc_frame.rpc_id(peer_id, String(_map.map_id), _revision, entries)

@rpc("authority", "call_remote", "reliable", 3)
func _rpc_baseline(map_id: String, revision: int, entries: Array) -> void:
	_apply_state(map_id, revision, entries)

@rpc("authority", "call_remote", "unreliable_ordered", 2)
func _rpc_frame(map_id: String, revision: int, entries: Array) -> void:
	_apply_state(map_id, revision, entries)

func _apply_state(map_id: String, revision: int, entries: Array) -> void:
	if _session == null or _session.is_host() or _map == null \
			or multiplayer.get_remote_sender_id() != 1 \
			or map_id != String(_map.map_id) or revision <= _last_received: return
	_last_received = revision
	var seen := {}
	for entry_variant in entries:
		if not entry_variant is Dictionary: continue
		var entry: Dictionary = entry_variant
		var id := String(entry.get("id", ""))
		var position: Variant = entry.get("position")
		if id.is_empty() or entry.get("type") != "basic" \
				or not position is Vector2 or not position.is_finite(): continue
		seen[id] = true
		var enemy: Enemy = _enemies.get(id) as Enemy
		if not is_instance_valid(enemy):
			enemy = EnemyScene.instantiate() as Enemy
			enemy.name = "MapEnemy_" + id
			enemy.scale = Vector2(0.03, 0.03)
			_map.add_child(enemy)
			enemy.set_physics_process(false)
			enemy.collision_layer = 0
			enemy.collision_mask = 0
			var area := enemy.get_node("Area2D") as Area2D
			area.collision_layer = 0
			area.collision_mask = 0
			_enemies[id] = enemy
		enemy.global_position = position
		enemy.get_health_component().set_current(maxi(int(entry.get("health", 1)), 1))
		enemy.animated_sprite.flip_h = bool(entry.get("flip_h", false))
	for id in _enemies.keys():
		if seen.has(id): continue
		var enemy: Enemy = _enemies[id]
		_enemies.erase(id)
		if is_instance_valid(enemy): enemy.queue_free()
