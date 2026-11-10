class_name PvpLobby
extends CanvasLayer

## 房间面板只负责输入、按钮状态与提示；建房和比赛规则留给场景入口。
signal host_requested()
signal join_requested()
signal reconnect_requested()
signal start_requested()

var _address: LineEdit
var _status: Label
var _host_button: Button
var _join_button: Button
var _reconnect_button: Button
var _start_button: Button

## 创建一次控件树，外部通过信号响应操作，无需了解按钮节点路径。
func configure(port: int, initial_address: String) -> void:
	layer = 10
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	panel.position = Vector2(16, 16)
	panel.custom_minimum_size = Vector2(230, 0)
	add_child(panel)
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 5)
	panel.add_child(list)
	var title := Label.new()
	title.text = "PvP · 星星撤离"
	list.add_child(title)
	_address = LineEdit.new()
	_address.placeholder_text = "房主 IP"
	_address.text = initial_address
	list.add_child(_address)
	_host_button = Button.new()
	_host_button.text = "建房"
	_host_button.pressed.connect(func() -> void: host_requested.emit())
	list.add_child(_host_button)
	_join_button = Button.new()
	_join_button.text = "加入"
	_join_button.pressed.connect(func() -> void: join_requested.emit())
	list.add_child(_join_button)
	_reconnect_button = Button.new()
	_reconnect_button.text = "重连"
	_reconnect_button.pressed.connect(func() -> void: reconnect_requested.emit())
	_reconnect_button.hide()
	list.add_child(_reconnect_button)
	_start_button = Button.new()
	_start_button.text = "房主开始"
	_start_button.pressed.connect(func() -> void: start_requested.emit())
	_start_button.hide()
	list.add_child(_start_button)
	_status = Label.new()
	_status.text = "等待建房或加入 · 端口 %d" % port
	list.add_child(_status)

func get_address() -> String:
	return _address.text.strip_edges()

func set_address(value: String) -> void:
	_address.text = value

func set_status(message: String) -> void:
	_status.text = message

## 连接期间避免重复点击；重连按钮只在保存了身份时出现。
func set_connecting(connecting: bool, can_reconnect: bool) -> void:
	_host_button.visible = not connecting
	_join_button.visible = not connecting
	_reconnect_button.visible = not connecting and can_reconnect

func show_host_start() -> void:
	_start_button.disabled = false
	_start_button.show()

func mark_match_started() -> void:
	_start_button.disabled = true

func can_start() -> bool:
	return _start_button.visible and not _start_button.disabled

func hide_host_start() -> void:
	_start_button.hide()
