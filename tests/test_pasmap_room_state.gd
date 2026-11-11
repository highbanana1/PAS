extends SceneTree

const RoomState = preload("res://addons/pas_map_runtime/map_room_state.gd")
const RoomNetwork = preload("res://addons/pas_map_runtime/map_room_network.gd")
const Catalog = preload("res://addons/pas_map_runtime/map_catalog.gd")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var failures := 0
	var network: Node = RoomNetwork.new()
	if not network.has_method("confirm_map_loaded") or not network.has_method("set_local_ready"):
		failures += 1
	network.free()
	var entry: Dictionary = Catalog.resolve("demo_map",
		FileAccess.get_sha256("res://maps/packages/demo_map.pasmap"))
	if not entry.get("ok", false):
		push_error("Demo map is missing")
		quit(1)
		return
	var hash := String(entry.sha256)
	var host := RoomState.new()
	host.configure(true)
	for peer_id in range(2, 17):
		if not host.peer_joined(peer_id): failures += 1
	if not host.select_map("demo_map", hash).get("ok", false): failures += 1
	var first_revision := int(host.get_snapshot().map_revision)
	if host.can_start(): failures += 1
	if host.peer_loaded(2, first_revision, "wrong"): failures += 1
	if host.peer_ready(2, first_revision, true): failures += 1
	for peer_id in range(1, 17):
		if not host.peer_loaded(peer_id, first_revision, hash): failures += 1
		if not host.peer_ready(peer_id, first_revision, true): failures += 1
	if not host.can_start(): failures += 1
	var client := RoomState.new()
	client.configure(false)
	if not client.apply_snapshot(host.get_snapshot()): failures += 1
	if client.apply_snapshot(host.get_snapshot()): failures += 1
	if client.can_start(): failures += 1
	if not host.select_map("demo_map", hash).get("ok", false): failures += 1
	var second_revision := int(host.get_snapshot().map_revision)
	if second_revision <= first_revision or host.can_start(): failures += 1
	if host.peer_loaded(2, first_revision, hash): failures += 1
	if host.peer_ready(2, first_revision, true): failures += 1
	if not host.clear_map(): failures += 1
	var cleared: Dictionary = host.get_snapshot()
	if String(cleared.map_id) != "" or String(cleared.sha256) != "" \
			or int(cleared.map_revision) <= second_revision or host.can_start():
		failures += 1
	if host.peer_loaded(2, second_revision, hash): failures += 1
	if not client.apply_snapshot(cleared): failures += 1
	if String(client.get_snapshot().map_id) != "": failures += 1
	if not host.select_map("demo_map", hash).get("ok", false): failures += 1
	var third_revision := int(host.get_snapshot().map_revision)
	if third_revision <= int(cleared.map_revision): failures += 1
	for peer_id in range(1, 17):
		if not host.peer_loaded(peer_id, third_revision, hash): failures += 1
		if not host.peer_ready(peer_id, third_revision, true): failures += 1
	if not host.start(): failures += 1
	if host.clear_map(): failures += 1
	if host.select_map("demo_map", hash).get("ok", false): failures += 1
	if not host.peer_joined(17) or host.is_peer_loaded(17): failures += 1
	if String(host.get_snapshot().phase) != RoomState.RUNNING: failures += 1
	if not client.apply_snapshot(host.get_snapshot()): failures += 1
	if String(client.get_snapshot().sha256) != hash: failures += 1
	print("PASMAP_ROOM_STATE_RESULT: ", failures, " failures")
	quit(0 if failures == 0 else 1)
