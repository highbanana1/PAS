extends RefCounted
class_name PASMapHazardHit

## The host and offline play share one non-blockable hazard entry. Editor test
## actors can provide receive_map_hazard; PAS actors use CombatReceiver so cell
## damage caps, invulnerability and hurt feedback stay in the existing path.
const Context = preload("res://scene/script/combat/attack_context.gd")
const Receiver = preload("res://scene/script/combat/combat_receiver.gd")

static func apply_to(body: Node2D, damage: int, bounce: Vector2,
		origin: Vector2) -> bool:
	if not is_instance_valid(body) or body.is_queued_for_deletion() or damage <= 0:
		return false
	if body.has_method("receive_map_hazard"):
		body.receive_map_hazard(damage, bounce)
		return true
	if not body.has_method("get_combat_receiver"):
		return false
	var result: int = Receiver.deliver(body,
		Context.new(float(damage), origin, null, false, &"hazard"))
	if result != Context.Result.KILLED and body is CharacterBody2D \
			and not body.is_queued_for_deletion() and body.get("is_dead") != true:
		if body.is_in_group("player") and body.has_meta("pas_last_safe_floor"):
			body.global_position = body.get_meta("pas_last_safe_floor")
			(body as CharacterBody2D).velocity = Vector2.ZERO
		else:
			(body as CharacterBody2D).velocity = bounce
	return true
