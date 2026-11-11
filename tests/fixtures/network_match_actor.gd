## 真实 ENet 测试的最小角色替身：提供 CharacterMotor、生命和副本应用接口。
extends CharacterBody2D

## Minimal loadable actor fixture for the Ticket 02B1 two-process test. It uses
## the real CharacterMotor movement rules but stays free of weapon, item and
## presentation dependencies. MatchAuthority owns its movement; the client
## replica only mirrors the state carried by authoritative snapshots.

const Motor = preload("res://scene/script/components/character_motor.gd")

@export var respawn_delay: float = 999.0
@export var max_hp: float = 150.0
@export var real_hp: float = 150.0
@export var is_dead: bool = false
@export var is_locally_controlled: bool = true
@export var authority_controlled: bool = false
@export var spawn_position: Vector2 = Vector2.ZERO

var _motor

## 初始化角色所需的碰撞与基础属性。
func _init() -> void:
	_motor = Motor.new()
	_motor.name = "CharacterMotor"
	add_child(_motor)

## 把测试角色组件接入场景树。
func _ready() -> void:
	collision_layer = 2
	collision_mask = 1
	if get_node_or_null("CollisionShape2D") == null:
		var shape := CollisionShape2D.new()
		shape.name = "CollisionShape2D"
		var rectangle := RectangleShape2D.new()
		rectangle.size = Vector2(18.0, 42.0)
		shape.shape = rectangle
		add_child(shape)
	_motor.configure(self)
	spawn_position = global_position
	set_physics_process(true)

## 返回运动组件，让 MatchAuthority 使用正式运动接口。
func get_motor() -> Node:
	return _motor

## 明确返回 null：此简化角色没有独立复活组件，由 respawn() 提供测试行为。
func get_respawn_component() -> Node:
	return null

## 切换此角色是否由房主权威推进。
func set_authority_controlled(enabled: bool) -> void:
	authority_controlled = enabled

## 故意不自行移动；位置只能由 MatchAuthority 调用运动模块推进。
func _physics_process(_delta: float) -> void:
	# MatchAuthority drives the body through motor.tick/move_and_slide. The
	# fixture never moves itself, which prevents a hidden local input path.
	pass

## 恢复角色生命和出生位置，用于死亡复活情景。
func respawn(at_position: Vector2) -> void:
	global_position = at_position
	velocity = Vector2.ZERO
	is_dead = false
	real_hp = max_hp
	_motor.reset_state()

## 制造死亡状态，测试权威生命转换。
func force_dead() -> void:
	is_dead = true
	real_hp = 0.0
	velocity = Vector2.ZERO
	_motor.reset_state()

## 将网络副本状态应用到客户端角色外观。
func apply_replica_state(state: Dictionary) -> void:
	if state.has("position"):
		global_position = state["position"]
	if state.has("velocity"):
		velocity = state["velocity"]
	if state.has("dead"):
		is_dead = bool(state["dead"])
	if state.has("health"):
		real_hp = float(state["health"])
