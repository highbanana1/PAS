extends Node2D

const Package = preload("res://addons/pas_map_runtime/map_package.gd")
const PlayerScene: PackedScene = preload("res://scene/maincharac.tscn")
const EnemyScene: PackedScene = preload("res://scene/enemy.tscn")
const EnemySpawn = preload("res://addons/pas_map_runtime/scripts/enemy_spawn.gd")
const TileHazards = preload("res://addons/pas_map_runtime/scripts/tile_hazard_system.gd")
const SafeFloor = preload("res://addons/pas_map_runtime/scripts/safe_floor.gd")

var _map: Node2D
var _player: CharacterBody2D
var _room: Node2D
var _room_bottom_y := -INF
var _routes := {}
var _rng := RandomNumberGenerator.new()
var _stars_picked := 0
var preview_override := ""
var room_override := ""
var _transition_cover: ColorRect
var _transitioning := false
var _last_travel_ms := 0

func _ready() -> void:
	var args := {}
	for arg in OS.get_cmdline_user_args():
		var pair := String(arg).split("=", true, 1)
		if pair.size() == 2: args[pair[0].trim_prefix("--")] = pair[1]
	var preview := String(args.get("preview", preview_override))
	if preview.is_empty() or not FileAccess.file_exists(preview):
		push_error("PAS map preview file is missing.")
		return
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(preview))
	if not data is Dictionary or data.get("preview", false) != true:
		push_error("Invalid local map preview.")
		return
	var built: Dictionary = Package.instantiate_data(data, true)
	if not built.get("ok", false):
		push_error("Cannot load map preview: " + str(built.get("errors", [])))
		return
	_map = built.map
	add_child(_map)
	_rng.seed = int(_map.test_seed)
	_map.apply_event("match_start", 0, _rng, _reroll_doors)
	for candidate in _map.get_rooms():
		if String(candidate.get_room_id()) == String(args.get("room", room_override)):
			_room = candidate
		for marker in candidate.find_children("*", "Marker2D", true, false):
			if marker.get_script() != EnemySpawn: continue
			var enemy := EnemyScene.instantiate() as CharacterBody2D
			enemy.name = "Preview_" + String(marker.spawn_id)
			enemy.scale = Vector2(0.03, 0.03)
			enemy.position = candidate.to_local(marker.global_position)
			candidate.add_child(enemy)
	if _room == null:
		push_error("Selected preview room is missing.")
		return
	_set_room(_room)
	_player = PlayerScene.instantiate() as CharacterBody2D
	_player.name = "PASPreviewPlayer"
	_player.scale = Vector2(0.03, 0.03)
	_player.collision_mask = 297
	_player.position = _safe_position(_room)
	_player.set_meta("pas_last_safe_floor", _player.position)
	add_child(_player)
	var camera := _player.get_node_or_null("Camera2D") as Camera2D
	if camera != null: camera.make_current()
	var fade_layer := CanvasLayer.new()
	fade_layer.layer = 100
	add_child(fade_layer)
	_transition_cover = ColorRect.new()
	_transition_cover.color = Color.BLACK
	_transition_cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_transition_cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_transition_cover.visible = false
	fade_layer.add_child(_transition_cover)
	print("PAS_MAP_PREVIEW_READY room=", _room.get_room_id(), " actor=", _player.name)

func _safe_position(room: Node2D) -> Vector2:
	var landing: Dictionary = SafeFloor.find_position(room, room.global_position)
	return landing.position if not landing.is_empty() else room.global_position + Vector2(0, -32)

func _set_room(room: Node2D) -> void:
	_room = room
	_room_bottom_y = SafeFloor.lowest_floor_y(room)
	for candidate in _map.get_rooms():
		candidate.visible = candidate == room
		candidate.process_mode = Node.PROCESS_MODE_INHERIT if candidate == room else Node.PROCESS_MODE_DISABLED

func _reroll_doors() -> void:
	_routes.clear()
	for room in _map.get_rooms():
		for door in room.find_children("*", "Marker2D", true, false):
			if not door.has_method("get_door_id"): continue
			var choices := PackedStringArray()
			for destination in door.destination_room_ids:
				if destination != String(room.get_room_id()): choices.append(destination)
			if choices.is_empty(): choices = door.destination_room_ids
			if not choices.is_empty():
				_routes[door.get_instance_id()] = choices[_rng.randi_range(0, choices.size() - 1)]

func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo): return
	if event.keycode == KEY_ESCAPE:
		get_tree().quit()
	elif event.keycode == KEY_F:
		_interact()

func _interact() -> void:
	if not is_instance_valid(_player) or not is_instance_valid(_room): return
	for star in _room.find_children("*", "Node2D", true, false):
		if star.is_in_group("map_star") and star.is_visible_in_tree() \
				and _player.global_position.distance_to(star.global_position) < 36.0:
			star.queue_free()
			_stars_picked += 1
			_map.apply_event("star_pickup", _stars_picked, _rng, _reroll_doors)
			return
	for door in _room.find_children("*", "Marker2D", true, false):
		if not door.has_method("get_door_id") or door.activation_mode != 0 \
				or _player.global_position.distance_to(door.global_position) >= 40.0:
			continue
		_enter_door(door)
		return

func _enter_door(door: Marker2D) -> void:
	if _transitioning: return
	var destination := String(_routes.get(door.get_instance_id(), ""))
	for candidate in _map.get_rooms():
		if String(candidate.get_room_id()) != destination: continue
		_transitioning = true
		_transition_cover.visible = true
		await get_tree().create_timer(0.18).timeout
		_set_room(candidate)
		_player.global_position = _safe_position(candidate)
		_player.set_meta("pas_last_safe_floor", _player.global_position)
		_player.velocity = Vector2.ZERO
		_player.spawn_position = _player.global_position
		await get_tree().create_timer(0.12).timeout
		_transition_cover.visible = false
		_transitioning = false
		_last_travel_ms = Time.get_ticks_msec()
		print("PAS_MAP_PREVIEW_TRAVEL room=", destination)
		return

func _physics_process(_delta: float) -> void:
	if is_instance_valid(_player) and is_instance_valid(_room):
		if _player.is_on_floor(): _player.set_meta("pas_last_safe_floor", _player.global_position)
		if _room_bottom_y > -INF and _player.has_meta("pas_last_safe_floor") \
				and _player.global_position.y > \
				_room_bottom_y + 80.0:
			_player.global_position = _player.get_meta("pas_last_safe_floor")
			_player.velocity = Vector2.ZERO
		TileHazards.apply_to(_player, _room, true)
		if not _transitioning and Time.get_ticks_msec() - _last_travel_ms > 800:
			for door in _room.find_children("*", "Marker2D", true, false):
				if door.has_method("get_door_id") and door.activation_mode == 1 \
						and _player.global_position.distance_to(door.global_position) < 18.0:
					_enter_door(door)
					break
