## 弹丸视觉副本：验证客户端弹丸显示响应权威事件而不自行决定伤害。
## 断言关注外部行为与最终状态，避免依赖私有实现细节。
extends SceneTree

var failures: Array[String] = []

## SceneTree 初始化后延迟执行测试，使根节点与资源可用。
func _initialize() -> void:
	_run.call_deferred()

## 打印断言结果并记录失败，最终统一决定退出码。
func check(ok: bool, label: String) -> void:
	print(('PASS: ' if ok else 'FAIL: ') + label)
	if not ok: failures.append(label)

## 依次建立场景与会话，执行本文件的网络断言。关键断言：验证客户端弹丸显示响应权威事件而不自行决定伤害。
func _run() -> void:
	var script = load('res://scene/script/network/pellet_view.gd')
	check(script != null, 'Network pellet presentation is loadable')
	if script != null:
		var view = script.new()
		root.add_child(view)
		var pellets: Array = []
		for i in range(5):
			pellets.append({'shot_id': 1, 'pellet_id': i, 'position': Vector2(20 + i, 30), 'velocity': Vector2.RIGHT * 700, 'origin': Vector2.ZERO})
		view.apply_projectiles(pellets)
		check(view.get_child_count() == 5, 'Five authority records create five visible pellets')
		var safe := true
		for child in view.get_children():
			safe = safe and child is Sprite2D and child.get_child_count() == 0 and child.get_script() == null
		check(safe, 'Presentation contains no collision or damage scripts')
		view.apply_projectiles(pellets)
		check(view.get_child_count() == 5, 'Repeated checkpoint does not duplicate pellets')
		pellets[0]['position'] = Vector2(4000, 3000)
		view.apply_projectiles(pellets)
		check(view.get_child(0).global_position == Vector2(4000, 3000), 'Offscreen authority position stays visible in state')
		view.apply_projectiles([])
		check(view.get_child_count() == 0, 'Authority removal clears every visual immediately')
		view.free()
	print('RESULT: ', failures.size(), ' failures')
	quit(0 if failures.is_empty() else 1)
