extends RefCounted
## Local range only. It never consumes a room id or a network slot.
const FOLDER := "range"
const BOUNDS := Rect2(-320, -240, 640, 2080)
const MASK := 1 << 12
const START := Vector3(0, .005, 0)
const DISTANCES := [1, 3, 5, 10, 20, 40]
const SHIELDS := [0, 25, 50]
const DEFAULT_DISTANCE := 10
const SPEED := 2.4
const SWEEP := 2.65
const TORSO := 1.12

static func position(metres: int, elapsed: float, moving: bool) -> Vector3:
	# Bounded triangular motion. Starting the rail always centres the board.
	var x := pingpong(elapsed * SPEED + SWEEP, 2 * SWEEP) - SWEEP if moving else 0.0
	return Vector3(x, 0, -metres)

static func pitch(metres: int, eye_height: float) -> float:
	return atan2(TORSO - eye_height, metres)
