## 武器共同接口：定义启用、瞄准、攻击、中断与重置行为。

class_name WeaponBase
extends Node2D
signal attack_resolved(target: Node2D, result: int)
var actor: Node2D
var controller: Node
var active: bool = false
var supports_guard: bool = false
var aim_direction: Vector2 = Vector2.RIGHT

## 保存武器所属角色和控制器，供具体武器访问共同状态。
func configure(owner_actor: Node2D, weapon_controller: Node = null) -> void:
	actor = owner_actor
	controller = weapon_controller

## 切换此武器的可见性与输入响应。
func set_active(enabled: bool) -> void:
	active = enabled
	visible = enabled
	set_process(enabled)
	if not enabled: cancel_attack()

## 按照目标方向更新武器朝向与表现。
func aim(direction: Vector2) -> void:
	if not direction.is_zero_approx() and direction.is_finite(): aim_direction = direction.normalized()

## 只检查当前武器是否允许开火或挥砍，不发起攻击。
func can_attack() -> bool:
	return active and is_instance_valid(actor) and not actor.is_queued_for_deletion() and actor.get("is_dead") != true

## 发起当前武器的一次攻击；返回是否真正开始。
func attack(_direction: Vector2) -> bool:
	return false

## 查询武器是否仍处于攻击或上膛周期。
func is_busy() -> bool:
	return false

## 中断正在进行的攻击或蓄势，并清理相关表现。
func cancel_attack() -> void:
	pass

## 清除临时状态并恢复初值，供复活或重新开局调用。
func reset_state() -> void:
	cancel_attack()
