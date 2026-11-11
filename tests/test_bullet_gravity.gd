## 学习注释：本 SceneTree 测试验证弹丸轻微重力与不同时间步长；直接运行此脚本即可得到 PASS/FAIL 与 RESULT。
## 阅读顺序：先看场景和模拟输入的构造，再看每个 check 对外部行为的断言。
extends SceneTree
var failures: Array[String] = []
## 等待 SceneTree 根节点就绪后再启动测试，避免过早访问场景。
func _initialize() -> void: run.call_deferred()
## 记录一次可观察行为的断言；失败会计入最终 RESULT。
func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok: failures.append(label)
## 组织弹丸轻微重力与不同时间步长的测试场景，最后根据失败数设置进程退出码。
func run() -> void:
	var scene = load("res://scene/bullet.tscn")
	var a = scene.instantiate(); var b = scene.instantiate(); var left = scene.instantiate(); var up = scene.instantiate()
	check(a.get("gravity_strength") != null, "Projectile exposes gentle gravity in Inspector")
	if a.get("gravity_strength") == null:
		a.free(); b.free(); left.free(); up.free(); quit(1); return
	check(a.get_node("Sprite2D").scale.is_equal_approx(Vector2.ONE * 0.004277778), "Pellet diameter is half the previous size")
	a._process(0.5)
	check(a.position.is_equal_approx(Vector2(350,4.375)), "Half-second flight keeps speed and drops only 4.375 pixels")
	a._process(0.5); b._process(1)
	check(a.position.is_equal_approx(Vector2(700,17.5)) and a.position.is_equal_approx(b.position), "Gravity is independent of time-step size")
	left.rotation = PI; left._process(1)
	check(left.position.distance_to(Vector2(-700,17.5)) < 0.001, "Leftward shots still fall downward")
	up.rotation = -PI/2; up._process(1)
	check(up.position.distance_to(Vector2(0,-682.5)) < 0.001, "Upward shots are gently slowed by world-down gravity")
	var straight = scene.instantiate(); straight.gravity_strength = 0; straight._process(1)
	check(straight.position == Vector2(700,0), "Zero Inspector gravity restores a straight shot")
	a.free(); b.free(); left.free(); up.free(); straight.free()
	print("RESULT: ",failures.size()," failures"); quit(0 if failures.is_empty() else 1)
