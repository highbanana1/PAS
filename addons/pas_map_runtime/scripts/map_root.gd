@tool
extends Node2D

@export var map_id: String = "demo_map"
@export var version: int = 1
@export var test_seed: int = 42
@export var event_rules: Array[PASMapEventRule] = []
@export var room_layouts: Dictionary = {}
var _custom_scripts_activated := false

func get_rooms() -> Array[Node]:
	var result: Array[Node] = []
	for child in get_children():
		if child.has_method("get_room_id"):
			result.append(child)
	return result

## Called only after this machine opts in. Imported hooks are inert until then.
func activate_custom_scripts() -> bool:
	if _custom_scripts_activated: return true
	for hook in find_children("*", "Node", true, false):
		if hook is PASMapEventHook and not hook.activate_script(): return false
	_custom_scripts_activated = true
	return true

func dispatch_client_event(event_name: String, stars_picked: int) -> void:
	for hook in find_children("*", "Node", true, false):
		if hook is PASMapEventHook:
			hook.dispatch(event_name, {"stars_picked": stars_picked}, false)

func dispatch_room_enter(player_id: String, room_id: String, is_host: bool) -> void:
	for hook in find_children("*", "Node", true, false):
		if hook is PASMapEventHook:
			hook.dispatch("room_enter", {"player_id": player_id, "room_id": room_id}, is_host)

## Returns the action names applied. The caller supplies the authority RNG and
## a route callback so this map never decides network state on a client.
func apply_event(event_name: String, stars_picked: int, rng: RandomNumberGenerator,
		reroll_routes: Callable, is_host: bool = true) -> PackedStringArray:
	var applied := PackedStringArray()
	if event_rules.is_empty():
		# A new map still has the two core route events until rules are authored.
		if event_name == "match_start" or event_name == "star_pickup":
			reroll_routes.call()
			applied.append("reroll_doors")
	else:
		for rule in event_rules:
			if rule == null or rule.trigger != event_name or stars_picked < rule.minimum_stars:
				continue
			if rng.randf() > rule.chance:
				continue
			match rule.action:
				"reroll_doors":
					reroll_routes.call()
				"activate_variant", "deactivate_variant":
					var active := rule.action == "activate_variant"
					for variant in find_children("*", "Node2D", true, false):
						if variant is PASMapVariant and variant.variant_id == rule.variant_id:
							variant.set_active(active)
							break
			applied.append(rule.action)
	for hook in find_children("*", "Node", true, false):
		if hook is PASMapEventHook:
			hook.dispatch(event_name, {"stars_picked": stars_picked}, is_host)
	return applied
