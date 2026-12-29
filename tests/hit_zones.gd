extends SceneTree
## Verify the first contact itself. The server compares its distance with
## map cover, other players and the weapon's effective range.
const Zones = preload("res://logic/hit_zones.gd")
const Runner = preload("res://logic/runner.gd")
const STAND := Vector4(0, 0, 0, Runner.STANDING)
const DUCK := Vector4(0, 0, 0, Runner.CROUCHED)
var checks := 0
var failures := 0

func _check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		printerr("FAIL hit zones ", label)

func _ray(origin: Vector3, direction: Vector3, box: Vector4, expected: float, zone: int) -> void:
	var hit := Zones.intersect(origin, direction.normalized(), box)
	_check(absf(hit.x - expected) < 0.00005 and hit.y == zone,
			"from %s along %s got %s expected %s" % [origin, direction, hit, Vector2(expected, zone)])

func _initialize() -> void:
	_check(Zones.BODY_RADIUS == Runner.RADIUS, "torso and movement radius diverged")
	for box: Vector4 in [STAND, DUCK]:
		var h := box.w
		var center := h - Zones.HEAD_RADIUS
		var eye := Runner.EYE if box == STAND else Runner.LOW_EYE
		var leg := 0.26 if box == STAND else 0.30
		var waist := 0.78 if box == STAND else 0.32
		_ray(Vector3(0, center, 3), Vector3.FORWARD, box, 2.82, Zones.HEAD)
		_ray(Vector3(0, h * 0.61, 3), Vector3.FORWARD, box, 3 - Runner.RADIUS, Zones.BODY)
		_ray(Vector3(0, h - 0.32, 3), Vector3.FORWARD, box, 3 - Runner.RADIUS, Zones.BODY)
		_ray(Vector3(0, waist, 3), Vector3.FORWARD, box, 3 - Runner.RADIUS, Zones.BODY)
		_ray(Vector3(0, 0.17, 3), Vector3.FORWARD, box, 3 - leg, Zones.LEGS)
		_ray(Vector3(0, 3, 0), Vector3.DOWN, box, 3 - h, Zones.HEAD)
		_ray(Vector3(0, -1, 0), Vector3.UP, box, 1, Zones.LEGS)
		_ray(Vector3(0.26, 3, 0), Vector3.DOWN, box, 3 - h + 0.32, Zones.BODY)
		_ray(Vector3(0, eye, 0), Vector3.RIGHT, box, 0, Zones.HEAD)
		_ray(Vector3(0.05, 0.1, 0), Vector3.UP, box, 0, Zones.LEGS)
		_ray(Vector3(0, h * 0.61, 0), Vector3.DOWN, box, 0, Zones.BODY)
		_check(Zones.intersect(Vector3(0, eye, 5), Vector3.FORWARD, box).y == Zones.HEAD, "eye")
		_check(Zones.intersect(Vector3(0, h - 0.17, 5), Vector3.FORWARD, box).y == Zones.HEAD, "visor")
		for p: Vector3 in [Vector3(0.20, eye, 3), Vector3(0.15, h - 0.01, 3),
				Vector3(0.34, 0.1, 3), Vector3(0, h + 0.01, 3), Vector3(0, -0.01, 3),
				Vector3(0, center, -3), Vector3(0, h * 0.61, -3)]:
			_check(Zones.intersect(p, Vector3.FORWARD, box).x == -1, "false hit from %s" % p)
		for offset in [-0.181, -0.179, 0.179, 0.181]:
			var distant := Zones.intersect(Vector3(offset, center, 179), Vector3.FORWARD, box)
			_check((distant.x > 0) == (absf(offset) < 0.18), "grazing helmet at map distance")
	var slope := Vector3(0, -1, -1)
	_ray(Vector3(0, 2, 0.4), slope, STAND, sqrt(2) * 0.4 - 0.18, Zones.HEAD)
	_ray(Vector3(0.25, 2, 0.5), slope, STAND, sqrt(2) * 0.54, Zones.BODY)
	_ray(Vector3(0.32, 0, -0.8), -slope, STAND, sqrt(2) * 0.78, Zones.BODY)
	_ray(Vector3(-15, -1.6, 32), Vector3.RIGHT, Vector4(-3, -3.2, 32, Runner.STANDING),
			12 - 0.18, Zones.HEAD)
	var behind_cover := Zones.intersect(Vector3(0, 1.60, 3), Vector3.FORWARD, STAND)
	_check(3 - Runner.RADIUS < 2.74 and behind_cover.x > 2.74, "wall before helmet")
	_check(Zones.intersect(Vector3(0, 1.60, 3), Vector3.FORWARD, DUCK).x < 0, "shot above duck")
	_check(Zones.intersect(Vector3.ZERO, Vector3.ZERO, STAND).x < 0, "stationary ray")
	_check(Zones.intersect(Vector3.ZERO, Vector3.DOWN, Vector4.ZERO).x < 0, "absent pose")
	_check(Zones.intersect(Vector3.ZERO, Vector3(NAN, 0, 0), STAND).x < 0, "invalid ray")
	if not failures:
		print("PASS hit zones: ", checks, " stance, shoulder, grazing, vertical and cover checks")
	quit(1 if failures else 0)
