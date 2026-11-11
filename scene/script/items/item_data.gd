## 道具数据基类：定义容量、剩余量和一次/持续使用接口。

extends RefCounted
## Common consumable contract. Inventory does not branch on item kind.
var kind: StringName = &"item"
var capacity: float = 1.0
var remaining: float = 1.0
## Stable network identity/version. Offline items leave these at zero.
var item_id: int = 0
var revision: int = 0
var holder: WeakRef
var icon: Texture2D
var icon_region: Rect2
## 检查满值条件并返回布尔值，不执行对应动作。
func is_full() -> bool:
	return is_equal_approx(remaining, capacity)
## 从道具剩余量扣除指定值，返回实际消耗量。
func consume(amount: float) -> float:
	if not is_finite(amount) or amount <= 0.0: return 0.0
	var used := minf(amount, remaining); remaining = maxf(remaining - used, 0.0); return used
## 基类默认不支持长按持续使用，子类可覆写。
func supports_continuous_use() -> bool: return false
## 基类一次性使用接口默认失败，交由具体道具实现。
func use_once(_actor: Node2D) -> bool: return false
## 基类持续治疗接口默认不恢复生命。
func heal_continuously(_actor: Node2D, _amount: float) -> float: return 0.0
