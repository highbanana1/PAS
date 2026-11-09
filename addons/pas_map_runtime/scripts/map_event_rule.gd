@tool
extends Resource
class_name PASMapEventRule

## A visual condition/action rule edited in the Inspector. The host evaluates
## the same ordered rules for every map event; clients display its result.
@export_enum("match_start", "star_pickup") var trigger: String = "star_pickup"
@export_enum("reroll_doors", "activate_variant", "deactivate_variant") var action: String = "reroll_doors"
@export var variant_id: String = ""
@export_range(0, 999, 1) var minimum_stars: int = 0
@export_range(0.0, 1.0, 0.01) var chance: float = 1.0
