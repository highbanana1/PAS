extends RefCounted
## Full checkpoints with a tick/revision watermark; old packets cannot resurrect
## pellets, regress guard state or re-own items.
var _epoch: int = 0
var _tick: int = -1
var _revision: int = -1
var _state: Dictionary = {}
var _players: Dictionary = {}

## 按比赛 epoch 清空旧检查点，防止上一局状态进入新局。
func configure(epoch: int) -> void:
	_epoch = epoch
	_tick = -1
	_revision = -1
	_state = {}
	_players = {}

## 只接受本局且未倒退的检查点，验证弹丸与事件结构，并复制数据供客户端读取。
func apply_packet(packet: Dictionary) -> bool:
	if int(packet.get("match_epoch", -1)) != _epoch or not packet.get("combat") is Dictionary:
		return false
	var tick := int(packet.get("server_tick", -1))
	var state: Dictionary = packet.combat
	var revision := int(state.get("revision", -1))
	if tick < _tick or revision < _revision or (tick == _tick and revision <= _revision):
		return false
	if not state.get("projectiles") is Array or not state.get("events") is Array:
		return false
	_tick = tick
	_revision = revision
	_state = state.duplicate(true)
	_players = packet.get("players", {}).duplicate(true)
	return true

## 返回完整战斗检查点的副本，供客户端表现读取。
func get_state() -> Dictionary:
	return _state.duplicate(true)

## 按稳定玩家 ID 读取战斗包中的精简玩家状态。
func get_player(player_id: String) -> Dictionary:
	return _players.get(player_id, {}).duplicate(true)

## 读取指定玩家的权威格挡资源快照。
func get_guard(player_id: StringName) -> Dictionary:
	var guards_variant: Variant = _state.get("guards", {})
	if not guards_variant is Dictionary:
		return {}
	var guard_variant: Variant = (guards_variant as Dictionary).get(String(player_id), {})
	return (guard_variant as Dictionary).duplicate(true) if guard_variant is Dictionary else {}

## 返回所有玩家的格挡快照。
func get_guards() -> Dictionary:
	var guards_variant: Variant = _state.get("guards", {})
	return (guards_variant as Dictionary).duplicate(true) if guards_variant is Dictionary else {}

## 返回物品权威快照。
func get_items() -> Dictionary:
	var items_variant: Variant = _state.get("items", {})
	return (items_variant as Dictionary).duplicate(true) if items_variant is Dictionary else {}

## 返回星星与撤离点权威快照。
func get_extraction() -> Dictionary:
	var value: Variant = _state.get("extraction", {})
	return (value as Dictionary).duplicate(true) if value is Dictionary else {}

## 返回比赛阶段、计时与结果快照。
func get_match() -> Dictionary:
	var value: Variant = _state.get("match", {})
	return (value as Dictionary).duplicate(true) if value is Dictionary else {}

## 按稳定物品 ID 查找单件物品。
func get_item(item_id: int) -> Dictionary:
	var items_variant: Variant = get_items().get("items", {})
	if not items_variant is Dictionary:
		return {}
	var item_variant: Variant = (items_variant as Dictionary).get(str(item_id), {})
	return (item_variant as Dictionary).duplicate(true) if item_variant is Dictionary else {}

## 筛选指定玩家持有的物品，用于本地背包显示。
func get_item_inventory(player_id: StringName) -> Array:
	var result: Array = []
	var items_variant: Variant = get_items().get("items", {})
	if not items_variant is Dictionary:
		return result
	for key: Variant in (items_variant as Dictionary).keys():
		var item_variant: Variant = items_variant[key]
		if not item_variant is Dictionary:
			continue
		var item: Dictionary = item_variant
		if String(item.get("owner", "")) != String(player_id):
			continue
		if String(item.get("state", "carried")) != "carried":
			continue
		result.append(item.duplicate(true))
	result.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.get("item_id", 0)) < int(b.get("item_id", 0)))
	return result

## 筛选仍在地图上的可拾取物品。
func get_world_items() -> Array:
	var result: Array = []
	var items_variant: Variant = get_items().get("items", {})
	if not items_variant is Dictionary:
		return result
	for key: Variant in (items_variant as Dictionary).keys():
		var item_variant: Variant = items_variant[key]
		if not item_variant is Dictionary:
			continue
		var item: Dictionary = item_variant
		if String(item.get("state", "")) == "world":
			result.append(item.duplicate(true))
	result.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.get("item_id", 0)) < int(b.get("item_id", 0)))
	return result

## 读取本包中的近战事件，供客户端播放反馈。
func get_melee_events() -> Array:
	var events_variant: Variant = _state.get("melee_events", [])
	return (events_variant as Array).duplicate(true) if events_variant is Array else []

## 读取玩家当前生命编号，以识别复活后的新生命。
func get_life_id(player_id: StringName) -> int:
	var player: Dictionary = get_player(String(player_id))
	return int(player.get("life_id", 0))

## 丢弃所有检查点和水位，供会话结束或切局时使用。
func clear() -> void:
	_state = {}
	_players = {}
