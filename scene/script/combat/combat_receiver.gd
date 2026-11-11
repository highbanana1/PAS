## 受击入口：先尝试格挡，再把未挡住的伤害交给生命模块。

class_name CombatReceiver
extends Node

const Context = preload("res://scene/script/combat/attack_context.gd")
const DefaultRules = preload("res://scene/resources/default_melee_guard_rules.tres")
signal attack_received(context: RefCounted, result: int)
var actor: Node2D
var health: Node
var _guard: Callable
## Set by the player scene; enemies and test actors keep zero unless configured.
var cell_break_invincibility_time: float = 0.0
var _cell_invincibility_remaining: float = 0.0

## 绑定受击角色、生命模块与可选格挡回调，建立攻击结算顺序。
func configure(owner_actor: Node2D, health_component: Node, block_handler: Callable = Callable()) -> void:
	actor = owner_actor
	health = health_component
	_guard = block_handler
	reset_cell_invincibility()

## The host and offline actor each advance their own protection without pausing the world.
func _physics_process(delta: float) -> void:
	if is_finite(delta) and delta > 0.0:
		_cell_invincibility_remaining = maxf(_cell_invincibility_remaining - delta, 0.0)

func is_cell_invincible() -> bool:
	return _cell_invincibility_remaining > 0.0

func reset_cell_invincibility() -> void:
	_cell_invincibility_remaining = 0.0

## 处理一次攻击，先尝试格挡，再对生命值结算剩余伤害。
func receive_attack(context: RefCounted) -> int:
	if context == null or not is_instance_valid(actor) or not is_instance_valid(health): return Context.Result.IGNORED
	if not is_finite(context.amount) or context.amount <= 0.0 or not context.origin.is_finite(): return Context.Result.IGNORED
	if health.current <= 0.0 or actor.get("is_dead") == true: return Context.Result.IGNORED
	var result: int
	if context.blockable and _guard.is_valid() and _guard.call(context.origin, context.kind):
		result = Context.Result.BLOCKED
	else:
		if is_cell_invincible(): return Context.Result.IGNORED
		var config: Dictionary = actor.get_authority_combat_config() if actor.has_method("get_authority_combat_config") else DefaultRules.to_authority_config()
		var damage_rules: Dictionary = config.get("damage", {})
		var pvp: bool = actor.is_in_group("player") and is_instance_valid(context.source) and context.source.is_in_group("player")
		var multiplier: float = float(damage_rules.get("pvp_multiplier" if pvp else "pve_multiplier", 1.0))
		if pvp and context.kind == &"sword":
			multiplier *= float(damage_rules.get("sword_pvp_multiplier", 1.0))
		var amount: float = context.amount * multiplier
		if amount <= 0.0: return Context.Result.IGNORED
		var previous_health: float = health.current
		health.apply_damage(amount)
		var cell_size: float = health.damage_cell_size
		if health.current > 0.0 and is_finite(cell_size) and cell_size > 0.0 \
				and ceili(health.current / cell_size) < ceili(previous_health / cell_size) \
				and is_finite(cell_break_invincibility_time) and cell_break_invincibility_time > 0.0:
			_cell_invincibility_remaining = cell_break_invincibility_time
		result = Context.Result.KILLED if health.current <= 0.0 else Context.Result.DAMAGED
	attack_received.emit(context, result)
	return result

## 静态入口：找到目标的受击接收器，再递交攻击上下文。
static func deliver(target: Node2D, context: RefCounted) -> int:
	if not is_instance_valid(target) or target.is_queued_for_deletion(): return Context.Result.IGNORED
	if not target.has_method("get_combat_receiver"): return Context.Result.IGNORED
	var receiver = target.get_combat_receiver()
	if not is_instance_valid(receiver): return Context.Result.IGNORED
	return receiver.receive_attack(context)
