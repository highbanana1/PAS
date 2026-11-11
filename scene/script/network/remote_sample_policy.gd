class_name RemoteSamplePolicy
extends RefCounted

## 远端角色的显示规则：辨认不连续状态，并在相邻权威样本之间插值。
const TELEPORT_THRESHOLD: float = 120.0
const TELEPORT: String = "remote_teleport"
const LIFE_STATE: String = "remote_life_state"
const REVISION_REGRESSED: String = "remote_revision_regressed"

## 空字符串表示可连续插值；传送、死亡切换或 revision 回退必须重新起轨迹。
static func discontinuity(last: Dictionary, state: Dictionary, position: Vector2) -> String:
	var last_position: Variant = last.get("position", Vector2.ZERO)
	if last_position is Vector2 and position.distance_to(last_position) > TELEPORT_THRESHOLD:
		return TELEPORT
	if bool(last.get("dead", false)) != bool(state.get("dead", false)):
		return LIFE_STATE
	if state.has("revision") and int(state.get("revision", -1)) < int(last.get("revision", -1)):
		return REVISION_REGRESSED
	return ""

## 在包围显示 tick 的两帧间插值；区间外保持端点，永不外推位置。
static func sample(samples: Array, render_tick: float) -> Dictionary:
	if samples.is_empty(): return {}
	var first: Dictionary = samples[0]
	var last: Dictionary = samples[samples.size() - 1]
	if samples.size() == 1 or render_tick <= float(first.get("tick", 0)):
		var only: Dictionary = first.duplicate(true)
		only["interpolated"] = false
		only["sample_count"] = samples.size()
		return only
	if render_tick >= float(last.get("tick", 0)):
		var newest: Dictionary = last.duplicate(true)
		newest["interpolated"] = false
		newest["sample_count"] = samples.size()
		return newest
	for index in range(samples.size() - 1):
		var a: Dictionary = samples[index]
		var b: Dictionary = samples[index + 1]
		var a_tick := int(a.get("tick", 0))
		var b_tick := int(b.get("tick", 0))
		if render_tick < float(a_tick) or render_tick > float(b_tick): continue
		var span := float(b_tick - a_tick)
		var weight := 0.0 if span <= 0.0 else (render_tick - float(a_tick)) / span
		weight = clampf(weight, 0.0, 1.0)
		var a_position: Variant = a.get("position", Vector2.ZERO)
		var b_position: Variant = b.get("position", Vector2.ZERO)
		var a_velocity: Variant = a.get("velocity", Vector2.ZERO)
		var b_velocity: Variant = b.get("velocity", Vector2.ZERO)
		var sampled: Dictionary = b.duplicate(true)
		sampled["position"] = (a_position as Vector2).lerp(b_position as Vector2, weight)
		sampled["velocity"] = (a_velocity as Vector2).lerp(b_velocity as Vector2, weight)
		sampled["dead"] = bool(a.get("dead", false))
		sampled["interpolated"] = weight > 0.0 and weight < 1.0
		sampled["sample_count"] = samples.size()
		return sampled
	var fallback: Dictionary = last.duplicate(true)
	fallback["interpolated"] = false
	fallback["sample_count"] = samples.size()
	return fallback
