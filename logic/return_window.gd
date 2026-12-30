extends RefCounted
## Retry only a known room. Count down in monotonic time even if Android
## paused the game or if a frame was delayed during network changes.
const WINDOW := 20000
var packet := PackedByteArray()
var deadline := 0
var next_try := 0
var shown := 0
var attempts := 0

func active() -> bool:
	return deadline > 0

func start(proof: PackedByteArray, now: int) -> void:
	if not active():
		deadline = now + WINDOW
		next_try = now
		shown = 0
		attempts = 0
	if not proof.is_empty():
		packet = proof

func remaining(now: int) -> int:
	return maxi(0, ceili((deadline - now) / 1000.0))

func due(now: int) -> bool:
	if not active() or now < next_try or now >= deadline:
		return false
	attempts += 1
	next_try = now + mini(2000, attempts * 500)
	return true

func clear() -> void:
	deadline = 0
	packet = PackedByteArray()
	shown = 0
	attempts = 0
