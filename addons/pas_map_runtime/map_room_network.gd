class_name PASMapRoomNetwork
extends Node

## Lobby protocol for an exact map package. The scene owner mounts the map and
## calls confirm_map_loaded only after its nodes and collision are in the tree.
signal map_load_requested(map_id: String, sha256: String, map_revision: int)
signal state_changed(snapshot: Dictionary)
signal map_error(message: String)

const State = preload("res://addons/pas_map_runtime/map_room_state.gd")
const Catalog = preload("res://addons/pas_map_runtime/map_catalog.gd")
const Prompt = preload("res://addons/pas_map_runtime/map_install_prompt.gd")
const SERVER_ID := 1

var _session: NetworkSession
var _transfer: PASMapTransfer
var _state: PASMapRoomState
var _prompt: PASMapInstallPrompt
var _load_requested_revision := -1

func configure(session: NetworkSession, transfer: PASMapTransfer,
		bridge: MatchNetworkBridge) -> void:
	_session = session
	_transfer = transfer
	_state = State.new()
	_state.configure(session.is_host(), SERVER_ID)
	_load_requested_revision = -1
	if session.is_host():
		bridge.set_baseline_peer_gate(_allow_baseline)
		session.player_joined.connect(_on_player_joined)
		session.player_resumed.connect(_on_player_joined)
		session.player_left.connect(_on_player_left)
	else:
		_prompt = Prompt.new()
		_prompt.name = "MapInstallPrompt"
		add_child(_prompt)
		_prompt.download_accepted.connect(_on_download_accepted)
		transfer.offer_received.connect(_on_offer_received)
		transfer.map_ready.connect(_on_map_ready)
		transfer.map_failed.connect(func(reason: String) -> void: map_error.emit(reason))
	session.session_closed.connect(_on_session_closed)

func get_state() -> Dictionary:
	return _state.get_snapshot() if _state != null else {}

func select_host_map(map_id: String, sha256: String) -> Dictionary:
	if _session == null or not _session.is_host() or _state == null \
			or String(_state.get_snapshot().phase) not in [State.LOBBY, State.LOADING]:
		return {"ok": false, "error": "Only the waiting host can select a map."}
	var selected: Dictionary = _transfer.set_host_map(map_id, sha256)
	if not selected.get("ok", false): return selected
	var result: Dictionary = _state.select_map(map_id, sha256)
	if not result.get("ok", false): return result
	_load_requested_revision = -1
	_request_load()
	_publish()
	return result

func clear_host_map() -> bool:
	if _session == null or not _session.is_host() or _state == null \
			or not _state.clear_map():
		return false
	_transfer.clear_host_map()
	_load_requested_revision = -1
	_publish()
	return true

## Host and client both call this only after MapLoader succeeded and the map
## was mounted. Clients cannot claim another map hash or an old revision.
func confirm_map_loaded(map_revision: int, sha256: String) -> bool:
	if _state == null or _session == null: return false
	var state := _state.get_snapshot()
	if map_revision != int(state.map_revision) or sha256 != String(state.sha256):
		return false
	if _session.is_host():
		var accepted := _state.peer_loaded(SERVER_ID, map_revision, sha256)
		if accepted: _publish()
		return accepted
	_rpc_loaded.rpc_id(SERVER_ID, map_revision, sha256)
	return true

func set_local_ready(ready: bool) -> bool:
	if _state == null or _session == null: return false
	var revision := int(_state.get_snapshot().map_revision)
	if revision <= 0: return false
	if _session.is_host():
		var accepted := _state.peer_ready(SERVER_ID, revision, ready)
		if accepted: _publish()
		return accepted
	_rpc_ready.rpc_id(SERVER_ID, revision, ready)
	return true

func can_start() -> bool:
	return _state != null and _state.can_start()

func mark_started() -> bool:
	if _state == null or not _state.start(): return false
	_publish()
	return true

func _allow_baseline(peer_id: int) -> bool:
	return _state == null or String(_state.get_snapshot().map_id).is_empty() \
		or _state.is_peer_loaded(peer_id)

func _on_player_joined(peer_id: int, _player_id: String) -> void:
	if _state.peer_joined(peer_id): _publish()

func _on_player_left(peer_id: int, _player_id: String) -> void:
	if _state.peer_left(peer_id): _publish()

func _publish() -> void:
	if _state == null: return
	var snapshot := _state.get_snapshot()
	state_changed.emit(snapshot)
	if _session == null or not _session.is_host(): return
	for peer_id in multiplayer.get_peers():
		if not _session.get_identity_for_peer(peer_id).is_empty():
			_rpc_state.rpc_id(peer_id, snapshot)

@rpc("any_peer", "call_remote", "reliable", 3)
func _rpc_state(snapshot: Dictionary) -> void:
	if _session == null or _session.is_host() or multiplayer.get_remote_sender_id() != SERVER_ID:
		return
	if _state.apply_snapshot(snapshot):
		state_changed.emit(_state.get_snapshot())
		if String(snapshot.get("map_id", "")).is_empty():
			_transfer.decline_offer()
			if _prompt != null: _prompt.hide()
			return
		_request_load()
		var pending_offer := _transfer.get_pending_offer()
		if not pending_offer.is_empty(): _on_offer_received(pending_offer)

@rpc("any_peer", "call_remote", "reliable", 3)
func _rpc_loaded(map_revision: int, sha256: String) -> void:
	if _session == null or not _session.is_host(): return
	var peer_id := multiplayer.get_remote_sender_id()
	if _session.get_identity_for_peer(peer_id).is_empty(): return
	if _state.peer_loaded(peer_id, map_revision, sha256): _publish()

@rpc("any_peer", "call_remote", "reliable", 3)
func _rpc_ready(map_revision: int, ready: bool) -> void:
	if _session == null or not _session.is_host(): return
	var peer_id := multiplayer.get_remote_sender_id()
	if _session.get_identity_for_peer(peer_id).is_empty(): return
	if _state.peer_ready(peer_id, map_revision, ready): _publish()

func _request_load() -> void:
	var snapshot := _state.get_snapshot()
	var revision := int(snapshot.map_revision)
	if revision <= 0 or revision == _load_requested_revision: return
	var entry: Dictionary = Catalog.resolve(String(snapshot.map_id), String(snapshot.sha256))
	if not entry.get("ok", false): return
	_load_requested_revision = revision
	map_load_requested.emit(String(snapshot.map_id), String(snapshot.sha256), revision)

func _on_offer_received(offer: Dictionary) -> void:
	var state := _state.get_snapshot()
	if String(state.map_id) != String(offer.map_id) \
			or String(state.sha256) != String(offer.sha256):
		return # An offer can arrive just before the room snapshot.
	var installed: Dictionary = Catalog.resolve(String(offer.map_id), String(offer.sha256))
	if installed.get("ok", false):
		_request_load()
		return
	var preview: Dictionary = _prompt.prepare_offer(offer)
	if not preview.get("ok", false):
		map_error.emit(String(preview.get("error", "Invalid map offer.")))
		return
	_prompt.show_prepared()

func _on_download_accepted(offer: Dictionary) -> void:
	if not _transfer.accept_offer(String(offer.sha256)):
		map_error.emit("Map download could not start.")

func _on_map_ready(_result: Dictionary) -> void:
	_request_load()

func _on_session_closed() -> void:
	if _prompt != null: _prompt.hide()
	_load_requested_revision = -1
