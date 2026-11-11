## 撤离桌子：接收携带的星星并作为地图撤离点。

extends Area2D
const Delivery = preload("res://scene/script/components/delivery_receiver.gd")
@export var network_entity_id: String = ""
@export_range(1.0, 512.0, 1.0, "suffix:px") var extraction_radius: float = 48.0
var network_controlled: bool = false
var _delivery = Delivery.new()
var win_countdown: bool = false
var wp: Area2D:
	get: return _delivery.item

## 对象创建时初始化默认数据，不依赖已经挂入场景树的节点。
func _init() -> void:
	_delivery.name = "DeliveryReceiver"
	add_child(_delivery)

## 节点进入场景树时取得子节点、连接信号并建立初始状态。
func _ready() -> void:
	_delivery.configure(self)

## 返回桌子的星星接收模块。
func get_delivery_receiver() -> Node:
	return _delivery

## 离线时持续检查桌子范围内的角色；联网时由权威撤离逻辑接管。
func _physics_process(_delta: float) -> void:
	if network_controlled: return
	if is_instance_valid(wp): return
	for body in get_overlapping_bodies():
		_on_body_entered(body)
		if is_instance_valid(wp): break

## 离线角色进入桌子区域时尝试接收其携带的星星。
func _on_body_entered(body: Node2D) -> void:
	if network_controlled: return
	if not body.is_in_group("player") or not body.has_method("get_carry_component"): return
	body.get_carry_component().deliver_to(_delivery)

## 联机时停用桌子本地交付检测，交给房主权威模块。
func set_network_controlled(enabled: bool) -> void:
	network_controlled = enabled
