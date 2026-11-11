## 通用顺位背包：管理槽位、选中项、拾取、使用与死亡掉落。

extends Node
signal changed()
var actor: Node2D
var items: Array = []
var selected: bool = true
var selected_index: int = 0
var auto_pickup_enabled: bool = true
var _pickup_wait: float = 0.0
var using_continuously: bool = false
@export_range(1, 3, 1) var slot_count: int = 3
@export_range(0.1, 30.0, 0.1) var use_duration: float = 2.0
## 记录背包所属角色，拾取和使用前会检查其状态。
func configure(owner_actor: Node2D) -> void: actor = owner_actor
## 确认拥有者仍存活；死亡时拒绝使用与拾取。
func _alive() -> bool: return is_instance_valid(actor) and actor.get("is_dead") != true
## 返回当前选中槽位的物品数据；空槽时不制造物品。
func current_item() -> RefCounted:
	return items[selected_index] if selected and selected_index >= 0 and selected_index < items.size() else null
## 把物品按顺位放入首个可用槽位；满背包时保持原物品。
func add_item(item: RefCounted) -> bool:
	if not _alive() or item == null or not is_finite(item.remaining) or item.remaining <= 0.0 or items.size() >= slot_count: return false
	if item.holder != null and is_instance_valid(item.holder.get_ref()): return false
	item.holder = weakref(self); items.append(item); changed.emit(); return true
## 短按数字键时只切换选中槽位，不立即消耗道具。
func select_item(index: int = 0) -> void:
	if not _alive() or index < 0 or index >= slot_count: return
	cancel_use(); selected = true; selected_index = index; changed.emit()
## 取消当前选择并停止正在进行的持续使用。
func deselect_item() -> void:
	selected = false; cancel_use(); changed.emit()
## 一次性使用选中物品；只有物品规则允许时才扣除。
func use_selected() -> bool:
	var item = current_item()
	if not _alive() or item == null or not item.use_once(actor): return false
	if is_zero_approx(item.remaining): _remove_selected()
	else: changed.emit()
	return true
## 开始长按使用，后续由时间步逐渐消耗道具。
func begin_continuous_use() -> void:
	var item = current_item()
	using_continuously = _alive() and item != null and item.supports_continuous_use()
## 按经过时间扣除道具储量并换算实际恢复量。
func tick_continuous_use(delta: float) -> void:
	if not _alive(): cancel_use(); return
	var item = current_item()
	if not using_continuously or item == null or not is_finite(delta) or delta <= 0.0: return
	var request: float = minf(item.remaining, item.capacity * delta / maxf(use_duration, 0.1))
	var restored: float = item.heal_continuously(actor, request)
	item.consume(restored)
	if is_zero_approx(item.remaining): _remove_selected()
	elif restored > 0.0: changed.emit()
## 移除已耗尽的选中物品并刷新槽位状态。
func _remove_selected() -> void:
	items[selected_index].holder = null; items.remove_at(selected_index)
	selected_index = mini(selected_index, maxi(items.size() - 1, 0))
	cancel_use(); changed.emit()
## 停止当前长按使用，保留尚未消耗的物品储量。
func cancel_use() -> void: using_continuously = false
## 取出背包全部物品，供死亡时在权威世界生成掉落。
func take_all_items() -> Array:
	cancel_use(); selected = false; selected_index = 0
	var result := items.duplicate()
	for item in result: item.holder = null
	items.clear(); changed.emit(); return result
## 检查目标是否可拾取，成功后转移归属。
func try_pick_up(pickup: Node2D) -> bool:
	return _alive() and is_instance_valid(pickup) and pickup.has_method("try_pick_up") and pickup.try_pick_up(actor)
## 在拾取范围内寻找最近可用道具并尝试收入背包。
func pick_up_nearest() -> bool:
	if not _alive(): return false
	var candidates: Array = []
	for pickup in get_tree().get_nodes_in_group("world_item_pickup"):
		if pickup.can_pick_up(actor): candidates.append(pickup)
	candidates.sort_custom(func(a,b):
		var da: float = a.global_position.distance_squared_to(actor.global_position)
		var db: float = b.global_position.distance_squared_to(actor.global_position)
		return a.get_instance_id() < b.get_instance_id() if is_equal_approx(da,db) else da < db)
	return not candidates.is_empty() and try_pick_up(candidates[0])

## 切换自动拾取开关，玩家可按 T 控制。
func toggle_auto_pickup() -> bool:
	auto_pickup_enabled = not auto_pickup_enabled
	_pickup_wait = 0.0
	changed.emit()
	return auto_pickup_enabled

## 有空槽时周期检查附近道具，不会越过容量限制。
func tick_auto_pickup(delta: float) -> void:
	if not _alive() or not auto_pickup_enabled or items.size() >= slot_count or not is_finite(delta) or delta <= 0.0: return
	_pickup_wait -= delta
	if _pickup_wait > 0.0: return
	_pickup_wait = 0.15
	# Bounded by slot capacity; successful pickups leave the world group immediately.
	while items.size() < slot_count and pick_up_nearest(): pass
