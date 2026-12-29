@tool
extends Marker3D
## Grid-aligned brush. Later brushes override earlier ones in the Plan branch.
## X/Z are the north-west corner, Y is the floor height. A solid brush makes a wall.

@export var footprint := Vector2i.ONE
@export_range(0.1, 8.0, 0.015625) var clearance := 1.75
@export_enum("solid", "steel", "stripe", "stone", "grate", "water") var deck := "solid"
@export_enum("roof", "lamps", "sky") var ceiling := "roof"
@export_enum("wall", "teal", "rib", "box", "pipe", "nine", "core", "door", "lock", "exit", "vent", "cliff") var side := "wall"
@export_range(0, 255) var brightness := 180
@export_enum("None", "Service", "East", "Extraction", "Vault") var gate := 0

func bounds() -> Rect2i:
	return Rect2i(roundi(position.x), roundi(position.z), footprint.x, footprint.y)

func top() -> float:
	return position.y + clearance
