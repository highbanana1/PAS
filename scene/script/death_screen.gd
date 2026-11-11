## 死亡遮罩：显示透明倒计时，同时让世界继续运行。

extends CanvasLayer

var _actor: Node2D
var _lifecycle: Node
@onready var countdown: Label = %Countdown


## 节点进入场景树时取得子节点、连接信号并建立初始状态。
func _ready() -> void:
	# Render the 12px glyph grid at integer multiples, without smoothing.
	var pixel_font: FontFile = preload("res://asset/fonts/fusion-pixel-12px-monospaced-zh_hans.otf.woff2").duplicate()
	pixel_font.antialiasing = TextServer.FONT_ANTIALIASING_NONE
	pixel_font.hinting = TextServer.HINTING_NONE
	pixel_font.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_DISABLED
	pixel_font.oversampling = 1.0
	for label: Label in [%Title, %Countdown, %Caption]:
		label.add_theme_font_override("font", pixel_font)


## 兼容玩家绑定入口，转交给角色绑定逻辑。
func bind_player(player: Node2D) -> void:
	bind_actor(player)

## 绑定角色，订阅其状态并刷新界面或输入目标。
func bind_actor(actor: Node2D) -> void:
	unbind_actor()
	if not is_instance_valid(actor) or actor.get("is_locally_controlled") == false or not actor.has_method("get_respawn_component"): return
	_actor = actor
	_lifecycle = actor.get_respawn_component()
	_lifecycle.died.connect(_on_character_died)
	_lifecycle.countdown_changed.connect(_update_countdown)
	_lifecycle.respawn_requested.connect(_on_respawn)
	_actor.tree_exiting.connect(unbind_actor)
	if _lifecycle.dead: _on_character_died()

## 解除当前角色绑定并清空旧状态，避免复用时显示残留。
func unbind_actor() -> void:
	if is_instance_valid(_lifecycle):
		if _lifecycle.died.is_connected(_on_character_died): _lifecycle.died.disconnect(_on_character_died)
		if _lifecycle.countdown_changed.is_connected(_update_countdown): _lifecycle.countdown_changed.disconnect(_update_countdown)
		if _lifecycle.respawn_requested.is_connected(_on_respawn): _lifecycle.respawn_requested.disconnect(_on_respawn)
	if is_instance_valid(_actor) and _actor.tree_exiting.is_connected(unbind_actor): _actor.tree_exiting.disconnect(unbind_actor)
	_actor = null
	_lifecycle = null
	hide()

## 本地角色死亡后显示透明遮罩并刷新初始倒计时。
func _on_character_died() -> void:
	_update_countdown(_lifecycle.time_left)
	show()

## 角色复活时隐藏死亡遮罩。
func _on_respawn(_position: Vector2) -> void:
	hide()

## 把剩余秒数写入倒计时标签；不暂停游戏树。
func _update_countdown(seconds_left: float) -> void:
	countdown.text = str(maxi(ceili(seconds_left), 0))
