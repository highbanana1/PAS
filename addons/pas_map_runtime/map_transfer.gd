class_name PASMapTransfer
extends Node

## Transfers one pinned .pasmap over its own reliable ENet channel. The host
## advertises a hash, but the client decides whether to download it. Only a
## verified package can enter the local confirmed catalog.
signal offer_received(offer: Dictionary)
signal map_ready(result: Dictionary)
signal map_failed(reason: String)
signal peer_ready(peer_id: int, sha256: String)

const Package = preload("res://addons/pas_map_runtime/map_package.gd")
const Catalog = preload("res://addons/pas_map_runtime/map_catalog.gd")
const SERVER_ID := 1
const CHUNK_SIZE := 1024
const DOWNLOAD_TIMEOUT_MS := 600000
const PENDING_DIR := "user://pas_maps/pending"

var _session: NetworkSession
var _host_offer: Dictionary = {}
var _host_data := PackedByteArray()
var _uploads: Dictionary = {} # peer ID -> next byte offset
var _client_offer: Dictionary = {}
var _pending_file: FileAccess
var _pending_path := ""
var _received_bytes := 0
var _download_started_ms := 0

func configure(session: NetworkSession) -> void:
	_session = session
	if not session.player_joined.is_connected(_on_player_joined):
		session.player_joined.connect(_on_player_joined)
	if not session.player_resumed.is_connected(_on_player_joined):
		session.player_resumed.connect(_on_player_joined)
	if not session.player_left.is_connected(_on_player_left):
		session.player_left.connect(_on_player_left)
	if not session.session_closed.is_connected(_on_session_closed):
		session.session_closed.connect(_on_session_closed)
	set_process(true)

## Host selects only a locally installed package. A remote file path is never
## accepted. The offer is tied to the exact bytes loaded here.
func set_host_map(map_id: String, sha256: String) -> Dictionary:
	if _session == null or not _session.is_host() or not _session.is_active():
		return {"ok": false, "error": "Only an active host can select a map."}
	var entry: Dictionary = Catalog.resolve(map_id, sha256)
	if not entry.get("ok", false): return entry
	var inspected: Dictionary = Package.inspect(String(entry.path))
	if not inspected.get("ok", false): return inspected
	if inspected.sha256 != sha256:
		return {"ok": false, "error": "Map changed after catalog lookup."}
	var bytes := FileAccess.get_file_as_bytes(String(entry.path))
	if bytes.size() != inspected.bytes:
		return {"ok": false, "error": "Map changed while opening for transfer."}
	_host_data = bytes
	_host_offer = {"map_id": inspected.map_id, "version": inspected.version,
		"sha256": inspected.sha256, "bytes": inspected.bytes,
		"script_files": inspected.script_files.size()}
	_uploads.clear()
	for peer_id in _session.get_multiplayer().get_peers():
		advertise_to_peer(peer_id)
	return {"ok": true, "offer": _host_offer.duplicate(true)}

func clear_host_map() -> bool:
	if _session == null or not _session.is_host() or not _session.is_active():
		return false
	_host_offer.clear()
	_host_data.clear()
	_uploads.clear()
	return true

func advertise_to_peer(peer_id: int) -> bool:
	if _session == null or not _session.is_host() or _host_offer.is_empty() \
			or _session.get_identity_for_peer(peer_id).is_empty():
		return false
	_rpc_offer.rpc_id(peer_id, _host_offer)
	return true

func get_pending_offer() -> Dictionary:
	return _client_offer.duplicate(true)

## Call this only from a local confirmation action. The host cannot invoke it.
func accept_offer(sha256: String, force_download: bool = false) -> bool:
	if _session == null or _session.is_host() or not _session.is_active() \
			or _client_offer.is_empty() or sha256 != String(_client_offer.sha256):
		return false
	var installed: Dictionary = Catalog.resolve(String(_client_offer.map_id), sha256)
	if installed.get("ok", false) and not force_download:
		map_ready.emit(installed)
		_rpc_ready.rpc_id(SERVER_ID, sha256)
		return true
	_discard_pending()
	if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(PENDING_DIR)) != OK:
		map_failed.emit("Cannot create pending map directory.")
		return false
	_pending_path = PENDING_DIR.path_join(sha256 + ".pasmap")
	_pending_file = FileAccess.open(_pending_path, FileAccess.WRITE)
	if _pending_file == null:
		map_failed.emit("Cannot create pending map file.")
		return false
	_received_bytes = 0
	_download_started_ms = Time.get_ticks_msec()
	_rpc_request.rpc_id(SERVER_ID, sha256)
	return true

func decline_offer() -> void:
	_discard_pending()
	_client_offer.clear()

func _process(_delta: float) -> void:
	if _pending_file != null and Time.get_ticks_msec() - _download_started_ms > DOWNLOAD_TIMEOUT_MS:
		_fail_download("Map download timed out.")
	if _session == null or not _session.is_host() or not _session.is_active(): return
	for peer_id in _uploads.keys():
		if _session.get_identity_for_peer(peer_id).is_empty():
			_uploads.erase(peer_id)
			continue
		var offset: int = int(_uploads[peer_id])
		var end := mini(offset + CHUNK_SIZE, _host_data.size())
		_rpc_chunk.rpc_id(peer_id, String(_host_offer.sha256), offset,
			_host_data.slice(offset, end))
		if end >= _host_data.size():
			_uploads.erase(peer_id)
		else:
			_uploads[peer_id] = end

@rpc("any_peer", "call_remote", "reliable", 3)
func _rpc_offer(offer: Dictionary) -> void:
	if _session == null or _session.is_host() or multiplayer.get_remote_sender_id() != SERVER_ID:
		return
	var map_id := String(offer.get("map_id", ""))
	var sha := String(offer.get("sha256", ""))
	var bytes := int(offer.get("bytes", 0))
	var version := int(offer.get("version", 0))
	if map_id.is_empty() or map_id.length() > 64 or sha.length() != 64 \
			or not sha.is_valid_hex_number() or bytes < 1 or bytes > Package.MAX_BYTES \
			or version < 1 or int(offer.get("script_files", 0)) < 0 \
			or int(offer.get("script_files", 0)) > 128:
		return
	_discard_pending()
	_client_offer = {"map_id": map_id, "sha256": sha.to_lower(),
		"bytes": bytes, "version": version,
		"script_files": clampi(int(offer.get("script_files", 0)), 0, 128)}
	offer_received.emit(_client_offer.duplicate(true))

@rpc("any_peer", "call_remote", "reliable", 3)
func _rpc_request(sha256: String) -> void:
	if _session == null or not _session.is_host() or _host_offer.is_empty(): return
	var sender := multiplayer.get_remote_sender_id()
	if sender <= SERVER_ID or _session.get_identity_for_peer(sender).is_empty() \
			or sha256 != String(_host_offer.sha256):
		return
	_uploads[sender] = 0

@rpc("any_peer", "call_remote", "reliable", 3)
func _rpc_chunk(sha256: String, offset: int, data: PackedByteArray) -> void:
	if _session == null or _session.is_host() or multiplayer.get_remote_sender_id() != SERVER_ID \
			or _pending_file == null or _client_offer.is_empty():
		return
	if sha256 != String(_client_offer.sha256) or offset != _received_bytes \
			or data.is_empty() or data.size() > CHUNK_SIZE \
			or _received_bytes + data.size() > int(_client_offer.bytes):
		_fail_download("Invalid map transfer chunk.")
		return
	_pending_file.store_buffer(data)
	_received_bytes += data.size()
	if _received_bytes == int(_client_offer.bytes):
		_finish_download()

@rpc("any_peer", "call_remote", "reliable", 3)
func _rpc_ready(sha256: String) -> void:
	if _session == null or not _session.is_host() or _host_offer.is_empty(): return
	var sender := multiplayer.get_remote_sender_id()
	if sender > SERVER_ID and not _session.get_identity_for_peer(sender).is_empty() \
			and sha256 == String(_host_offer.sha256):
		peer_ready.emit(sender, sha256)

func _finish_download() -> void:
	_pending_file.close()
	_pending_file = null
	var inspected: Dictionary = Package.inspect(_pending_path)
	if not inspected.get("ok", false) or inspected.sha256 != _client_offer.sha256 \
			or inspected.map_id != _client_offer.map_id \
			or inspected.version != _client_offer.version \
			or inspected.bytes != _client_offer.bytes:
		_fail_download("Downloaded map does not match the host offer.")
		return
	var result: Dictionary = Catalog.install_confirmed(_pending_path, String(_client_offer.sha256))
	var transferred_bytes := _received_bytes
	_discard_pending()
	if not result.get("ok", false):
		map_failed.emit(String(result.get("error", "Map installation failed.")))
		return
	result["bytes_received"] = transferred_bytes
	map_ready.emit(result)
	_rpc_ready.rpc_id(SERVER_ID, String(_client_offer.sha256))

func _fail_download(reason: String) -> void:
	_discard_pending()
	map_failed.emit(reason)

func _discard_pending() -> void:
	if _pending_file != null:
		_pending_file.close()
		_pending_file = null
	if not _pending_path.is_empty() and FileAccess.file_exists(_pending_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(_pending_path))
	_pending_path = ""
	_received_bytes = 0

func _on_player_joined(peer_id: int, _player_id: String) -> void:
	advertise_to_peer(peer_id)

func _on_player_left(peer_id: int, _player_id: String) -> void:
	_uploads.erase(peer_id)

func _on_session_closed() -> void:
	_discard_pending()
	_uploads.clear()
	_client_offer.clear()
	_host_offer.clear()
	_host_data.clear()
