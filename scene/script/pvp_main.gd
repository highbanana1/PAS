## 联机场景入口：创建房间界面、会话与角色，并把地图实体交给权威比赛模块。

extends Node2D

## Separate multiplayer entry. The offline Main scene remains untouched.
const PlayerScene: PackedScene = preload("res://scene/maincharac.tscn")
const SessionScript = preload("res://scene/script/network/network_session.gd")
const BridgeScript = preload("res://scene/script/network/match_network_bridge.gd")
const SpectatorScript = preload("res://scene/script/ui/spectator_controller.gd")
const LobbyScript = preload("res://scene/script/ui/pvp_lobby.gd")
const MapLoader = preload("res://addons/pas_map_runtime/map_loader.gd")
const MapTransferScript = preload("res://addons/pas_map_runtime/map_transfer.gd")
const MapRoomScript = preload("res://addons/pas_map_runtime/map_room_network.gd")
const MapPanelScript = preload("res://addons/pas_map_runtime/map_lobby_panel.gd")
const MapSessionNetworkScript = preload("res://addons/pas_map_runtime/map_session_network.gd")
const MapHazardScript = preload("res://addons/pas_map_runtime/map_hazard_authority.gd")
const MapEnemyScript = preload("res://addons/pas_map_runtime/map_enemy_network.gd")

@export_range(1, 65535, 1) var listen_port: int = 24577
@export_range(1, 16, 1) var max_players: int = 16
@export var first_spawn_position: Vector2 = Vector2(-120.0, -11.0)
@export_range(8.0, 64.0, 1.0) var spawn_spacing: float = 24.0

var _session: NetworkSession
var _bridge: MatchNetworkBridge
var _actors: Dictionary = {}
var _actor_seats: Dictionary = {}
var _saved_identity: Dictionary = {}
var _last_address: String = "127.0.0.1"
var _lobby: PvpLobby
var _spectator_camera: SpectatorController
var _map_panel
var _map_transfer: PASMapTransfer
var _map_room: Node
var _map_session_network: Node
var _map_hazards: Node
var _map_enemies: Node
var _active_map: Node2D
var _map_spawns: Dictionary = {}
var _map_spawn_candidates: Array[Dictionary] = []
var _respawn_random := RandomNumberGenerator.new()
var _mounted_map_revision := 0
var _mounted_map_sha := ""
var _pending_identity: Dictionary = {}
var _map_state_seen := false
var _room_fade: ColorRect
var _travel_sequence := 0
var _visible_room_id := ""
var _last_move_input := Vector2.ZERO

## 初始化联机地图中四个星星候选、撤离桌子和本地 HUD，再建立房间界面。
func _ready() -> void:
	# Candidate stars are invisible until the host freezes the opening roster.
	for star: Area2D in [$WinningPoint, $StarCandidate2, $StarCandidate3, $StarCandidate4]:
		star.set_network_controlled(true)
		star.apply_network_star({})
	$wtable.set_network_controlled(true)
	$UILayer.unbind_actor()
	$DeathScreen.unbind_actor()
	$CombatHUD.unbind_actor()
	_spectator_camera = SpectatorScript.new()
	_spectator_camera.name = "SpectatorCamera"
	_spectator_camera.enabled = false
	add_child(_spectator_camera)
	_build_lobby()
	_map_panel = MapPanelScript.new()
	_map_panel.name = "MapLobbyPanel"
	add_child(_map_panel)
	_map_panel.ready_requested.connect(_on_map_ready_requested)
	_map_panel.map_selected.connect(_on_map_selected)
	_map_panel.scripts_option_changed.connect(func(enabled: bool) -> void:
		if is_instance_valid(_map_session_network):
			_map_session_network.set_scripts_enabled(enabled))
	var fade_layer := CanvasLayer.new()
	fade_layer.layer = 100
	add_child(fade_layer)
	_room_fade = ColorRect.new()
	_room_fade.color = Color.BLACK
	_room_fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_room_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_room_fade.visible = false
	fade_layer.add_child(_room_fade)

## 逐帧更新比赛结果文本与观战镜头；只让已撤离的本地玩家进入观战。
func _process(_delta: float) -> void:
	if not is_instance_valid(_bridge) or not is_instance_valid(_session): return
	var local_id := String(_session.get_local_identity().get("player_id", ""))
	_update_match_status(local_id)
	if is_instance_valid(_active_map) and is_instance_valid(_map_session_network) \
			and _bridge.is_host_authority():
		_map_session_network.poll_star_events()
		_map_session_network.poll_platforms()
		_map_session_network.poll_touch_doors()
	_spectator_camera.update_view(local_id, _actors, _bridge)
	_update_room_visibility(local_id)

## Bind keyboard movement to the same authority path used by combat.
func _physics_process(_delta: float) -> void:
	if not is_instance_valid(_bridge) or not _bridge.can_submit_command():
		_last_move_input = Vector2.ZERO
		return
	var actor := _actors.get(String(_bridge.get_local_player_id())) as CharacterBody2D
	if not is_instance_valid(actor) or actor.get("is_dead") or actor.get("_extracted"):
		_last_move_input = Vector2.ZERO
		return
	var direction := Vector2(Input.get_axis("left", "right"), Input.get_axis("up", "down"))
	if direction != _last_move_input and _bridge.submit_move(direction) > 0:
		_last_move_input = direction
	if Input.is_action_just_pressed("jump"): _bridge.submit_jump()
	if Input.is_action_just_pressed("dash"): _bridge.submit_dash(direction)

## 从桥读取权威比赛阶段，覆盖等待界面之外的状态文本。
func _update_match_status(local_id: String) -> void:
	var match_state: Dictionary = _bridge.get_match_state()
	if String(match_state.get("phase", "waiting")) == "waiting": return
	_lobby.set_status(_match_status_text(match_state, local_id))

## 把比赛阶段、剩余时间和本玩家结果转换为玩家可读文案。
func _match_status_text(match_state: Dictionary, local_id: String) -> String:
	var phase := String(match_state.get("phase", "waiting"))
	var results: Dictionary = match_state.get("results", {})
	var result := String(results.get(local_id, ""))
	if phase == "running":
		if result == "win": return "撤离成功 · 观战中（Tab 切换视角）"
		if result == "loss": return "已出局 · 观战中（Tab 切换视角）"
		return "对局进行中 · 剩余 %d 秒" % ceili(float(match_state.get("remaining_ticks", 0)) / 60.0)
	if phase == "ended":
		var outcome := "胜利" if result == "win" else "失败"
		var reason := String(match_state.get("end_reason", ""))
		var reason_text: String = String({"time_limit": "时间到", "all_stars_consumed": "星星已耗尽", "no_contenders": "无人继续参赛"}.get(reason, "对局结束"))
		return "对局结束 · %s · %s" % [outcome, reason_text]
	return ""

## 观战时处理 Tab 切换目标；已被 UI 消费的输入不会再处理。
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_TAB:
		if is_instance_valid(_spectator_camera) and _spectator_camera.enabled and is_instance_valid(_session):
			_spectator_camera.cycle_target(String(_session.get_local_identity().get("player_id", "")), _actors, _bridge)
			get_viewport().set_input_as_handled()
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F \
			and is_instance_valid(_active_map) and is_instance_valid(_map_session_network) \
			and is_instance_valid(_session):
		var local_id := String(_session.get_local_identity().get("player_id", ""))
		var actor: Node2D = _actors.get(local_id) as Node2D
		if is_instance_valid(actor) and _map_session_network.request_nearby_door(
				local_id, actor.global_position):
			get_viewport().set_input_as_handled()

## 创建简易房间面板和按钮；当前界面在脚本中动态生成。
func _build_lobby() -> void:
	_lobby = LobbyScript.new()
	_lobby.name = "PvPLobby"
	add_child(_lobby)
	_lobby.configure(listen_port, _last_address)
	_lobby.host_requested.connect(_on_host_pressed)
	_lobby.join_requested.connect(_on_join_pressed)
	_lobby.reconnect_requested.connect(_on_reconnect_pressed)
	_lobby.start_requested.connect(_on_start_pressed)

## 创建会话与桥接节点，并把身份、快照及关闭信号连接到此场景。
func _make_network() -> void:
	_session = SessionScript.new()
	_session.name = "NetworkSession"
	add_child(_session)
	_bridge = BridgeScript.new()
	_bridge.name = "MatchNetworkBridge"
	_bridge.auto_bind_world = false
	add_child(_bridge)
	_map_transfer = MapTransferScript.new()
	_map_transfer.name = "MapTransfer"
	add_child(_map_transfer)
	_map_room = MapRoomScript.new()
	_map_room.name = "MapRoomNetwork"
	add_child(_map_room)
	_map_room.map_load_requested.connect(_on_map_load_requested)
	_map_room.state_changed.connect(_on_map_room_state_changed)
	_map_room.map_error.connect(_on_map_error)
	_map_session_network = MapSessionNetworkScript.new()
	_map_session_network.name = "MapSessionNetwork"
	add_child(_map_session_network)
	_map_session_network.state_applied.connect(_on_map_routes_changed)
	_map_session_network.player_travelled.connect(_on_map_player_travelled)
	_map_hazards = MapHazardScript.new()
	_map_hazards.name = "MapHazardAuthority"
	add_child(_map_hazards)
	_map_enemies = MapEnemyScript.new()
	_map_enemies.name = "MapEnemyNetwork"
	add_child(_map_enemies)
	_session.identity_assigned.connect(_on_identity_assigned)
	_session.join_failed.connect(_on_join_failed)
	_session.player_joined.connect(_on_host_player_joined)
	_bridge.baseline_applied.connect(_on_replicas_updated)
	_bridge.replicas_updated.connect(_on_replicas_updated)
	_bridge.session_closed.connect(_on_session_closed)

## 停止旧会话、解绑 HUD 和角色，等待一帧让旧 RPC 节点完全退出树。
func _release_network() -> void:
	if is_instance_valid(_session) and _session.is_active():
		_session.stop()
	if is_instance_valid(_bridge): _bridge.queue_free()
	if is_instance_valid(_map_room): _map_room.queue_free()
	if is_instance_valid(_map_transfer): _map_transfer.queue_free()
	if is_instance_valid(_map_session_network): _map_session_network.queue_free()
	if is_instance_valid(_map_hazards): _map_hazards.queue_free()
	if is_instance_valid(_map_enemies): _map_enemies.queue_free()
	if is_instance_valid(_session): _session.queue_free()
	_bridge = null
	_map_room = null
	_map_transfer = null
	_map_session_network = null
	_map_hazards = null
	_map_enemies = null
	_session = null
	if is_instance_valid(_active_map): _active_map.queue_free()
	_active_map = null
	_map_spawns.clear()
	_map_spawn_candidates.clear()
	_mounted_map_revision = 0
	_mounted_map_sha = ""
	_actor_seats.clear()
	_pending_identity.clear()
	_map_state_seen = false
	_set_embedded_world_active(true)
	if is_instance_valid(_map_panel): _map_panel.set_connected(false)
	for actor: Node in _actors.values():
		if is_instance_valid(actor): actor.queue_free()
	_actors.clear()
	if is_instance_valid(_spectator_camera): _spectator_camera.reset_view()
	$UILayer.unbind_actor()
	$DeathScreen.unbind_actor()
	$CombatHUD.unbind_actor()
	# Both nodes and their RPC paths must be gone before creating a new session.
	await get_tree().process_frame

## 建房并绑定权威世界；成功后为房主创建本地角色和开始按钮。
func _on_host_pressed() -> void:
	var selection: Dictionary = _map_panel.get_selection()
	_set_connecting(true)
	await _release_network()
	_make_network()
	var error: int = _session.host(listen_port, {"seats": max_players})
	if error != OK or not _bridge.configure(_session):
		_lobby.set_status("建房失败：%d" % error)
		_set_connecting(false)
		return
	_map_transfer.configure(_session)
	_map_room.configure(_session, _map_transfer, _bridge)
	_map_panel.set_connected(true, true)
	if not String(selection.get("map_id", "")).is_empty():
		var selected: Dictionary = _map_room.select_host_map(
			String(selection.map_id), String(selection.sha256))
		if not selected.get("ok", false) or not is_instance_valid(_active_map):
			_lobby.set_status("地图加载失败：%s" % String(selected.get("error", "无法挂载地图")))
			_session.stop()
			_set_connecting(false)
			return
	var identity: Dictionary = _session.get_local_identity()
	_ensure_actor(String(identity.get("player_id", "")), true, int(identity.get("seat", 1)))
	_lobby.show_host_start()
	_lobby.set_status("房间已建立，端口 %d · 等待玩家" % listen_port)

## 以新玩家身份加入输入框指定的房主地址。
func _on_join_pressed() -> void:
	await _join_with_identity({})

## 复用保存的身份凭据，尝试在保留期内取回原席位。
func _on_reconnect_pressed() -> void:
	if _saved_identity.is_empty(): return
	_lobby.set_address(_last_address)
	await _join_with_identity(_saved_identity)

## 建立客户端会话并传入可选重连凭据；连接结果由会话信号回报。
func _join_with_identity(resume: Dictionary) -> void:
	_last_address = _lobby.get_address()
	if _last_address.is_empty():
		_lobby.set_status("请输入房主 IP")
		return
	_set_connecting(true)
	await _release_network()
	_make_network()
	var error: int = _session.join(_last_address, listen_port, resume)
	if error != OK or not _bridge.configure(_session):
		_lobby.set_status("加入失败：%d" % error)
		_set_connecting(false)
		return
	_map_transfer.configure(_session)
	_map_room.configure(_session, _map_transfer, _bridge)
	_map_panel.set_connected(true)
	_bridge.bind_world(self, 0)
	_lobby.set_status("连接 %s:%d…" % [_last_address, listen_port])

## 按开局人数冻结星星配额，登记地图实体后由房主启动比赛。
func _on_start_pressed() -> void:
	if not is_instance_valid(_bridge) or not _bridge.is_host_authority(): return
	if is_instance_valid(_active_map) and not _map_room.can_start():
		_lobby.set_status("等待所有玩家加载地图并准备")
		return
	if is_instance_valid(_active_map) and _map_panel.allow_custom_scripts() \
			and not _active_map.activate_custom_scripts():
		_lobby.set_status("地图脚本编译失败")
		return
	var opening_count: int = _bridge.get_authority().get_player_ids().size()
	var quota := mini(ceili(float(opening_count) / 4.0), 4)
	_bridge.bind_world(_get_world_root(), quota)
	if _bridge.start_match():
		if is_instance_valid(_active_map):
			_map_room.mark_started()
			if not _map_session_network.start_match():
				_on_map_error("地图路线初始化失败")
			if is_instance_valid(_map_enemies): _map_enemies.start_match()
			for trap in _active_map.find_children("*", "Area2D", true, false):
				if trap is PASMapTrap: trap.enabled = true
		_lobby.mark_match_started()
		_lobby.set_status("对局开始 · %d 人，%d 颗星星" % [opening_count, quota])
	else:
		_lobby.set_status("开始失败，请检查房间人数和地图星星")

## 房主为新席位创建权威角色，并刷新等待人数。
func _on_host_player_joined(peer_id: int, player_id: String) -> void:
	if not is_instance_valid(_bridge) or not _bridge.is_host_authority(): return
	var identity: Dictionary = _session.get_identity_for_peer(peer_id)
	_ensure_actor(player_id, false, int(identity.get("seat", 1)))
	if _lobby.can_start():
		_lobby.set_status("等待开始 · 已入场 %d 人" % _bridge.get_authority().get_player_ids().size())

## 客户端保存稳定玩家身份，创建自己的本地受控角色。
func _on_identity_assigned(identity: Dictionary) -> void:
	_saved_identity = identity.duplicate(true)
	_pending_identity = identity.duplicate(true)
	_try_spawn_pending_identity()
	_lobby.set_status("已加入，等待房主地图公告")

## 客户端按已应用快照创建、更新或移除远端角色。
func _on_replicas_updated(_packet: Dictionary) -> void:
	if not is_instance_valid(_bridge) or _bridge.is_host_authority() or not _bridge.has_baseline(): return
	if not _map_state_seen or (_map_room != null and \
			not String(_map_room.get_state().get("map_id", "")).is_empty() \
			and not is_instance_valid(_active_map)):
		return
	var states: Dictionary = _bridge.get_replica_states()
	var local_id := String(_session.get_local_identity().get("player_id", ""))
	for id_variant: Variant in states.keys():
		var id := String(id_variant)
		_ensure_actor(id, id == local_id, 1, states[id_variant])
	for id_variant: Variant in _actors.keys():
		var id := String(id_variant)
		if states.has(id) or id == local_id: continue
		_bridge.unbind_player(StringName(id))
		var actor: Node = _actors[id]
		_actors.erase(id)
		_actor_seats.erase(id)
		if is_instance_valid(actor): actor.queue_free()
	_update_match_status(local_id)

## 按稳定玩家 ID 实例化一次角色，并按本地/远端身份绑定输入、镜头与 HUD。
func _ensure_actor(player_id: String, local: bool, seat: int,
		state: Dictionary = {}) -> void:
	if player_id.is_empty() or _actors.has(player_id) or not is_instance_valid(_bridge): return
	var actor := PlayerScene.instantiate() as CharacterBody2D
	actor.name = "Actor_%s" % player_id
	actor.set("is_locally_controlled", local)
	actor.scale = Vector2(0.03, 0.03)
	actor.collision_mask = 297
	var spawn_x := first_spawn_position.x + float((maxi(seat, 1) - 1) % 16) * spawn_spacing
	var spawn_position := Vector2(spawn_x, first_spawn_position.y)
	if _map_spawns.has(seat): spawn_position = _map_spawns[seat].position
	actor.position = state.get("position", spawn_position)
	actor.set_meta("pas_last_safe_floor", actor.position)
	var camera := actor.get_node_or_null("Camera2D") as Camera2D
	if camera != null: camera.enabled = local
	add_child(actor)
	if not _bridge.bind_actor(StringName(player_id), actor, local):
		actor.queue_free()
		return
	_actors[player_id] = actor
	_actor_seats[player_id] = seat
	if local and is_instance_valid(_active_map) and _map_spawns.has(seat):
		_activate_local_room(String(_map_spawns[seat].room_id))
	if _bridge.is_host_authority() and is_instance_valid(_active_map) \
			and is_instance_valid(_map_session_network) and _map_spawns.has(seat):
		_map_session_network.set_player_room(player_id, String(_map_spawns[seat].room_id))
	if local:
		if camera != null: camera.make_current()
		$UILayer.bind_actor(actor)
		$DeathScreen.bind_actor(actor)
		$CombatHUD.bind_actor(actor)

## 把会话拒绝原因显示给玩家，并恢复连接按钮。
func _on_join_failed(reason: String) -> void:
	_lobby.set_status("加入失败：%s" % reason)
	_set_connecting(false)

## 会话关闭后显示可重试状态，按保存身份决定是否显示重连。
func _on_session_closed() -> void:
	_lobby.set_status("连接已结束，可重新加入")
	_set_connecting(false)
	_lobby.hide_host_start()

## 连接期间隐藏重复操作按钮，结束后恢复可用入口。
func _set_connecting(connecting: bool) -> void:
	_lobby.set_connecting(connecting, not _saved_identity.is_empty())

func _get_world_root() -> Node:
	return _active_map if is_instance_valid(_active_map) else self

## Imported maps replace the embedded stage only after the package is loaded.
func _set_embedded_world_active(active: bool) -> void:
	$TileMapLayer.visible = active
	$TileMapLayer.collision_enabled = active
	for area: Area2D in [$WinningPoint, $StarCandidate2, $StarCandidate3,
			$StarCandidate4, $wtable]:
		area.visible = active
		area.set_deferred("monitoring", active)
		area.set_deferred("monitorable", active)
		var collision := area.get_node_or_null("CollisionShape2D") as CollisionShape2D
		if collision != null: collision.set_deferred("disabled", not active)

func _on_map_selected(map_id: String, sha256: String) -> void:
	if not is_instance_valid(_session) or not _session.is_host() \
			or not is_instance_valid(_map_room): return
	if map_id.is_empty():
		if not _map_room.clear_host_map():
			_on_map_error("比赛开始后不能更换地图")
			_map_panel.set_room_state(_map_room.get_state(),
				_session.multiplayer.get_unique_id())
		return
	var selected: Dictionary = _map_room.select_host_map(map_id, sha256)
	if not selected.get("ok", false):
		_on_map_error(String(selected.get("error", "无法更换地图")))
		_map_panel.set_room_state(_map_room.get_state(),
			_session.multiplayer.get_unique_id())
		return
	_lobby.set_status("地图已更换，等待所有玩家重新加载并准备")

func _remove_imported_map() -> void:
	_visible_room_id = ""
	if is_instance_valid(_bridge) and _bridge.is_host_authority():
		_bridge.get_authority().set_respawn_selector(Callable())
		_bridge.get_authority().set_enemy_provider(Callable())
	if is_instance_valid(_map_enemies): _map_enemies.reset_map()
	if is_instance_valid(_active_map):
		remove_child(_active_map)
		_active_map.queue_free()
	_active_map = null
	_map_spawns.clear()
	_map_spawn_candidates.clear()
	_mounted_map_revision = 0
	_mounted_map_sha = ""

func _restore_original_map() -> void:
	if not is_instance_valid(_active_map): return
	if is_instance_valid(_map_hazards): _map_hazards.reset_map()
	_remove_imported_map()
	if is_instance_valid(_map_session_network): _map_session_network.reset_map()
	_set_embedded_world_active(true)
	if is_instance_valid(_bridge) and not _bridge.is_host_authority():
		_bridge.replace_world(self, 0)
	_reposition_waiting_actors()

func _reposition_waiting_actors() -> void:
	if not is_instance_valid(_bridge) \
			or String(_bridge.get_match_state().get("phase", "waiting")) != "waiting":
		return
	var host := _bridge.is_host_authority()
	var local_id := String(_session.get_local_identity().get("player_id", ""))
	for player_id in _actors:
		if not host and player_id != local_id: continue
		var actor: CharacterBody2D = _actors[player_id] as CharacterBody2D
		if not is_instance_valid(actor): continue
		var seat := int(_actor_seats.get(player_id, 0))
		if seat < 1: continue
		var position := Vector2(first_spawn_position.x + float((seat - 1) % 16) \
			* spawn_spacing, first_spawn_position.y)
		if _map_spawns.has(seat):
			position = _map_spawns[seat].position
			if player_id == local_id:
				_activate_local_room(String(_map_spawns[seat].room_id))
			if host and is_instance_valid(_map_session_network):
				_map_session_network.set_player_room(player_id,
					String(_map_spawns[seat].room_id))
		actor.global_position = position
		actor.set_meta("pas_last_safe_floor", position)
		actor.velocity = Vector2.ZERO
		if actor.get("spawn_position") != null: actor.set("spawn_position", position)

func _activate_local_room(room_id: String) -> void:
	if not is_instance_valid(_active_map) or not is_instance_valid(_bridge): return
	if room_id == _visible_room_id: return
	_visible_room_id = room_id
	for room in _active_map.get_rooms():
		var active := String(room.get_room_id()) == room_id
		room.visible = active
		if not _bridge.is_host_authority():
			room.process_mode = Node.PROCESS_MODE_INHERIT if active else Node.PROCESS_MODE_DISABLED

func _update_room_visibility(local_id: String) -> void:
	if not is_instance_valid(_active_map) or not is_instance_valid(_map_session_network): return
	var viewed_id := _spectator_camera.get_target_id() \
		if _spectator_camera.enabled else local_id
	var viewed_room: String = _map_session_network.get_player_room(viewed_id)
	if viewed_room.is_empty(): return
	if not _room_fade.visible: _activate_local_room(viewed_room)
	for player_id in _actors:
		var actor: Node2D = _actors[player_id] as Node2D
		if is_instance_valid(actor):
			var displayed: bool = _map_session_network.get_player_room(player_id) == viewed_room
			if not displayed: actor.visible = false
			elif not actor.get_meta("pas_displayed", true): actor.visible = true
			actor.set_meta("pas_displayed", displayed)

func _on_map_player_travelled(player_id: String, room_id: String, _position: Vector2) -> void:
	if not is_instance_valid(_session) or player_id != String(
			_session.get_local_identity().get("player_id", "")): return
	_travel_sequence += 1
	var sequence := _travel_sequence
	_room_fade.visible = true
	await get_tree().create_timer(0.18).timeout
	if sequence != _travel_sequence or not is_instance_valid(_active_map): return
	_activate_local_room(room_id)
	await get_tree().create_timer(0.12).timeout
	if sequence == _travel_sequence: _room_fade.visible = false

## A respawn is chosen by the host from the detected perimeter rooms.
func _pick_map_respawn(player_id: StringName, fallback: Vector2) -> Vector2:
	if _map_spawn_candidates.is_empty(): return fallback
	var candidate: Dictionary = _map_spawn_candidates[
		_respawn_random.randi_range(0, _map_spawn_candidates.size() - 1)]
	if is_instance_valid(_map_session_network):
		_map_session_network.set_player_room(String(player_id), String(candidate.room_id), false)
		_map_session_network.announce_player_room(String(player_id),
			String(candidate.room_id), candidate.position)
	var actor: Node2D = _actors.get(String(player_id)) as Node2D
	if is_instance_valid(actor): actor.set_meta("pas_last_safe_floor", candidate.position)
	return candidate.position

## Re-evaluate usable perimeter rooms whenever the host changes door links.
## Only the opening reroll moves existing actors; later rerolls affect respawns.
func _on_map_routes_changed(snapshot: Dictionary) -> void:
	if not is_instance_valid(_active_map) or not is_instance_valid(_bridge) \
			or not _bridge.is_host_authority(): return
	if is_instance_valid(_map_enemies): _map_enemies.refresh_spawns()
	if is_instance_valid(_map_hazards): _map_hazards.refresh_room_bottoms()
	_map_spawn_candidates = MapLoader.spawn_candidates(_active_map,
		snapshot.get("routes", {}))
	_map_spawns = MapLoader.assign_spawns(_map_spawn_candidates,
		_session.get_match_epoch() + int(snapshot.get("revision", 0)))
	if int(snapshot.get("revision", 0)) != 1: return
	for player_id in _actors:
		var seat := int(_actor_seats.get(player_id, 0))
		if not _map_spawns.has(seat): continue
		var actor: CharacterBody2D = _actors[player_id] as CharacterBody2D
		if not is_instance_valid(actor): continue
		var selected: Dictionary = _map_spawns[seat]
		actor.global_position = selected.position
		actor.velocity = Vector2.ZERO
		actor.spawn_position = selected.position
		actor.set_meta("pas_last_safe_floor", selected.position)
		_map_session_network.set_player_room(player_id, String(selected.room_id))
		if player_id == String(_session.get_local_identity().get("player_id", "")):
			_activate_local_room(String(selected.room_id))

func _on_map_load_requested(map_id: String, sha256: String, revision: int) -> void:
	var loaded: Dictionary = MapLoader.load_map(map_id, sha256, _session.get_match_epoch())
	if not loaded.get("ok", false):
		_on_map_error(String(loaded.get("error", "地图校验失败")))
		return
	_remove_imported_map()
	_active_map = loaded.map
	_mounted_map_revision = revision
	_mounted_map_sha = sha256
	_active_map.name = "ImportedMap"
	add_child(_active_map)
	_map_spawns = loaded.spawns
	_map_spawn_candidates = loaded.spawn_candidates
	if _bridge.is_host_authority():
		_respawn_random.seed = _session.get_match_epoch()
		_bridge.get_authority().set_respawn_selector(_pick_map_respawn)
	_set_embedded_world_active(false)
	for node in _active_map.find_children("*", "Area2D", true, false):
		if node.is_in_group("network_star") and node.has_method("set_network_controlled"):
			node.set_network_controlled(true)
			node.apply_network_star({})
		elif node.is_in_group("table") and node.has_method("set_network_controlled"):
			node.set_network_controlled(true)
		elif node is PASMapTrap:
			node.enabled = false
	if is_instance_valid(_bridge) and not _bridge.is_host_authority():
		_bridge.replace_world(_active_map, 0)
	_map_session_network.set_scripts_enabled(_map_panel.allow_custom_scripts())
	if not _map_session_network.configure(_session, _bridge, _active_map, _resolve_actor):
		_on_map_error("地图路线组件初始化失败")
		return
	if _bridge.is_host_authority():
		_map_hazards.configure(_active_map, _bridge, _resolve_actor,
			func(player_id: String) -> String: return _map_session_network.get_player_room(player_id))
	_map_enemies.configure(_session, _active_map)
	if _bridge.is_host_authority():
		_bridge.get_authority().set_enemy_provider(_map_enemies.get_targets)
	_reposition_waiting_actors()
	if not _map_room.confirm_map_loaded(revision, sha256):
		_on_map_error("地图加载回执与房主版本不一致")
		return
	_try_spawn_pending_identity()
	if is_instance_valid(_bridge) and not _bridge.is_host_authority() and _bridge.has_baseline():
		_on_replicas_updated({})

func _on_map_room_state_changed(snapshot: Dictionary) -> void:
	_map_state_seen = true
	if String(snapshot.get("map_id", "")).is_empty():
		_restore_original_map()
	elif is_instance_valid(_active_map) and (
			_mounted_map_revision != int(snapshot.get("map_revision", 0)) \
			or _mounted_map_sha != String(snapshot.get("sha256", ""))):
		_restore_original_map()
	if is_instance_valid(_map_panel) and is_instance_valid(_session):
		_map_panel.set_room_state(snapshot, _session.multiplayer.get_unique_id())
	_try_spawn_pending_identity()
	if is_instance_valid(_bridge) and _bridge.is_host_authority() \
			and is_instance_valid(_map_session_network) \
			and int(_map_session_network.get_snapshot().get("revision", 0)) > 0:
		for peer_id in snapshot.get("peers", {}):
			if int(peer_id) > 1 and bool(snapshot.peers[peer_id].loaded):
				_map_session_network.send_current_state(int(peer_id))
				_map_enemies.send_current_state(int(peer_id))

func _try_spawn_pending_identity() -> void:
	if _pending_identity.is_empty() or not _map_state_seen: return
	var map_id := String(_map_room.get_state().get("map_id", "")) if _map_room != null else ""
	if not map_id.is_empty() and (not is_instance_valid(_active_map) \
			or String(_active_map.get("map_id")) != map_id):
		return
	var identity := _pending_identity.duplicate(true)
	_pending_identity.clear()
	_ensure_actor(String(identity.get("player_id", "")), true, int(identity.get("seat", 1)))
	_lobby.set_status("已加入，等待房主开始")

func _on_map_ready_requested(ready: bool) -> void:
	if _map_room == null or not _map_room.set_local_ready(ready):
		_lobby.set_status("地图尚未加载完成，暂不能准备")

func _on_map_error(message: String) -> void:
	_lobby.set_status("地图错误：" + message)
	if is_instance_valid(_map_panel): _map_panel.set_error(message)

func _resolve_actor(player_id: String) -> Node2D:
	return _actors.get(player_id) as Node2D
