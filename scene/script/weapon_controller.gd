## 武器总控：切换枪剑、转发瞄准与攻击，并只在剑上启用格挡。

extends Node
const Guard = preload("res://scene/script/components/guard_component.gd")
const LocalInput = preload("res://scene/script/components/local_combat_input.gd")
const Context = preload("res://scene/script/combat/attack_context.gd")
const Rules = preload("res://scene/script/combat/melee_guard_rules.gd")
signal attack_resolved(target: Node2D, result: int)
signal weapon_changed(weapon: int)
signal guard_changed(value: float, maximum: float)
enum Weapon { GUN, SWORD }
var actor: Node2D
var _guard = Guard.new()
var _input = LocalInput.new()
var _weapons: Dictionary = {}
## Network-bound actors receive guard state and combat commands from the host
## bridge. This flag is never set by the offline adapter.
var network_authority: bool = false
var current_weapon: int = Weapon.GUN
var aim_direction: Vector2 = Vector2.RIGHT
@export var combat_rules: Resource = Rules.new()
var _combat_config: Dictionary = {}
var max_guard: float:
	get: return _guard.maximum
	set(value): _guard.maximum = value
var block_cost: float:
	get: return _guard.block_cost
	set(value): _guard.block_cost = value
var guard_duration: float:
	get: return _guard.duration
	set(value): _guard.duration = value
var guard_recovery_duration: float:
	get: return _guard.recovery_duration
	set(value): _guard.recovery_duration = value
var guard_angle: float:
	get: return _guard.angle
	set(value): _guard.angle = value
var guard_value: float:
	get: return _guard.value
	set(value): _guard.value = clampf(value, 0.0, max_guard)
var is_guarding: bool:
	get: return _guard.is_guarding

## 对象创建时初始化默认数据，不依赖已经挂入场景树的节点。
func _init() -> void:
	_guard.name = "GuardComponent"
	_input.name = "LocalCombatInput"
	add_child(_guard)
	add_child(_input)

## 绑定武器所属角色，登记枪和剑并连接格挡状态。
func configure(owner_actor: Node2D) -> void:
	actor = owner_actor
	_combat_config = _rules().to_authority_config()
	_guard.configure(actor, _combat_config.guard)
	_input.configure(actor, self)
	if not _guard.changed.is_connected(_on_guard_changed):
		_guard.changed.connect(_on_guard_changed)
		_guard.guard_changed.connect(_on_guard_state_changed)

## 返回武器控制器内的格挡模块。
func get_guard_component() -> Node:
	return _guard

## Host-only registration seam. MatchAuthority takes a deep value snapshot;
## the Resource itself never crosses the network command interface.
func get_authority_combat_config() -> Dictionary:
	if _combat_config.is_empty():
		_combat_config = _rules().to_authority_config()
	return _combat_config.duplicate(true)

## 读取共享剑与格挡规则资源，供离线与联网数值一致使用。
func _rules() -> Resource:
	if combat_rules == null or not combat_rules.has_method("to_authority_config"):
		combat_rules = Rules.new()
	return combat_rules

## 按槽位登记武器节点，并让控制器统一管理其启用状态。
func register_weapon(id: int, weapon: Node2D) -> void:
	assert(is_instance_valid(actor), "Configure the weapon owner before registration")
	assert(weapon.has_method("attack") and weapon.has_method("set_active"), "Weapon must implement WeaponBase")
	if _weapons.has(id) and is_instance_valid(_weapons[id]):
		var previous = _weapons[id]
		previous.set_active(false)
		if previous.attack_resolved.is_connected(_on_attack_resolved): previous.attack_resolved.disconnect(_on_attack_resolved)
	_weapons[id] = weapon
	if id == Weapon.SWORD and weapon.has_method("apply_combat_rules"):
		weapon.apply_combat_rules(_combat_config.get("sword", {}))
	if id == Weapon.GUN and weapon.has_method("apply_combat_rules"):
		weapon.apply_combat_rules(_combat_config.get("shotgun", {}))
	weapon.configure(actor, self)
	if not weapon.attack_resolved.is_connected(_on_attack_resolved): weapon.attack_resolved.connect(_on_attack_resolved)
	weapon.aim(aim_direction)
	refresh_equipped_weapon()

## 返回当前已装备武器节点；空槽时返回空值。
func _current() -> Node2D:
	var weapon = _weapons.get(current_weapon)
	return weapon if is_instance_valid(weapon) and not weapon.is_queued_for_deletion() else null

## 仅当当前武器支持防守时允许格挡，防止枪械受到剑规则影响。
func current_supports_guard() -> bool:
	var weapon := _current()
	return is_instance_valid(weapon) and weapon.supports_guard

## 读取当前武器的瞄准起点，供输入与效果计算方向。
func get_aim_origin() -> Vector2:
	var weapon := _current()
	return weapon.global_position if is_instance_valid(weapon) else actor.global_position

## 按照目标方向更新武器朝向与表现。
func aim(direction: Vector2) -> void:
	if direction.is_zero_approx() or not direction.is_finite(): return
	aim_direction = direction.normalized()
	for weapon in _weapons.values():
		if is_instance_valid(weapon): weapon.aim(aim_direction)
	_guard.direction = aim_direction
	_update_guard_visual()

## 发起当前武器的一次攻击；返回是否真正开始。
func attack(direction: Vector2) -> bool:
	var weapon := _current()
	if not is_instance_valid(actor) or actor.get("is_dead") == true or not is_instance_valid(weapon): return false
	set_guarding(false)
	aim(direction)
	return weapon.attack(aim_direction)

## 按槽位切换武器，停用旧武器并刷新新的持握与格挡状态。
func equip_weapon(id: int) -> void:
	if not _weapons.has(id) or not is_instance_valid(_weapons[id]): return
	set_guarding(false)
	for weapon in _weapons.values():
		if is_instance_valid(weapon): weapon.cancel_attack()
	current_weapon = id
	refresh_equipped_weapon()
	weapon_changed.emit(current_weapon)

## 根据滚轮方向在已登记武器间循环选择。
func cycle_weapon(step: int) -> void:
	for id in _weapons.keys():
		var weapon = _weapons[id]
		if not is_instance_valid(weapon) or weapon.is_queued_for_deletion(): _weapons.erase(id)
	var ids: Array = _weapons.keys()
	ids.sort()
	if ids.is_empty(): return
	var index := ids.find(current_weapon)
	if index < 0: index = -1 if step >= 0 else 0
	equip_weapon(ids[posmod(index + step, ids.size())])

## 重新应用当前槽位的显隐及持握状态。
func refresh_equipped_weapon() -> void:
	var alive: bool = is_instance_valid(actor) and actor.get("is_dead") != true
	for id in _weapons:
		if is_instance_valid(_weapons[id]): _weapons[id].set_active(alive and id == current_weapon)
	_update_guard_visual()

## 把防守意图只交给支持格挡的当前武器，并同步姿态。
func set_guarding(enabled: bool, direction: Vector2 = Vector2.ZERO) -> void:
	if not direction.is_zero_approx(): aim(direction)
	var weapon := _current()
	var allowed: bool = current_supports_guard() and not weapon.is_busy()
	_guard.request_guard(enabled and allowed, aim_direction)
	_update_guard_visual()

## 验证防守状态、方向与可格挡类型；成功时消耗规定蓝条。
func try_block(attack_origin: Vector2, attack_kind: StringName = &"melee") -> bool:
	return _guard.try_block(Context.new(1.0, attack_origin, null, true, attack_kind))

## 按时间推进蓝条恢复或消耗，遵守耗尽后必须回满的锁定。
func recover_guard(delta: float) -> void:
	# Compatibility entry point; only the adapter polls local Input. Network
	# actors take guard timing from the authoritative checkpoint instead.
	if network_authority:
		return
	if _input.enabled(): _guard.hold_requested = _input.is_guard_requested()
	_guard.tick(delta)

## 格挡条变化时将当前值与上限转发给 HUD。
func _on_guard_changed(value: float, maximum: float) -> void:
	guard_changed.emit(value, maximum)

## 格挡状态变化时刷新剑的防守姿态。
func _on_guard_state_changed(_enabled: bool) -> void:
	_update_guard_visual()

## 把武器命中结果原样转发给外层监听者，不在此处再次结算伤害。
func _on_attack_resolved(target: Node2D, result: int) -> void:
	attack_resolved.emit(target, result)

## 按格挡状态和朝向刷新剑的竖直防守姿态。
func _update_guard_visual() -> void:
	for id in _weapons:
		var weapon = _weapons[id]
		if is_instance_valid(weapon) and weapon.has_method("set_guard_visual"):
			weapon.set_guard_visual(id == current_weapon and is_guarding, aim_direction)

## 当前控制器不直接读取输入；由本地输入模块转发意图。
func _unhandled_input(event: InputEvent) -> void:
	if _input.handle_event(event): get_viewport().set_input_as_handled()

## 每个渲染帧推进输入或视觉状态；不承担权威伤害结算。
func _process(delta: float) -> void:
	_input.tick(delta)

## 死亡或禁用时中断攻击与防守，避免残留输入继续生效。
func suspend() -> void:
	set_guarding(false)
	for weapon in _weapons.values():
		if is_instance_valid(weapon): weapon.cancel_attack()
	refresh_equipped_weapon()

## 复活时恢复武器与格挡的初始状态。
func reset_after_respawn() -> void:
	_guard.reset_state()
	for weapon in _weapons.values():
		if is_instance_valid(weapon): weapon.reset_state()
	refresh_equipped_weapon()

## Called only when MatchNetworkBridge binds this actor to an authoritative
## match. Local guard/attack sampling is suspended; authority checkpoints drive
## the guard component instead.
func set_network_authority(enabled: bool) -> void:
	network_authority = enabled
	# Input sampling stays active in both modes: offline it drives the local
	# controller, network it submits intents through the bridge.
	_input.set_process(true)
	if enabled:
		_guard.request_guard(false)
		for weapon in _weapons.values():
			if is_instance_valid(weapon): weapon.cancel_attack()
	refresh_equipped_weapon()

## 把本地输入连接到网络桥；返回绑定是否成功。
func bind_network_intents(bridge: Node, player_id: StringName) -> bool:
	return _input.bind_network_intents(bridge, player_id)

## 解除网络意图绑定，防止旧会话继续发送命令。
func clear_network_intents() -> void:
	_input.clear_network_intents()

## 按权威格挡状态更新本地蓝条与防守表现。
func apply_authoritative_guard(state: Dictionary) -> void:
	if not network_authority:
		return
	_guard.apply_authority_state(state)
	_update_guard_visual()
