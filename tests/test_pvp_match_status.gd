## PvP 场景状态文本测试：确认运行中、撤离后与结束时的玩家提示。

extends SceneTree

const PvPMain = preload("res://scene/script/pvp_main.gd")
const SpectatorScript = preload("res://scene/script/ui/spectator_controller.gd")
var failures: Array[String] = []

## SceneTree 测试入口：延迟执行主体，确保根节点和信号已可用。
func _initialize() -> void:
	run.call_deferred()

## 记录一个可读断言；失败项加入列表并在结尾决定退出码。
func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok: failures.append(label)

## 执行本文件的测试步骤，完成后输出结果并退出。
func run() -> void:
	var pvp := PvPMain.new()
	check("剩余 30 秒" in pvp._match_status_text({"phase": "running",
		"remaining_ticks": 1800, "results": {}}, "p1"), "Running HUD shows authority time")
	check("观战中" in pvp._match_status_text({"phase": "running",
		"results": {"p1": "win"}}, "p1"), "Extracted player sees spectator status")
	check("胜利" in pvp._match_status_text({"phase": "ended",
		"results": {"p1": "win"}, "end_reason": "time_limit"}, "p1"),
		"Winner sees personal result at time limit")
	check("星星已耗尽" in pvp._match_status_text({"phase": "ended",
		"results": {"p1": "loss"}, "end_reason": "all_stars_consumed"}, "p1"),
		"Loser sees authoritative end reason")
	var spectator := SpectatorScript.new()
	var removed_actor := Node2D.new()
	var actors := {"p2": removed_actor}
	removed_actor.queue_free()
	check(not spectator.can_spectate("p2", "p1", actors, null), "Queued actor cannot become spectator target")
	spectator.free()
	pvp.free()
	print("RESULT: ", failures.size(), " failures")
	quit(0 if failures.is_empty() else 1)
