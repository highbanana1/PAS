## 霰弹枪表现：生成五颗散射弹丸，并协调射击、枪火和上膛间隔。

extends "res://scene/script/weapons/weapon_base.gd"
const BULLET = preload("res://scene/bullet.tscn")
const MUZZLE_FLASH = preload("res://scene/muzzle_flash.tscn")

var pellet_count: int = 5
@export_range(0.0, 90.0) var spread_degrees: float = 15.0
var pellet_damage: int = 2
@export_range(0.0, 0.25, 0.01) var pellet_speed_variation: float = 0.08

## One complete recoil/pump cycle before the next shot.
var shot_interval: float = 0.65

## Damage, count and timing share the WeaponController Inspector resource with host authority.
func apply_combat_rules(rules: Dictionary) -> void:
	pellet_count = int(rules.get("pellet_count", pellet_count))
	pellet_damage = int(rules.get("pellet_damage", pellet_damage))
	shot_interval = float(rules.get("interval", shot_interval))

var _spread_rng := RandomNumberGenerator.new()

## 对象创建时初始化默认数据，不依赖已经挂入场景树的节点。
func _init() -> void:
	_spread_rng.randomize()

## 设置散射随机种子，使测试或权威模拟可复现同次射击。
func set_spread_seed(value: int) -> void:
	_spread_rng.seed = value

@onready var muzzle: Marker2D = $Marker2D
@onready var _shot_cycle: Node2D = $ShotCycle

## 切换此武器的可见性与输入响应。
func set_active(enabled: bool) -> void:
	super.set_active(enabled)
	if enabled and is_instance_valid(_shot_cycle): _shot_cycle.resume_visual()
	# Remote gun pose/commands are supplied externally, never polled locally.
	set_process(enabled and is_instance_valid(actor) and actor.get("is_locally_controlled") != false)

## 按照目标方向更新武器朝向与表现。
func aim(direction: Vector2) -> void:
	super.aim(direction)
	global_rotation = aim_direction.angle()
	rotation_degrees = wrapf(rotation_degrees, 0.0, 360.0)
	scale.y = -1.0 if rotation_degrees > 90.0 and rotation_degrees < 270.0 else 1.0

## 每个渲染帧推进输入或视觉状态；不承担权威伤害结算。
func _process(_delta: float) -> void:
	if active: aim(aim_direction)

## 为一次霰弹发射生成非整齐的散射角偏移。
func generate_pellet_offsets() -> Array[float]:
	var count := clampi(pellet_count, 1, 20)
	var spread := spread_degrees if is_finite(spread_degrees) else 15.0
	var half_angle := deg_to_rad(clampf(spread, 0.0, 90.0)) * 0.5
	var offsets: Array[float] = []
	for index in range(count):
		# Independent center-weighted samples, no fixed pattern or center pellet.
		var offset := 0.0 if count == 1 else (_spread_rng.randf_range(-0.5,0.5) + _spread_rng.randf_range(-0.5,0.5)) * half_angle
		offsets.append(offset)
	return offsets

## 发起当前武器的一次攻击；返回是否真正开始。
func attack(direction: Vector2) -> bool:
	if not can_attack(): return false
	aim(direction)
	for offset in generate_pellet_offsets():
		var bullet = BULLET.instantiate()
		bullet.shooter = actor
		bullet.damage = pellet_damage
		var variation := clampf(pellet_speed_variation,0.0,0.25) if is_finite(pellet_speed_variation) else 0.08
		bullet.speed_multiplier = 1.0 + _spread_rng.randf_range(-variation,variation) if pellet_count > 1 else 1.0
		bullet.global_position = muzzle.global_position
		bullet.rotation = global_rotation + offset
		bullet.set_fire_light_origin(muzzle.global_position)
		get_tree().root.add_child(bullet)
	play_fire_effect()
	_shot_cycle.begin_cycle(shot_interval)
	return true

## 触发枪口火光与射击反馈。
func play_fire_effect() -> void:
	var effect = MUZZLE_FLASH.instantiate()
	get_tree().root.add_child(effect)
	effect.play_at(muzzle.global_position, Vector2.RIGHT.rotated(global_rotation))

## 返回上膛周期模块，供控制器判断射击间隔。
func get_shot_cycle() -> Node2D:
	return _shot_cycle

## 只检查当前武器是否允许开火或挥砍，不发起攻击。
func can_attack() -> bool:
	return super.can_attack() and not is_busy()

## 查询武器是否仍处于攻击或上膛周期。
func is_busy() -> bool:
	return is_instance_valid(_shot_cycle) and _shot_cycle.is_busy()

## 中断正在进行的攻击或蓄势，并清理相关表现。
func cancel_attack() -> void:
	if is_instance_valid(_shot_cycle): _shot_cycle.cancel_visual()

## 清除临时状态并恢复初值，供复活或重新开局调用。
func reset_state() -> void:
	if is_instance_valid(_shot_cycle): _shot_cycle.reset_state()
