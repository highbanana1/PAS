extends Node
class_name PASMapHazardAuthority

## Samples tagged trap tiles only on the host. Area2D traps use their own
## body_entered signal; this component covers the TileSet custom-data preset.
const TileHazards = preload("res://addons/pas_map_runtime/scripts/tile_hazard_system.gd")
const SafeFloor = preload("res://addons/pas_map_runtime/scripts/safe_floor.gd")
const COOLDOWN_TICKS := 30

var _map: Node2D
var _bridge: MatchNetworkBridge
var _actor_resolver: Callable
var _room_resolver: Callable
var _next_hit_tick: Dictionary = {}
var _room_bottoms: Dictionary = {}

func configure(map_root: Node2D, bridge: MatchNetworkBridge,
		actor_resolver: Callable, room_resolver: Callable = Callable()) -> void:
	_map = map_root
	_bridge = bridge
	_actor_resolver = actor_resolver
	_room_resolver = room_resolver
	_next_hit_tick.clear()
	refresh_room_bottoms()

func refresh_room_bottoms() -> void:
	_room_bottoms.clear()
	if _map == null: return
	for room in _map.get_rooms():
		_room_bottoms[String(room.get_room_id())] = SafeFloor.lowest_floor_y(room)

func reset_map() -> void:
	_map = null
	_bridge = null
	_actor_resolver = Callable()
	_room_resolver = Callable()
	_next_hit_tick.clear()
	_room_bottoms.clear()

func _physics_process(_delta: float) -> void:
	if _map == null or _bridge == null \
			or String(_bridge.get_match_state().get("phase", "")) != "running":
		return
	var authority = _bridge.get_authority()
	var tick: int = authority.get_tick()
	for player_id: StringName in authority.get_player_ids():
		var key := String(player_id)
		var actor: Node2D = _actor_resolver.call(key) as Node2D
		if not is_instance_valid(actor) or actor.get("is_dead") == true:
			continue
		var room_id := String(_room_resolver.call(key)) if _room_resolver.is_valid() else ""
		if actor is CharacterBody2D and (actor as CharacterBody2D).is_on_floor():
			var hazardous := false
			for room in _map.get_rooms():
				if room_id != "" and String(room.get_room_id()) != room_id: continue
				for node in room.find_children("*", "TileMapLayer", true, false):
					if not TileHazards.sample(node as TileMapLayer,
							actor.global_position + Vector2(0, 14)).is_empty(): hazardous = true
			if not hazardous: actor.set_meta("pas_last_safe_floor", actor.global_position)
		if tick < int(_next_hit_tick.get(key, 0)): continue
		if actor.has_meta("pas_last_safe_floor") and _room_bottoms.has(room_id) \
				and float(_room_bottoms[room_id]) > -INF \
				and actor.global_position.y > float(_room_bottoms[room_id]) + 80.0:
			actor.global_position = actor.get_meta("pas_last_safe_floor")
			(actor as CharacterBody2D).velocity = Vector2.ZERO
			_next_hit_tick[key] = tick + COOLDOWN_TICKS
			continue
		for room in _map.get_rooms():
			if room_id != "" and String(room.get_room_id()) != room_id: continue
			if TileHazards.apply_to(actor, room, true):
				_next_hit_tick[key] = tick + COOLDOWN_TICKS
				break
