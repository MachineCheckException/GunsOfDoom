extends "res://tests/charge_five.gd"
## Four seats use two complete pairs, without the staggered central slot.
func _initialize() -> void:
	super._initialize()
	size = 4

func _rules_for(id: int) -> Dictionary:
	var r := super._rules_for(id)
	r.size = 4
	return r
