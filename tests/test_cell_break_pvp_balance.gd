extends SceneTree

const Context = preload("res://scene/script/combat/attack_context.gd")
const Receiver = preload("res://scene/script/combat/combat_receiver.gd")
var failures: Array[String] = []

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok: failures.append(label)

func run() -> void:
	var player = load("res://scene/maincharac.tscn").instantiate()
	player.is_locally_controlled = false
	root.add_child(player)
	player.set_physics_process(false)
	var attacker := Node2D.new()
	attacker.add_to_group("player")
	root.add_child(attacker)
	var rules: Dictionary = player.get_authority_combat_config()
	check(player.health_per_cell == 30.0 and player.cell_break_invincibility_time == 2.0,
		"Player Inspector exposes thirty HP per cell and two seconds of protection")
	check(int(rules.shotgun.pellet_count) == 5 and int(rules.shotgun.pellet_damage) == 2
		and float(rules.damage.pvp_multiplier) == 3.0 and float(rules.damage.sword_pvp_multiplier) == 2.0,
		"Host snapshot uses the Inspector's integer shotgun and sword balance")
	for pellet in range(5):
		Receiver.deliver(player, Context.new(2.0, player.global_position, attacker, false, &"projectile"))
	check(player.real_hp == 120.0 and player.get_combat_receiver().is_cell_invincible(),
		"Five unblocked PvP pellets remove exactly one complete cell")
	var controller = player.get_weapon_controller()
	controller.equip_weapon(1)
	controller.set_guarding(true, Vector2.RIGHT)
	var guard_before: float = controller.guard_value
	var blocked: int = Receiver.deliver(player, Context.new(2.0,
		player.global_position + Vector2.RIGHT * 60.0, attacker, true, &"projectile"))
	check(blocked == Context.Result.BLOCKED and player.real_hp == 120.0
		and controller.guard_value < guard_before,
		"Guard still spends meter when it blocks a shot during cell protection")
	controller.set_guarding(false)
	check(Receiver.deliver(player, Context.new(5.0, player.global_position, attacker, false, &"sword"))
		== Context.Result.IGNORED and player.real_hp == 120.0,
		"Unblocked weapon hits cannot damage a protected cell")
	player.get_combat_receiver()._physics_process(2.0)
	Receiver.deliver(player, Context.new(5.0, player.global_position, attacker, false, &"sword"))
	check(player.real_hp == 90.0 and player.get_combat_receiver().is_cell_invincible(),
		"One PvP sword hit removes exactly one cell and refreshes protection")
	player.get_combat_receiver().reset_cell_invincibility()
	player.real_hp = 31.0
	player.take_damage(15.0)
	player.take_damage(15.0)
	check(player.real_hp == 30.0 and player.get_combat_receiver().is_cell_invincible(),
		"Contact damage also triggers protection at a cell boundary")
	var enemy = load("res://scene/enemy.tscn").instantiate()
	root.add_child(enemy)
	enemy.set_physics_process(false)
	var result: int = Receiver.deliver(enemy, Context.new(5.0, enemy.global_position, attacker, false, &"sword"))
	check(result == Context.Result.KILLED and enemy.health == 0,
		"One sword hit exactly defeats the current five-HP enemy")
	if is_instance_valid(enemy): enemy.free()
	player.free()
	attacker.free()
	print("RESULT: ", failures.size(), " failures")
	quit(0 if failures.is_empty() else 1)
