extends SceneTree

const Platform = preload("res://addons/pas_map_runtime/scripts/moving_platform.gd")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var platform := AnimatableBody2D.new()
	platform.set_script(Platform)
	platform.end_offset = Vector2(80, 0)
	platform.speed = 60.0
	platform.collision_layer = 1
	platform.collision_mask = 1
	var platform_shape := CollisionShape2D.new()
	var floor_shape := RectangleShape2D.new()
	floor_shape.size = Vector2(48, 12)
	platform_shape.shape = floor_shape
	platform.add_child(platform_shape)
	root.add_child(platform)
	var rider := CharacterBody2D.new()
	rider.collision_layer = 2
	rider.collision_mask = 1
	rider.position = Vector2(0, -22)
	var rider_shape := CollisionShape2D.new()
	var body_shape := RectangleShape2D.new()
	body_shape.size = Vector2(16, 28)
	rider_shape.shape = body_shape
	rider.add_child(rider_shape)
	root.add_child(rider)
	for frame in 50:
		await physics_frame
		rider.velocity = Vector2(0, 40)
		rider.move_and_slide()
	var error_x := absf((rider.position.x - platform.position.x))
	var ok := rider.is_on_floor() and platform.position.x > 25.0 \
		and rider.position.x > 20.0 and error_x < 10.0
	print("PASMAP_PLATFORM_RIDER=", "PASS" if ok else "FAIL",
		" platform_x=", platform.position.x, " rider_x=", rider.position.x,
		" floor=", rider.is_on_floor())
	rider.free()
	platform.free()
	quit(0 if ok else 1)
