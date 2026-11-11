## 单机入口：初始化场景中的角色与基础界面。

extends Node2D

const OfflineAuthority = preload("res://scene/script/network/offline_authority_adapter.gd")

var authority_adapter: Node

## 节点进入场景树时取得子节点、连接信号并建立初始状态。
func _ready() -> void:
	# The overlay belongs to this viewport's local player, not every player.
	$DeathScreen.bind_actor($CharacterBody2D)
	$CombatHUD.bind_actor($CharacterBody2D)
	# Keep the old direct entry only as the compatibility fallback for actors
	# that are not bound here. The host's local input goes through this queue.
	authority_adapter = OfflineAuthority.new()
	authority_adapter.name = "OfflineAuthority"
	add_child(authority_adapter)
	authority_adapter.bind_actor($CharacterBody2D, &"local")
