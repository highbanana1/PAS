extends SceneTree

const Authority = preload("res://scene/script/network/match_authority.gd")
const Actor = preload("res://tests/fixtures/network_combat_actor.gd")
const EnemyScene = preload("res://scene/enemy.tscn")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var attacker: CharacterBody2D = Actor.new()
	root.add_child(attacker)
	attacker.global_position = Vector2.ZERO
	var enemy: Enemy = EnemyScene.instantiate() as Enemy
	enemy.scale = Vector2(0.03, 0.03)
	enemy.speed = 0.0
	root.add_child(enemy)
	enemy.global_position = Vector2(25, 0)
	var authority = Authority.new()
	var ok := authority.register_player(&"attacker", attacker)
	authority.set_enemy_provider(func() -> Dictionary:
		return {&"enemy:test": {"actor": enemy, "life_id": 1,
			"dead": false, "guard": null}})
	ok = ok and authority.submit_command(&"attacker", {
		"type": "sword", "direction": Vector2.RIGHT, "action_id": 1})
	for i in range(25): authority.step()
	ok = ok and (enemy.health <= 0 or enemy.is_queued_for_deletion())
	print("MAP_ENEMY_COMBAT: ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)
