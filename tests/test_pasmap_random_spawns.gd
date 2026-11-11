extends SceneTree

const Loader = preload("res://addons/pas_map_runtime/map_loader.gd")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var candidates: Array[Dictionary] = []
	for id in range(1, 25):
		candidates.append({"candidate_id": id, "room_id": "room_01",
			"position": Vector2(id * 24, 0)})
	var first: Dictionary = Loader.assign_spawns(candidates, 1234)
	var again: Dictionary = Loader.assign_spawns(candidates, 1234)
	var different: Dictionary = Loader.assign_spawns(candidates, 4321)
	for id in range(25, 29):
		candidates.append({"candidate_id": id, "room_id": "room_02",
			"position": Vector2(id * 24, 0)})
	var larger: Dictionary = Loader.assign_spawns(candidates, 1234)
	var chosen := {}
	for spawn in first.values():
		chosen[spawn.candidate_id] = true
	var larger_ids := {}
	for spawn in larger.values(): larger_ids[spawn.candidate_id] = true
	var ok := first.size() == 16 and first == again and first != different \
		and chosen.size() == 16 and larger_ids.size() == 16
	print("PASMAP_RANDOM_SPAWNS: ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)
