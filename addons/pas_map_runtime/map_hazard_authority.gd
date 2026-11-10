extends Node
class_name PASMapHazardAuthority

## Samples tagged trap tiles only on the host. Area2D traps use their own
## body_entered signal; this component covers the TileSet custom-data preset.
const TileHazards = preload("res://addons/pas_map_runtime/scripts/tile_hazard_system.gd")
const COOLDOWN_TICKS := 30

var _map: Node2D
var _bridge: MatchNetworkBridge
var _actor_resolver: Callable
var _next_hit_tick: Dictionary = {}

func configure(map_root: Node2D, bridge: MatchNetworkBridge,
		actor_resolver: Callable) -> void:
	_map = map_root
	_bridge = bridge
	_actor_resolver = actor_resolver
	_next_hit_tick.clear()

func reset_map() -> void:
	_map = null
	_bridge = null
	_actor_resolver = Callable()
	_next_hit_tick.clear()

func _physics_process(_delta: float) -> void:
	if _map == null or _bridge == null \
			or String(_bridge.get_match_state().get("phase", "")) != "running":
		return
	var authority = _bridge.get_authority()
	var tick: int = authority.get_tick()
	for player_id: StringName in authority.get_player_ids():
		var key := String(player_id)
		if tick < int(_next_hit_tick.get(key, 0)): continue
		var actor: Node2D = _actor_resolver.call(key) as Node2D
		if not is_instance_valid(actor) or actor.get("is_dead") == true:
			continue
		for room in _map.get_rooms():
			if TileHazards.apply_to(actor, room, true):
				_next_hit_tick[key] = tick + COOLDOWN_TICKS
				break
