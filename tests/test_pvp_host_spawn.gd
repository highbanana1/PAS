extends SceneTree

const PVP_SCENE: PackedScene = preload("res://scene/pvp_main.tscn")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var pvp := PVP_SCENE.instantiate()
	pvp.listen_port = 24689
	root.add_child(pvp)
	current_scene = pvp
	await pvp._on_host_pressed()
	if pvp._actors.size() != 1:
		push_error("HOST_SPAWN_FAIL actor_count=%d" % pvp._actors.size())
		quit(1)
		return
	for seat in range(2, 17):
		pvp._ensure_actor("test_seat_%d" % seat, false, seat)
	var starts: Dictionary = {}
	for id: String in pvp._actors:
		starts[id] = (pvp._actors[id] as CharacterBody2D).global_position
	for i in 120:
		await physics_frame
	var failed: Array[String] = []
	for id: String in pvp._actors:
		var actor: CharacterBody2D = pvp._actors[id]
		if not actor.is_on_floor() or actor.global_position.y - starts[id].y >= 80.0:
			failed.append("%s %s -> %s floor=%s" % [id, starts[id], actor.global_position, actor.is_on_floor()])
	var ok: bool = pvp._actors.size() == 16 and failed.is_empty()
	print("HOST_SPAWN seats=", pvp._actors.size(), " failed=", failed,
		" result=", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)
