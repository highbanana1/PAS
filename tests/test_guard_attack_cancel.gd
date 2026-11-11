## 学习注释：本 SceneTree 测试验证攻击取消格挡及武器隔离；直接运行此脚本即可得到 PASS/FAIL 与 RESULT。
## 阅读顺序：先看场景和模拟输入的构造，再看每个 check 对外部行为的断言。
extends SceneTree
var failures: Array[String] = []
## 等待 SceneTree 根节点就绪后再启动测试，避免过早访问场景。
func _initialize() -> void: run.call_deferred()
## 记录一次可观察行为的断言；失败会计入最终 RESULT。
func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok: failures.append(label)
## 组织攻击取消格挡及武器隔离的测试场景，最后根据失败数设置进程退出码。
func run() -> void:
	var game = load("res://scene/main.tscn").instantiate()
	root.add_child(game); current_scene = game
	var p = game.get_node("CharacterBody2D")
	p.set_physics_process(false); game.get_node("enemy").set_physics_process(false)
	var w = p.get_weapon_controller(); w.set_process(false); w.equip_weapon(1)
	var sword = p.get_node("Sword"); sword.set_physics_process(false)
	var guard = p.get_guard_component()
	w.set_guarding(true, Vector2.RIGHT)
	check(w.attack(Vector2.RIGHT) and sword.is_swinging and not w.is_guarding, "Attack command immediately cancels guard and starts one swing")
	w.set_guarding(true)
	check(not w.is_guarding, "A swing cannot be interrupted by held guard input")
	sword.reset_state(); w.set_guarding(true)
	await process_frame
	Input.action_press("block"); Input.action_press("fire")
	w.get_node("LocalCombatInput").tick(0.0)
	check(sword.is_swinging and not w.is_guarding, "Left click attacks while right click is held")
	Input.action_release("fire"); Input.action_release("block")
	sword.reset_state(); guard.reset_state()
	w.set_guarding(true); guard.tick(10)
	w.set_guarding(false); guard.tick(7.5)
	w.equip_weapon(0); w.equip_weapon(1); w.set_guarding(true)
	check(not w.is_guarding and guard.exhausted, "Weapon switching cannot bypass exhaustion at half recovery")
	check(w.attack(Vector2.RIGHT) and sword.is_swinging, "Exhaustion locks defense but still permits attacking")
	sword.reset_state(); w.set_guarding(false); guard.tick(7.5); w.set_guarding(true)
	check(w.is_guarding and not guard.exhausted, "Guard becomes available again only at full recovery")
	guard.tick(10.0); w.equip_weapon(0)
	await process_frame
	Input.action_press("block"); Input.action_press("fire")
	w.get_node("LocalCombatInput").tick(1.0)
	var bullets := get_nodes_in_group("bullet")
	check(bullets.size() == 5 and bullets.all(func(shot): return shot.shooter == p), "Gun still fires with right click held while sword guard is exhausted")
	check(not w.is_guarding and guard.exhausted and guard.value > 0, "Gun ignores guard requests and allows exhausted meter recovery")
	check(p.get_node("gun").aim_direction.is_equal_approx(w.aim_direction), "Gun aim still follows the controller independently of guard lock")
	Input.action_release("block"); Input.action_release("fire")
	for bullet in bullets: bullet.free()
	game.free()
	print("RESULT: ", failures.size(), " failures")
	quit(0 if failures.is_empty() else 1)
