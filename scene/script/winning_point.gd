## 星星实体：在地面、角色携带与桌面绑定之间切换视觉归属。

extends Area2D
const Carryable = preload("res://scene/script/components/carryable_component.gd")
@export var network_entity_id: String = ""
@export var float_offset_y: float = -30.0
var network_controlled: bool = false
var _carryable = Carryable.new()
var is_picked: bool:
	get: return is_instance_valid(_carryable.holder)
var ref: Node2D:
	get: return _carryable.holder

## 对象创建时初始化默认数据，不依赖已经挂入场景树的节点。
func _init() -> void:
	_carryable.name = "CarryableComponent"
	add_child(_carryable)

## 返回星星的可携带模块，用于拾取与交付。
func get_carryable_component() -> Node:
	return _carryable

## 节点进入场景树时取得子节点、连接信号并建立初始状态。
func _ready() -> void:
	add_to_group("network_star")
	_carryable.configure(self, float_offset_y)
	body_entered.connect(_on_player_touch)

## 离线携带时每帧跟随角色；联网表现由权威星星状态更新。
func _process(_delta: float) -> void:
	if network_controlled: return
	_carryable.offset_y = float_offset_y
	_carryable.follow()

## 离线时检查附近角色并尝试拾取星星。
func _physics_process(_delta: float) -> void:
	if network_controlled: return
	_carryable.settle_pickup()

## 离线角色接触星星时尝试由角色携带模块拾取。
func _on_player_touch(body: Node2D) -> void:
	if network_controlled: return
	if body.is_in_group("player") and body.has_method("get_carry_component"):
		body.get_carry_component().try_pick_up(self)

## 联机时停用本地拾取规则，由权威星星状态控制表现。
func set_network_controlled(enabled: bool) -> void:
	network_controlled = enabled
	if not enabled: visible = true

## 把 FREE、CARRIED、BOUND 或 CONSUMED 权威状态映射到星星节点。
func apply_network_star(state: Dictionary, carrier: Node2D = null) -> void:
	if not network_controlled: return
	if state.is_empty():
		visible = false
		return
	var phase := String(state.get("state", "FREE"))
	visible = phase != "CONSUMED"
	if phase == "CARRIED" and is_instance_valid(carrier):
		global_position = carrier.global_position + Vector2(0, float_offset_y)
	elif state.get("position") is Vector2:
		global_position = state["position"]

## 解除星星与角色的携带关系；可携带模块负责更新地面状态。
func drop_from_carrier() -> void:
	_carryable.release()

## 尝试将携带物交给接收目标，成功后清除携带状态。
func deliver_to(table: Area2D) -> bool:
	if not is_instance_valid(table) or not table.has_method("get_delivery_receiver"): return false
	return table.get_delivery_receiver().accept(self)
