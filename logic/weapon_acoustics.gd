extends RefCounted
## Gameplay hearing policy. The dedicated server has no dependency on WAV files.
const Items = preload("res://logic/item_catalog.gd")
static var KINDS := Items.column("sound")
static var METRES := Items.column("radius")

static func kind(weapon: int, event := &"shot") -> StringName:
	match event:
		&"shot":
			if weapon >= 1 and weapon <= KINDS.size():
				return KINDS[weapon - 1]
		&"flight":
			if weapon in [Items.BOLT.id, Items.HAMMER.id]:
				return &"flight"
		&"impact":
			if weapon == Items.HAMMER.id:
				return &"explosion"
			if weapon in [Items.BLADE.id, Items.BOLT.id]:
				return &"impact"
	return &""

static func radius(weapon: int, event := &"shot") -> float:
	if weapon < 1 or weapon > METRES.size():
		return 0.0
	match event:
		&"shot": return METRES[weapon - 1]
		&"flight": return Items.WEAPONS[weapon - 1].get("flight_radius", 0.0)
		&"impact": return Items.WEAPONS[weapon - 1].get("impact_radius", 0.0)
	return 0.0
