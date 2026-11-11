extends SceneTree

const PvpScene = preload("res://scene/pvp_main.tscn")
const EnemySpawn = preload("res://addons/pas_map_runtime/scripts/enemy_spawn.gd")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := {}
	for arg in OS.get_cmdline_user_args():
		var pair := String(arg).split("=", true, 1)
		if pair.size() == 2: args[pair[0].trim_prefix("--")] = pair[1]
	var pvp: Node2D = PvpScene.instantiate()
	pvp.listen_port = int(args.get("port", "0"))
	root.add_child(pvp)
	current_scene = pvp
	var result: Dictionary
	if String(args.get("role", "")) == "host":
		result = await _host(pvp, String(args.get("ready", "")))
	else:
		result = await _client(pvp)
	_write(String(args.get("result", "")), result)
	if is_instance_valid(pvp._session): pvp._session.stop()
	quit(0 if result.get("ok", false) else 1)

func _host(pvp: Node2D, ready_path: String) -> Dictionary:
	pvp._map_panel.select_map("demo_map",
		FileAccess.get_sha256("res://maps/packages/demo_map.pasmap"))
	await pvp._on_host_pressed()
	if not is_instance_valid(pvp._active_map): return {"ok": false, "error": "map"}
	var room: Node2D = pvp._active_map.get_node("Room01")
	var marker := Marker2D.new()
	marker.name = "EnemySpawnNetworkTest"
	marker.set_script(EnemySpawn)
	marker.spawn_id = "network_enemy_01"
	marker.position = Vector2(0, 32)
	room.add_child(marker)
	pvp._map_room.set_local_ready(true)
	_write(ready_path, {"port": pvp._session.get_port()})
	var deadline := Time.get_ticks_msec() + 15000
	while Time.get_ticks_msec() < deadline and not (pvp._map_room.can_start() \
			and pvp._actors.size() == 2):
		await create_timer(0.05).timeout
	if not pvp._map_room.can_start() or pvp._actors.size() != 2:
		return {"ok": false, "error": "ready"}
	pvp._on_start_pressed()
	await create_timer(1.0).timeout
	var enemy: Enemy = pvp._map_enemies._enemies.get("network_enemy_01") as Enemy
	if not is_instance_valid(enemy): return {"ok": false, "error": "spawn"}
	var initial_health := enemy.health
	enemy.hurt(initial_health)
	await create_timer(1.0).timeout
	return {"ok": initial_health > 0 and pvp._map_enemies.get_targets().is_empty(),
		"spawned": true, "health": initial_health,
		"removed": pvp._map_enemies.get_targets().is_empty(),
		"revision": pvp._map_enemies._revision}

func _client(pvp: Node2D) -> Dictionary:
	pvp._lobby.set_address("127.0.0.1")
	await pvp._join_with_identity({})
	var saw_enemy := false
	var collision_free := false
	var deadline := Time.get_ticks_msec() + 15000
	while Time.get_ticks_msec() < deadline:
		if is_instance_valid(pvp._active_map): pvp._map_room.set_local_ready(true)
		var enemy: Enemy = pvp._map_enemies._enemies.get("network_enemy_01") as Enemy
		if is_instance_valid(enemy):
			saw_enemy = true
			collision_free = enemy.collision_layer == 0 and enemy.collision_mask == 0
		elif saw_enemy:
			return {"ok": collision_free, "spawned": saw_enemy,
				"collision_free": collision_free, "removed": true}
		await create_timer(0.05).timeout
	return {"ok": false, "spawned": saw_enemy, "collision_free": collision_free,
		"error": "enemy snapshot timeout", "map_loaded": is_instance_valid(pvp._active_map),
		"enemy_map": pvp._map_enemies._map != null,
		"last_received": pvp._map_enemies._last_received,
		"phase": pvp._bridge.get_match_state().get("phase", "")}

func _write(path: String, data: Dictionary) -> void:
	var file := FileAccess.open(path + ".tmp", FileAccess.WRITE)
	if file == null: return
	file.store_string(JSON.stringify(data))
	file.close()
	DirAccess.rename_absolute(path + ".tmp", path)
