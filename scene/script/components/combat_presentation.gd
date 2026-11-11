## 战斗表现接口：接收命中与格挡事件并触发本地效果。

class_name CombatPresentation
extends Node
const Feedback = preload("res://scene/script/combat_feedback.gd")
var _actor: Node2D
var _guard: Node

## 绑定角色和格挡信号，用于局部火花等视觉反馈。
func configure(actor: Node2D, _weapons: Node, guard: Node) -> void:
	if is_instance_valid(_guard) and _guard.blocked.is_connected(_on_blocked): _guard.blocked.disconnect(_on_blocked)
	_actor = actor
	_guard = guard
	_guard.blocked.connect(_on_blocked)

## 收到格挡成功信号时生成局部火花表现。
func _on_blocked(direction: Vector2) -> void:
	if is_instance_valid(_actor): Feedback.show_block(_actor, direction)
