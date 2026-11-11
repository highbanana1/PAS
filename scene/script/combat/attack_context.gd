## 一次攻击的数据：携带伤害、来源、攻击者与是否可格挡。

class_name AttackContext
extends RefCounted

enum Result { IGNORED, BLOCKED, DAMAGED, KILLED }
var amount: float
var origin: Vector2
var source: Node2D
var blockable: bool
var kind: StringName = &"melee"

## 对象创建时初始化默认数据，不依赖已经挂入场景树的节点。
func _init(damage: float = 0.0, attack_origin: Vector2 = Vector2.ZERO, attacker: Node2D = null, can_block: bool = true, attack_kind: StringName = &"melee") -> void:
	amount = damage
	origin = attack_origin
	source = attacker
	blockable = can_block
	kind = attack_kind
