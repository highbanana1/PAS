## 角色携带能力：拾取、掉落和交付星星。

class_name CarryComponent
extends Node
signal item_changed(item: Area2D)
var actor: Node2D
var item: Area2D

## 记录携带者角色，后续拾取与掉落都使用此引用。
func configure(owner_actor: Node2D) -> void:
	actor = owner_actor

## 检查目标是否可拾取，成功后转移归属。
func try_pick_up(candidate: Area2D) -> bool:
	if not is_instance_valid(actor) or actor.get("is_dead") == true or is_instance_valid(item): return false
	if not is_instance_valid(candidate) or not candidate.has_method("get_carryable_component"): return false
	var carryable = candidate.get_carryable_component()
	if not carryable.attach_to(actor, self): return false
	item = candidate
	item_changed.emit(item)
	return true

## 把当前携带物从角色解绑并留在世界中。
func drop() -> void:
	if is_instance_valid(item): item.get_carryable_component().release()
	clear_item()

## 清除物品的暂时状态，避免延续到下一次使用。
func clear_item() -> void:
	item = null
	item_changed.emit(null)

## 尝试将携带物交给接收目标，成功后清除携带状态。
func deliver_to(receiver: Node) -> bool:
	if not is_instance_valid(item) or not is_instance_valid(receiver): return false
	return receiver.accept(item)
