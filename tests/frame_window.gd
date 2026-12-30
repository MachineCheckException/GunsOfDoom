extends RefCounted
## Frame completion intervals from the real render loop, in microseconds.
## Store only the interval, never a frame or a scene, during a long run.
var intervals := PackedInt64Array()
var elapsed := 0
var over16 := 0
var over33 := 0
var over100 := 0

func add(dt: int) -> void:
	intervals.append(dt)
	elapsed += dt
	over16 += int(dt > 16667)
	over33 += int(dt > 33333)
	over100 += int(dt > 100000)

func report() -> Dictionary:
	var n := intervals.size()
	if not n:
		return {}
	var samples := intervals.duplicate()
	samples.sort()
	var longest := []
	for i in mini(5, n):
		longest.append(samples[n-1-i] / 1000.0)
	return {"frames": n, "fps": n * 1000000.0 / maxi(1, elapsed),
		"median_ms": samples[ceili(.5*n)-1] / 1000.0,
		"p95_ms": samples[ceili(.95*n)-1] / 1000.0,
		"longest_ms": longest, "over_16_67": over16, "over_33_33": over33, "over_100": over100}
