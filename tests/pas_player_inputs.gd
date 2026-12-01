extends RefCounted

## Feed regular Godot key and mouse events into this process's viewport.
## This works in headless mode and does not use the desktop cursor.
var _keys := {}
var _mouse_down := false
var _mouse_position := Vector2.ZERO

func key(code: Key, down: bool) -> void:
	if down == _keys.has(code): return
	if down: _keys[code] = true
	else: _keys.erase(code)
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = down
	Input.parse_input_event(event)

func move(direction: float) -> void:
	key(KEY_A, direction < 0.0)
	key(KEY_D, direction > 0.0)

func aim(position: Vector2) -> void:
	if position == _mouse_position: return
	var event := InputEventMouseMotion.new()
	event.position = position
	event.global_position = position
	event.relative = position - _mouse_position
	_mouse_position = position
	Input.parse_input_event(event)

func fire(down: bool) -> void:
	if down == _mouse_down: return
	_mouse_down = down
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = _mouse_position
	event.global_position = _mouse_position
	event.pressed = down
	Input.parse_input_event(event)

func release() -> void:
	for code in _keys.keys(): key(code, false)
	fire(false)
