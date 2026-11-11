## 通用生命值：负责扣血、恢复、上限及变化信号。

class_name HealthComponent
extends Node

signal changed(current: float, maximum: float)
signal depleted()
var maximum: float = 90.0
var current: float = 90.0
## Zero keeps ordinary health; positive values absorb damage beyond the active cell.
var damage_cell_size: float = 0.0

## 设置初始最大生命，并将当前生命同步到该上限。
func configure(maximum_health: float) -> void:
	assert(is_finite(maximum_health) and maximum_health > 0.0, "Health maximum must be finite and positive")
	maximum = maximum_health
	current = maximum

## 拒绝非有限值或非正上限；改上限后重新钳制当前生命，并发出变化信号。
func set_maximum(value: float) -> void:
	if not is_finite(value) or value <= 0.0: return
	maximum = value
	set_current(current)

## 把生命限制在 0 到上限之间，每次发出 changed；仅从存活转为零血时发出 depleted。
func set_current(value: float) -> void:
	if not is_finite(value): return
	var was_alive := current > 0.0
	current = clampf(value, 0.0, maximum)
	changed.emit(current, maximum)
	if was_alive and current <= 0.0: depleted.emit()

## 扣除生命并发出状态变化，返回本次实际扣除量。
func apply_damage(amount: float) -> float:
	if not is_finite(amount) or amount <= 0.0 or current <= 0.0: return 0.0
	var before := current
	if is_finite(damage_cell_size) and damage_cell_size > 0.0:
		var remaining := fposmod(current, damage_cell_size)
		if is_zero_approx(remaining): remaining = damage_cell_size
		amount = minf(amount, remaining)
	set_current(current - amount)
	return before - current

## 按当前上限恢复生命，返回实际恢复量。
func heal(amount: float) -> float:
	if not is_finite(amount) or amount <= 0.0 or current <= 0.0: return 0.0
	var before := current
	set_current(current + amount)
	return current - before

## 把当前生命恢复到现有最大值。
func restore_full() -> void:
	set_current(maximum)
