class_name SpectatorController
extends Camera2D

## 只控制本地观战镜头；玩家状态始终从权威桥或客户端副本读取。
var _target_id: String = ""

func get_target_id() -> String:
	return _target_id

## 本地玩家尚未撤离时使用其角色镜头；撤离后跟随可观战的其他角色。
func update_view(local_id: String, actors: Dictionary, bridge: MatchNetworkBridge) -> void:
	if bridge == null or local_id.is_empty() or not actors.has(local_id): return
	var local_actor: Node = actors[local_id]
	if not is_instance_valid(local_actor): return
	var own_camera := local_actor.get_node_or_null("Camera2D") as Camera2D
	if not bool(_player_state(local_id, bridge).get("extracted", false)):
		if enabled:
			enabled = false
			if own_camera != null:
				own_camera.enabled = true
				own_camera.make_current()
		return
	if own_camera != null: own_camera.enabled = false
	if not enabled:
		enabled = true
		make_current()
	if not can_spectate(_target_id, local_id, actors, bridge):
		cycle_target(local_id, actors, bridge)
	if can_spectate(_target_id, local_id, actors, bridge):
		global_position = actors[_target_id].global_position

## Tab 在稳定玩家 ID 顺序中轮换目标；无有效目标时清空选择。
func cycle_target(local_id: String, actors: Dictionary, bridge: MatchNetworkBridge) -> void:
	var candidates: Array[String] = []
	for raw_id: Variant in actors.keys():
		var id := String(raw_id)
		if can_spectate(id, local_id, actors, bridge): candidates.append(id)
	candidates.sort()
	if candidates.is_empty():
		_target_id = ""
		return
	var index := candidates.find(_target_id)
	_target_id = candidates[(index + 1) % candidates.size()]

## 旧房间关闭时清除目标，避免下次建房沿用旧玩家 ID。
func reset_view() -> void:
	_target_id = ""
	enabled = false

func _player_state(player_id: String, bridge: MatchNetworkBridge) -> Dictionary:
	if bridge.is_host_authority():
		return bridge.get_authority().get_snapshot(StringName(player_id))
	return bridge.get_replica_state(StringName(player_id))

## 返回候选角色是否仍存在、不是自己且尚未撤离。
func can_spectate(player_id: String, local_id: String, actors: Dictionary,
		bridge: MatchNetworkBridge) -> bool:
	if player_id.is_empty() or player_id == local_id or not actors.has(player_id): return false
	var actor: Node = actors[player_id]
	if not is_instance_valid(actor) or actor.is_queued_for_deletion(): return false
	return not bool(_player_state(player_id, bridge).get("extracted", false))
