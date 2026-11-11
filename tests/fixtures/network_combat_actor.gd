## 用于战斗联机测试的简化角色：连接生命、受击入口和复活能力；不代表正式玩家场景。
extends "res://tests/fixtures/network_match_actor.gd"
const Health = preload("res://scene/script/components/health_component.gd")
const Receiver = preload("res://scene/script/combat/combat_receiver.gd")
var health_component = Health.new()
var receiver = Receiver.new()
var damage_values: Array[float] = []
## Contact-only compatibility fields; weapon damage must neither read nor
## consume these.
var hitable: bool = true
var hitcooltimer: float = 0.0
var contact_invincibility_time: float = 3.0
## 挂载生命与受击子节点，让权威战斗代码可通过正式接口访问。
func _ready() -> void:
	super._ready()
	add_child(health_component)
	add_child(receiver)
	health_component.configure(150.0)
	health_component.damage_cell_size = 30.0
	health_component.changed.connect(_health_changed)
	receiver.configure(self, health_component)
	set_physics_process(false)
## 把生命模块变化同步到测试角色公开血量字段。
func _health_changed(current: float, maximum: float) -> void:
	real_hp = current
	max_hp = maximum
	is_dead = current <= 0.0
	damage_values.append(current)
## 向权威模块提供生命组件。
func get_health_component() -> Node:
	return health_component
## 向子弹和近战裁决提供统一受击入口。
func get_combat_receiver() -> Node:
	return receiver
## Authority-managed respawn restores the fixture's existing five-cell health
## and movement state without touching contact-invincibility fields.
## 在指定位置重置死亡、生命和速度，模拟正式复活。
func respawn(at_position: Vector2) -> void:
	global_position = at_position
	velocity = Vector2.ZERO
	health_component.set_current(health_component.maximum)
	real_hp = health_component.current
	max_hp = health_component.maximum
	is_dead = false
	_motor.reset_state()
