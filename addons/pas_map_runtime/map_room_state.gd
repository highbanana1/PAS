class_name PASMapRoomState
extends RefCounted

## Host-owned lobby state for one exact map package. This model has no RPCs:
## the caller must resolve every peer ID from NetworkSession's real sender.
const Catalog = preload("res://addons/pas_map_runtime/map_catalog.gd")
const LOBBY := "LOBBY"
const LOADING := "LOADING"
const RUNNING := "RUNNING"
const ENDED := "ENDED"

var _host := false
var _phase := LOBBY
var _map_id := ""
var _sha256 := ""
var _version := 0
var _map_revision := 0
var _room_revision := 0
var _peers: Dictionary = {} # peer ID -> {loaded, ready}

func configure(is_host: bool, local_peer_id: int = 1) -> void:
	_host = is_host
	_phase = LOBBY
	_map_id = ""
	_sha256 = ""
	_version = 0
	_map_revision = 0
	_room_revision = 0
	_peers.clear()
	if _host and local_peer_id > 0:
		_peers[local_peer_id] = {"loaded": false, "ready": false}

func select_map(map_id: String, sha256: String) -> Dictionary:
	if not _host or _phase not in [LOBBY, LOADING]:
		return {"ok": false, "error": "Map selection is host-only and lobby-only."}
	var entry: Dictionary = Catalog.resolve(map_id, sha256)
	if not entry.get("ok", false): return entry
	if String(entry.sha256) != sha256:
		return {"ok": false, "error": "Map hash mismatch."}
	_map_id = String(entry.map_id)
	_sha256 = sha256
	_version = int(entry.version)
	_map_revision += 1
	_room_revision += 1
	_phase = LOADING
	for peer_id in _peers:
		_peers[peer_id] = {"loaded": false, "ready": false}
	return {"ok": true, "map_revision": _map_revision, "room_revision": _room_revision}

func clear_map() -> bool:
	if not _host or _phase not in [LOBBY, LOADING]: return false
	_map_id = ""
	_sha256 = ""
	_version = 0
	_map_revision += 1
	_room_revision += 1
	_phase = LOBBY
	for peer_id in _peers:
		_peers[peer_id] = {"loaded": false, "ready": false}
	return true

func peer_joined(peer_id: int) -> bool:
	if not _host or peer_id < 1 or _peers.has(peer_id): return false
	_peers[peer_id] = {"loaded": false, "ready": false}
	_room_revision += 1
	if _phase == LOBBY and not _map_id.is_empty(): _phase = LOADING
	return true

func peer_left(peer_id: int) -> bool:
	if not _host or not _peers.has(peer_id): return false
	_peers.erase(peer_id)
	_room_revision += 1
	_refresh_phase()
	return true

## A loading acknowledgement is accepted only for the current map revision.
func peer_loaded(peer_id: int, map_revision: int, sha256: String) -> bool:
	if not _host or not _peers.has(peer_id) or _map_id.is_empty() \
			or map_revision != _map_revision or sha256 != _sha256:
		return false
	var state: Dictionary = _peers[peer_id]
	if bool(state.loaded): return true
	state.loaded = true
	_peers[peer_id] = state
	_room_revision += 1
	_refresh_phase()
	return true

func peer_ready(peer_id: int, map_revision: int, ready: bool) -> bool:
	if not _host or not _peers.has(peer_id) or map_revision != _map_revision:
		return false
	var state: Dictionary = _peers[peer_id]
	if ready and not bool(state.loaded): return false
	if bool(state.ready) == ready: return true
	state.ready = ready
	_peers[peer_id] = state
	_room_revision += 1
	_refresh_phase()
	return true

func is_peer_loaded(peer_id: int) -> bool:
	return _peers.has(peer_id) and bool(_peers[peer_id].loaded)

func can_start() -> bool:
	if not _host or _phase != LOBBY or _map_id.is_empty() or _peers.is_empty():
		return false
	for state in _peers.values():
		if not bool(state.loaded) or not bool(state.ready): return false
	return true

func start() -> bool:
	if not can_start(): return false
	_phase = RUNNING
	_room_revision += 1
	return true

func end() -> bool:
	if not _host or _phase != RUNNING: return false
	_phase = ENDED
	_room_revision += 1
	return true

func get_snapshot() -> Dictionary:
	return {"phase": _phase, "map_id": _map_id, "sha256": _sha256,
		"version": _version, "map_revision": _map_revision,
		"room_revision": _room_revision, "peers": _peers.duplicate(true)}

## Client display state only. Applying it never treats a map as installed.
func apply_snapshot(snapshot: Dictionary) -> bool:
	if _host: return false
	var revision := int(snapshot.get("room_revision", -1))
	var map_revision := int(snapshot.get("map_revision", -1))
	var phase := String(snapshot.get("phase", ""))
	var map_id := String(snapshot.get("map_id", ""))
	var sha256 := String(snapshot.get("sha256", ""))
	if revision <= _room_revision or map_revision < _map_revision or \
			map_revision < 0 or not phase in [LOBBY, LOADING, RUNNING, ENDED] \
			or (map_id.is_empty() and (not sha256.is_empty() or phase != LOBBY)) \
			or (not map_id.is_empty() and sha256.length() != 64) \
			or not snapshot.get("peers", null) is Dictionary:
		return false
	_phase = phase
	_map_id = map_id
	_sha256 = sha256
	_version = int(snapshot.get("version", 0))
	_map_revision = map_revision
	_room_revision = revision
	_peers = Dictionary(snapshot.peers).duplicate(true)
	return true

func _refresh_phase() -> void:
	if _phase == RUNNING or _phase == ENDED or _map_id.is_empty(): return
	_phase = LOBBY
	for state in _peers.values():
		if not bool(state.loaded):
			_phase = LOADING
			return
