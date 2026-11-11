## 一次性跳跃道具：补充一次空中跳跃后消耗。

extends "res://scene/script/items/item_data.gd"
## 对象创建时初始化默认数据，不依赖已经挂入场景树的节点。
func _init() -> void:
	kind = &"jump"
	icon = preload("res://asset/pic/jumpitem.png"); icon_region = Rect2(192,128,1664,1664)
## 消耗跳跃道具，为角色补充一次空中跳跃。
func use_once(actor: Node2D) -> bool:
	if remaining <= 0.0 or not actor.get_motor().grant_extra_air_jump(): return false
	consume(1.0); return true
