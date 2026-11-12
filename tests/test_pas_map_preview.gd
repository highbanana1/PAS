extends SceneTree

const Runner = preload("res://addons/pas_map_runtime/map_preview_runner.tscn")
const Player = preload("res://scene/script/maincharac.gd")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var preview_path := "user://test_pas_map_preview.json"
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(
		"res://maps/packages/demo_map.pasmap"))
	data["preview"] = true
	data.rooms[0]["enemy_spawns"] = [{"id": "preview_enemy", "type": "basic",
		"position": [96.0, 32.0]}]
	var file := FileAccess.open(preview_path, FileAccess.WRITE)
	file.store_string(JSON.stringify(data))
	file.close()
	var runner: Node2D = Runner.instantiate()
	runner.set("preview_override", preview_path)
	runner.set("room_override", "room_01")
	root.add_child(runner)
	var actor: CharacterBody2D = runner.get_node_or_null("PASPreviewPlayer")
	var ok: bool = actor != null and actor.get_script() == Player
	var enemy_found := false
	for node in runner.find_children("*", "CharacterBody2D", true, false):
		if node.is_in_group("enemy"): enemy_found = true
	ok = ok and enemy_found
	if ok:
		var room: Node2D = runner.get("_room")
		var door: Marker2D = room.get_node("Door01")
		actor.global_position = door.global_position
		runner._interact()
		await create_timer(0.35).timeout
		ok = String(runner.get("_room").get_room_id()) != "room_01"
	print("PAS_MAP_PREVIEW=", "PASS" if ok else "FAIL")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(preview_path))
	quit(0 if ok else 1)
