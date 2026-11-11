class_name InventoryReplica
extends RefCounted

const HealthData = preload("res://scene/script/items/health_item_data.gd")
const JumpData = preload("res://scene/script/items/jump_item_data.gd")

## 客户端背包适配器：把房主物品记录转换为本地数据，不决定拾取或使用结果。
var _last_signature: String = ""

## 按 item_id 排序以消除包内顺序差异；重复快照不重复清空背包或发信号。
func apply(records: Array, inventory: Node) -> void:
	var normalized: Array = []
	for record_variant: Variant in records:
		if record_variant is Dictionary:
			normalized.append(record_variant)
	normalized.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.get("item_id", 0)) < int(b.get("item_id", 0)))
	var signature := JSON.stringify(normalized)
	if signature == _last_signature: return
	_last_signature = signature
	inventory.cancel_use()
	for item in inventory.items:
		if item != null: item.holder = null
	inventory.items.clear()
	for record: Dictionary in normalized:
		var item_type := String(record.get("type", ""))
		var capacity := float(record.get("capacity", 0.0))
		var remaining := float(record.get("remaining", 0.0))
		var data: RefCounted
		if item_type == "health":
			data = HealthData.new(capacity)
		elif item_type == "jump":
			data = JumpData.new()
		else:
			continue
		data.item_id = int(record.get("item_id", 0))
		data.revision = int(record.get("revision", 0))
		if is_finite(capacity) and capacity > 0.0:
			data.capacity = capacity
		data.remaining = clampf(remaining, 0.0, capacity if capacity > 0.0 else data.capacity)
		inventory.add_item(data)
	inventory.changed.emit()
