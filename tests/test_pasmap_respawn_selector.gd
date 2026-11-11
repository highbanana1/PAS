extends SceneTree

const Authority = preload("res://scene/script/network/match_authority.gd")
const Actor = preload("res://tests/fixtures/network_match_actor.gd")

var _called := 0

func _initialize() -> void:
	_run.call_deferred()

func _choose(_id: StringName, _fallback: Vector2) -> Vector2:
	_called += 1
	return Vector2(240, 40)

func _run() -> void:
	var actor: CharacterBody2D = Actor.new()
	actor.respawn_delay = 0.05
	root.add_child(actor)
	var authority = Authority.new()
	authority.set_respawn_selector(_choose)
	authority.register_player(&"player", actor)
	actor.force_dead()
	for tick in range(5): authority.step()
	var ok: bool = _called == 1 and not actor.is_dead \
		and actor.global_position == Vector2(240, 40) \
		and actor.spawn_position == Vector2(240, 40)
	actor.free()
	print("PASMAP_RESPAWN_SELECTOR: ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)
