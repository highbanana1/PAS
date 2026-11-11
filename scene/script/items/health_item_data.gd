## 回血道具数据：完整使用可扩容，持续使用按消耗量回血。

extends "res://scene/script/items/item_data.gd"
## 对象创建时初始化默认数据，不依赖已经挂入场景树的节点。
func _init(amount: float = 30.0) -> void:
	kind = &"health"
	capacity = amount if is_finite(amount) and amount > 0.0 else 30.0
	remaining = capacity
	icon = preload("res://asset/pic/healthitem.png"); icon_region = Rect2(576,576,960,832)
## 声明回血道具可通过长按逐渐消耗储量。
func supports_continuous_use() -> bool: return true
## 完整道具按 E 使用时增加一格生命上限并消耗物品。
func use_once(actor: Node2D) -> bool:
	var cell: float = actor.health_per_cell
	if not is_full() or actor.max_hp + cell > cell * actor.MAX_HEALTH_CELLS: return false
	actor.max_hp += cell; actor.real_hp += cell; consume(remaining); return true
## 长按时按消耗储量恢复相应生命，返回实际恢复量。
func heal_continuously(actor: Node2D, amount: float) -> float:
	return actor.get_health_component().heal(amount)
