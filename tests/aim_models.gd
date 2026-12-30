extends SceneTree
## Verify the projected sight picture in a headless client, including the
## actual GLB triangles and the muzzle jets at peak recoil.
const Hands = preload("res://logic/view_weapon.gd")
const Ballistics = preload("res://logic/ballistics.gd")
const Runner = preload("res://logic/runner.gd")
const PINS := [Vector3(0, 0.081, -0.419), Vector3(0, 0.0745, -0.545),
	Vector3(0, 0.076, -0.361), Vector3(0, 0.099, 0.039), Vector3(0, 0.059, -0.146),
	Vector3(0, 0.0925, -0.627)] + Hands.Extra.PINS
var camera := Camera3D.new()
var hands := Hands.new()
var player := {"weapon": 1, "swap": 0.0, "bob": 1.3, "gait": 1.0, "sway": -10.0,
	"velocity": Vector3(3, 7, -1), "cooldown": 0, "recoil": 0.0, "muzzle": 0.0}
var failed := false

func _initialize() -> void:
	_drive.call_deferred()

func _check(ok: bool, why: String) -> void:
	if not ok:
		if not failed:
			printerr("FAIL aim model ", player.weapon, " at ", player.get("aim_blend"), " ", why)
		failed = true

func _pose(aim: float) -> void:
	player.aim_blend = aim
	hands.pose(player, 0.0, 1)

func _clearance(focal: float) -> float:
	# Measure the clear radius around the HUD dot in a 270 px high view.
	var nearest := 12.0
	for item: MeshInstance3D in hands.find_children("*", "MeshInstance3D", true, false):
		if not item.mesh or not item.is_visible_in_tree():
			continue
		var faces := camera.global_transform.affine_inverse() * item.global_transform * item.mesh.get_faces()
		for i in range(0, faces.size(), 3):
			var a := faces[i]
			var b := faces[i + 1]
			var c := faces[i + 2]
			if minf(a.z, minf(b.z, c.z)) >= 0.0:
				continue
			var u := Vector2(a.x, a.y) * focal / maxf(-a.z, 0.001)
			var v := Vector2(b.x, b.y) * focal / maxf(-b.z, 0.001)
			var w := Vector2(c.x, c.y) * focal / maxf(-c.z, 0.001)
			if u.max(v).max(w).y < -nearest or u.min(v).min(w).y > nearest:
				continue
			if Geometry2D.point_is_inside_triangle(Vector2.ZERO, u, v, w):
				return 0.0
			nearest = minf(nearest, Geometry2D.get_closest_point_to_segment(Vector2.ZERO, u, v).length())
			nearest = minf(nearest, Geometry2D.get_closest_point_to_segment(Vector2.ZERO, v, w).length())
			nearest = minf(nearest, Geometry2D.get_closest_point_to_segment(Vector2.ZERO, w, u).length())
	return nearest

func _cycle(id: int) -> void:
	player.weapon = id
	_pose(0.0)
	var hip := hands.transform
	if not Hands.Motion.has_sights(id):
		_pose(1.0)
		_check(hands.transform.is_equal_approx(hip), "no sights")
		_check(hands._rig.visible, "visible without sights")
		_pose(0.0)
		return
	var last := hip.origin
	for tick in range(1, 21):
		_pose(tick / 20.0)
		var here := hands.position
		_check(here.is_finite() and here.x <= last.x + 0.0001 and here.distance_to(last) < 0.04, "motion")
		last = here
	var pin: Vector3 = hands.transform * PINS[id - 1]
	var focal: float = 135.0 * Ballistics.ZOOM[id - 1] / Runner.HIP_TAN
	var height := pin.y * focal / -pin.z
	_check(is_zero_approx(pin.x) and is_zero_approx(hands.rotation.z), "centred sights under movement")
	if id == 4:
		_pose(smoothstep(0.0, 1.0, 12.0 / Ballistics.AIM_TICKS[id - 1]))
		var eyepiece: Vector3 = hands.transform * PINS[id - 1]
		_check(absf(height) < 0.01 and eyepiece.is_equal_approx(pin), "centred eyepiece")
		_pose(0.799)
		_check(hands._support.is_visible_in_tree(), "scope cut too early")
		_pose(0.80)
		_check(not hands._support.is_visible_in_tree(), "scope cut too late")
	else:
		_check(height < -3.0 and height > -9.0, "front post below dot")
		_check(hands._support.is_visible_in_tree() and hands._weapons[id - 1].is_visible_in_tree(), "held")
	var idle := _clearance(focal)
	player.recoil = Ballistics.recoil_strength(id)
	player.muzzle = 1.0
	_pose(1.0)
	var firing := _clearance(focal)
	if id == Ballistics.PISTOL:
		hands.pose(player, 0.029, 1)
		_check(hands._bolt.position.z > 0.050, "slide did not open")
		firing = minf(firing, _clearance(focal))
	_check(minf(idle, firing) > 2.5, "reticle blocked")
	var emitter: Vector3 = Hands.MUZZLES[id - 1]
	if id == Hands.Motion.DOUBLE:
		emitter.x = hands._motion.side * 0.024
	_check(hands.to_local(hands.muzzle_position()).is_equal_approx(emitter), "tracer origin")
	if id == 4:
		for part in hands.find_children("*", "MeshInstance3D", true, false):
			_check(not part.is_visible_in_tree(), "mesh leaking through scope")
	else:
		print(Ballistics.weapon_name(id), " clear radius at rest / firing (px) ",
			snappedf(idle, 0.01), " / ", snappedf(firing, 0.01))
	player.muzzle = 0.0
	player.recoil = 0.0
	_pose(0.5)
	var halfway := hands.transform
	_pose(0.7)
	_pose(0.5)
	_check(hands.transform.is_equal_approx(halfway), "reversing aim")
	_pose(0.0)
	_check(hands.transform.is_equal_approx(hip) and hands._support.is_visible_in_tree(), "hip restored")

func _hood(id: int) -> void:
	# Check both transitions so the dot never lands on a rail for a frame.
	player.weapon = id
	for duration in [Ballistics.AIM_TICKS[id - 1], Runner.LOWER_TICKS]:
		for i in range(1, duration):
			var t := smoothstep(0.0, 1.0, float(i) / duration)
			var focal := 135.0 * lerpf(1.0, Ballistics.ZOOM[id - 1], t) / Runner.HIP_TAN
			for shot in [0.0, 1.0]:
				player.recoil = Ballistics.recoil_strength(id) * shot
				player.muzzle = shot
				player.sway = lerpf(-10.0, 10.0, shot)
				player.velocity.y = lerpf(8.0, -8.0, shot)
				player.gait = 1.0 - shot
				_pose(t)
				_check(_clearance(focal) > 2.5, "hood crosses dot")

func _scope_switch() -> void:
	# Ejected cases are top-level to decouple their motion from the camera.
	# They still have to disappear with the rest of the rig.
	player.velocity = Vector3.ZERO
	player.weapon = 2
	player.muzzle = 0.0
	_pose(0.0)
	player.muzzle = 1.0
	_pose(0.0)
	player.muzzle = 0.0
	hands.pose(player, 0.211, 1)
	_check(hands._cases[0].is_visible_in_tree(), "shotgun ejection")
	player.weapon = 4
	player.aim_blend = 1.0
	hands.pose(player, 0.225, 1)
	_check(not hands._cases[0].is_visible_in_tree(), "case through scope")
	player.weapon = 1
	_pose(0.0)
	_check(hands._weapons[0].is_visible_in_tree(), "switch from scope")
	hands.hide()
	player.weapon = 4
	_pose(1.0)
	_pose(0.0)
	_check(not hands.visible, "scope exit must not unhide a dead player")

func _drive() -> void:
	root.add_child(camera)
	camera.transform = Transform3D(Basis.from_euler(Vector3(0.18, 1.05, 0)), Vector3(18, 4, -7))
	camera.add_child(hands)
	hands.pose(player, 0.0, 1)
	_check(hands.position.x > 0.15, "legacy runner")
	for id in range(1, Ballistics.WEAPON_COUNT + 1):
		_cycle(id)
	_hood(3)
	_hood(Ballistics.RIVET)
	if Ballistics.valid_weapon(Hands.Motion.FANG):
		_hood(Hands.Motion.FANG)
	_scope_switch()
	if not failed:
		print("PASS: ", Ballistics.WEAPON_COUNT, " sight paths, clear reticle, scoped visibility, tracer origin and aim reversal")
	quit(1 if failed else 0)
