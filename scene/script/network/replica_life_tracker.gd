class_name ReplicaLifeTracker
extends RefCounted

## 客户端生命代际状态机。只决定是否播放死亡/复活，不执行掉落或伤害。
var _initialized: bool = false
var _life_id: int = 0
var _dead: bool = false
var _death_plays: int = 0
var _respawn_plays: int = 0

## 返回 rejected、none、death 或 respawn；旧 life_id 不得回退角色表现。
func observe(state: Dictionary) -> StringName:
	if state.is_empty(): return &"rejected"
	var life := int(state.get("life_id", _life_id))
	if _initialized and life < _life_id: return &"rejected"
	var dead := bool(state.get("dead", _dead))
	var transition: StringName = &"none"
	if not _initialized:
		_initialized = true
		if dead: transition = &"death"
	elif life > _life_id or dead != _dead:
		transition = &"death" if dead else &"respawn"
	_life_id = life
	_dead = dead
	if transition == &"death": _death_plays += 1
	if transition == &"respawn": _respawn_plays += 1
	return transition

func get_counts() -> Dictionary:
	return {"death": _death_plays, "respawn": _respawn_plays}

## 解除会话绑定时清掉旧比赛代际及仅供测试的播放次数。
func reset() -> void:
	_initialized = false
	_life_id = 0
	_dead = false
	_death_plays = 0
	_respawn_plays = 0
