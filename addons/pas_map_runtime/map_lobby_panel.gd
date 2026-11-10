class_name PASMapLobbyPanel
extends CanvasLayer

## Small map selector beside the existing PvP lobby. The host chooses a
## package before creating the room; every player confirms readiness after
## the exact package has loaded.
signal ready_requested(ready: bool)
signal map_selected(map_id: String, sha256: String)
signal scripts_option_changed(enabled: bool)

const Catalog = preload("res://addons/pas_map_runtime/map_catalog.gd")

var _choice: OptionButton
var _status: Label
var _ready_button: Button
var _refresh_button: Button
var _scripts_option: CheckBox
var _entries: Array[Dictionary] = []
var _local_ready := false
var _connected := false
var _host := false
var _phase := "LOBBY"

func _ready() -> void:
	layer = 11
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	panel.offset_left = -250
	panel.offset_right = -16
	panel.offset_top = 16
	panel.offset_bottom = 0
	add_child(panel)
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 5)
	panel.add_child(list)
	var title := Label.new()
	title.text = "地图与准备"
	list.add_child(title)
	_choice = OptionButton.new()
	_choice.item_selected.connect(func(_index: int) -> void:
		if _connected and _host and _phase in ["LOBBY", "LOADING"]:
			var selection := get_selection()
			map_selected.emit(String(selection.map_id), String(selection.sha256)))
	list.add_child(_choice)
	_refresh_button = Button.new()
	_refresh_button.text = "刷新已导入地图"
	_refresh_button.pressed.connect(refresh_maps)
	list.add_child(_refresh_button)
	_scripts_option = CheckBox.new()
	_scripts_option.text = "运行此地图的自定义脚本"
	_scripts_option.tooltip_text = "脚本可访问本机文件和网络。只对信任的地图开启；房主和客户端各自选择。"
	_scripts_option.toggled.connect(func(enabled: bool) -> void: scripts_option_changed.emit(enabled))
	list.add_child(_scripts_option)
	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.text = "建房前选择地图"
	list.add_child(_status)
	_ready_button = Button.new()
	_ready_button.text = "准备"
	_ready_button.visible = false
	_ready_button.pressed.connect(func() -> void: ready_requested.emit(not _local_ready))
	list.add_child(_ready_button)
	refresh_maps()

func refresh_maps() -> void:
	if _choice == null: return
	var previous := get_selection()
	_entries.clear()
	_choice.clear()
	_entries.append({"map_id": "", "sha256": ""})
	_choice.add_item("原始地图")
	for entry in Catalog.list_maps():
		_entries.append(entry)
		_choice.add_item("%s · v%d" % [entry.map_id, int(entry.version)])
	for index in _entries.size():
		if _entries[index].map_id == previous.map_id \
				and _entries[index].sha256 == previous.sha256:
			_choice.select(index)
			break

func get_selection() -> Dictionary:
	if _choice == null or _choice.selected < 0 or _choice.selected >= _entries.size():
		return {"map_id": "", "sha256": ""}
	return _entries[_choice.selected].duplicate(true)

func allow_custom_scripts() -> bool:
	return _scripts_option != null and _scripts_option.button_pressed

func select_map(map_id: String, sha256: String) -> bool:
	if _choice == null: return false
	for index in _entries.size():
		if String(_entries[index].map_id) == map_id \
				and String(_entries[index].sha256) == sha256:
			_choice.select(index)
			return true
	return false

func set_connected(connected: bool, is_host: bool = false) -> void:
	_connected = connected
	_host = is_host
	_phase = "LOBBY"
	_choice.disabled = connected and not is_host
	_refresh_button.disabled = connected and not is_host
	if not connected:
		_status.text = "建房前选择地图"
		_ready_button.visible = false

func set_room_state(snapshot: Dictionary, local_peer_id: int) -> void:
	if _status == null: return
	_phase = String(snapshot.get("phase", "LOBBY"))
	_scripts_option.disabled = _phase not in ["LOBBY", "LOADING"]
	_choice.disabled = _connected and (not _host or _phase not in ["LOBBY", "LOADING"])
	_refresh_button.disabled = _choice.disabled
	var map_id := String(snapshot.get("map_id", ""))
	select_map(map_id, String(snapshot.get("sha256", "")))
	if map_id.is_empty():
		_status.text = "原始地图 · 房主等待开始"
		_ready_button.visible = false
		return
	var peers: Dictionary = snapshot.get("peers", {})
	var loaded := 0
	var ready := 0
	for state in peers.values():
		if bool(state.get("loaded", false)): loaded += 1
		if bool(state.get("ready", false)): ready += 1
	_status.text = "%s · %d/%d 已加载 · %d/%d 已准备" % [
		map_id, loaded, peers.size(), ready, peers.size()]
	var own: Dictionary = peers.get(local_peer_id, {})
	_local_ready = bool(own.get("ready", false))
	_ready_button.visible = String(snapshot.get("phase", "")) in ["LOBBY", "LOADING"]
	_ready_button.disabled = not bool(own.get("loaded", false))
	_ready_button.text = "取消准备" if _local_ready else "准备"

func set_error(message: String) -> void:
	if _status != null: _status.text = message
