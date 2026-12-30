extends RefCounted
## Gameplay hearing policy. The dedicated server has no dependency on WAV files.
const KINDS := [&"rifle", &"shotgun", &"smg", &"precision", &"pistol", &"heavy",
	&"blade", &"pistol", &"rifle", &"shotgun", &"precision", &"suppressed",
	&"pistol", &"crossbow", &"launcher"]
const METRES := [62.0, 68.0, 48.0, 90.0, 41.0, 82.0, 6.0, 54.0, 60.0, 72.0,
	76.0, 18.0, 46.0, 16.0, 66.0]

static func kind(weapon: int, event := &"shot") -> StringName:
	match event:
		&"shot":
			if weapon >= 1 and weapon <= KINDS.size():
				return KINDS[weapon - 1]
		&"flight":
			if weapon in [14, 15]:
				return &"flight"
		&"impact":
			if weapon == 15:
				return &"explosion"
			if weapon in [7, 14]:
				return &"impact"
	return &""

static func radius(weapon: int, event := &"shot") -> float:
	match event:
		&"shot":
			if weapon >= 1 and weapon <= METRES.size():
				return METRES[weapon - 1]
		&"flight":
			if weapon in [14, 15]:
				return 9.0 if weapon == 14 else 26.0
		&"impact":
			match weapon:
				7: return 8.0
				14: return 14.0
				15: return 98.0
	return 0.0
