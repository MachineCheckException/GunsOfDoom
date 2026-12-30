extends RefCounted
## A short-lived world-space instruction. Never keep a reference to a player
## here. Only direct sight can turn a reported location into a fire target.
const ROLES := [&"move", &"hold", &"escort", &"carry", &"use", &"flank", &"attack", &"mark"]
const MARK := 35
var point := Vector3.INF
var watch := Vector3.INF
var role := &""
var priority := -1
var time := 0.0
var radius := 0.0
var alert := Vector3.INF
var reach := 0.0
var remaining := 0.0
var escape := Vector2.ZERO
var retry := 0.0

func set_goal(at: Vector3, weight: int, ttl: float, job: StringName, facing: Vector3) -> bool:
	if not at.is_finite() or (facing != Vector3.INF and not facing.is_finite()):
		return false
	if not is_finite(ttl) or ttl <= 0.0 or weight < 0 or weight < priority or job not in ROLES:
		return false
	point = at
	watch = facing
	priority = weight
	time = ttl
	role = job
	# Leave working room for the flag bearer and room to spread around a
	# marker. A pickup or switch requires a much closer approach.
	match role:
		&"escort": radius = 1.85
		&"mark": radius = 1.2
		&"use", &"carry": radius = 0.44
		_: radius = 0.60
	return true

func arrived(feet: Vector3) -> bool:
	if time <= 0.0:
		return false
	var diff := feet - point
	return absf(diff.y) < 0.72 and diff.x * diff.x + diff.z * diff.z <= radius * radius

func clear() -> void:
	point = Vector3.INF
	watch = Vector3.INF
	priority = -1
	role = &""
	time = 0.0

func reset() -> void:
	clear()
	stop_avoidance()

func stop_avoidance() -> void:
	remaining = 0.0
	alert = Vector3.INF
	escape = Vector2.ZERO
	retry = 0.0

func advance(delta: float) -> void:
	if time > 0.0:
		time -= delta
		if time <= 0.0:
			clear()
	if remaining > 0.0:
		remaining -= delta
		retry -= delta
		if remaining <= 0.0:
			stop_avoidance()

func avoid(feet: Vector3, at: Vector3, radius_m: float, ttl: float) -> bool:
	if not at.is_finite() or not is_finite(radius_m) or not is_finite(ttl) or radius_m <= 0.0 or ttl <= 0.0:
		return false
	# Resolve overlapping reports by depth inside the threatened area.
	var depth := radius_m - feet.distance_to(at)
	if remaining > 0.0 and at != alert and reach - feet.distance_to(alert) > depth:
		return false
	if at != alert or reach != radius_m:
		escape = Vector2.ZERO
		retry = 0.0
	alert = at
	reach = radius_m
	remaining = ttl
	return true
