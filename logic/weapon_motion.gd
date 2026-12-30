extends RefCounted
## Model-space state shared by the viewmodel and nearby operators. IDs are
## stable asset keys. Ballistics decides which entries a match actually uses.
const Models = preload("res://logic/extra_models.gd")
const BLADE := 7
const JUDGE := 8
const TRIDENT := 9
const DOUBLE := 10
const FANG := 11
const WHISPER := 12
const TWIN := 13
const BOLT := 14
const HAMMER := 15
const HAND_STOP := Vector3(0, -0.062, -0.304)
const PISTOL_GRIP := Vector3(0.009, -0.103, -0.014)
const PISTOL_WRIST := Vector3(0.26, 0.018, 0.07)
# Sampled only for the operator's support arm. The gun and the local glove
# always use the continuous pose, including when a network frame is skipped.
const CONTACTS := {
	JUDGE: [0.18, 0.28, 0.40, 0.58, 0.71, 0.82],
	DOUBLE: [0.215, 0.375, 0.505, 0.62, 0.735, 0.84],
	BOLT: [0.155, 0.325, 0.50, 0.62, 0.79, 0.88],
	HAMMER: [0.225, 0.375, 0.52, 0.62, 0.74, 0.84],
}

var id := 0
var magazine: MeshInstance3D
var bolt: MeshInstance3D
var _right: MeshInstance3D
var _left: MeshInstance3D
var _left_magazine: MeshInstance3D
var _left_bolt: MeshInstance3D
static var _double_pair: Mesh
static var _halves: Array[Mesh] = []
var _retained_shell: MeshInstance3D
var _rounds := -1
var _chamber := 0
var _next := 1
var side := 1
var grip := HAND_STOP
var wrist := Vector3.ZERO
var offset := Vector3.ZERO
var rotation := Vector3.ZERO
var _loading := false

static func pistol_grip(which: int) -> bool:
	return which == BLADE or which == JUDGE

static func has_sights(which: int) -> bool:
	return which != BLADE and which != TWIN

static func flash(which: int) -> float:
	match which:
		BLADE, BOLT: return 0.0
		WHISPER: return 0.28
		_: return 1.0

static func flame_size(which: int) -> float:
	match which:
		JUDGE: return 0.89
		DOUBLE: return 1.14
		WHISPER: return 0.36
		TWIN: return 0.55
		HAMMER: return 1.42
		_: return 1.0

static func swing(age: float) -> float:
	return smoothstep(0.048, 0.170, age) * (1.0 - smoothstep(0.210, 0.505, age))

static func side_for(rounds: int) -> int:
	# Two loaded barrels, or two magazines of twelve. Count before firing.
	return 1 if rounds % 2 == 0 else -1

func mount(which: int, gun: Node3D, reset := true) -> void:
	_loading = false
	if reset or which != id:
		_rounds = -1
		_chamber = 0
		side = 1
		_next = 1
	id = which
	magazine = null
	bolt = null
	_right = null
	_left = null
	_left_magazine = null
	_left_bolt = null
	_retained_shell = null
	if which < Models.FIRST or which == BLADE or not gun:
		return
	if which == TWIN:
		_right = gun.find_child("TwinRightFrame", true, false)
		_left = gun.find_child("TwinLeftFrame", true, false)
		magazine = gun.find_child("TwinRightMagazine", true, false)
		bolt = gun.find_child("TwinRightBolt", true, false)
		_left_magazine = gun.find_child("TwinLeftMagazine", true, false)
		_left_bolt = gun.find_child("TwinLeftBolt", true, false)
	else:
		magazine = gun.find_child("*Magazine", true, false)
		bolt = gun.find_child("*Bolt", true, false)
		if which == DOUBLE:
			_retained_shell = gun.find_child("DoubleRetained", true, false)
	seat()

func seat() -> void:
	_loading = false
	if _retained_shell:
		magazine.mesh = _double_pair
		_retained_shell.hide()
	for part in [magazine, bolt, _right, _left, _left_magazine, _left_bolt]:
		if part:
			part.transform = Transform3D.IDENTITY
			part.visible = true

func supply(rounds: int) -> void:
	if rounds < 0 or rounds == _rounds:
		return
	_rounds = rounds
	_next = side_for(rounds)
	_chamber = (6 - rounds % 6) % 6

func fire(before := -1) -> void:
	if before >= 0:
		supply(before)
	side = _next
	if _rounds > 0:
		supply(_rounds - 1)
	else:
		_next = -side
		_chamber = (_chamber + 1) % 6

func muzzle(before := -1, upcoming := false) -> Vector3:
	var point: Vector3 = Models.MUZZLES[id - Models.FIRST]
	var barrel := side_for(before) if before >= 0 else (_next if upcoming else side)
	if id == DOUBLE:
		point.x = barrel * 0.024
	elif id == TWIN:
		point.x *= barrel
		if _right:
			point = (_right.transform if barrel == 1 else _left.transform) * point
	return point

func hand(right: bool) -> Transform3D:
	var pose := _right.transform if right else _left.transform
	var mirror := Basis.IDENTITY if right else Basis.FLIP_X
	var x := Models.TWIN_SPREAD if right else -Models.TWIN_SPREAD
	return pose * Transform3D(mirror, Vector3(x, 0, 0))

static func _stroke(age: float, peak: float, duration: float) -> float:
	return smoothstep(0.0, peak, age) * (1.0 - smoothstep(peak, duration, age))

func _pistol(right: bool, age: float) -> void:
	var direction := 1 if right else -1
	var kick := _stroke(age, 0.039, 0.145) if side == direction else 0.0
	var action := _stroke(age, 0.025, 0.093) if side == direction else 0.0
	var pivot := Vector3(direction * Models.TWIN_SPREAD, -0.07, 0.020)
	var basis := Basis.from_euler(Vector3(0.099, 0.0, -direction * 0.072) * kick)
	var pose := Transform3D(basis, pivot - basis * pivot + Vector3.BACK * kick * 0.020)
	var frame := _right if right else _left
	var cell := magazine if right else _left_magazine
	var slide := bolt if right else _left_bolt
	frame.transform = pose
	cell.transform = pose
	slide.transform = pose.translated_local(Vector3.BACK * (action * 0.040))

func shoot(age: float) -> void:
	if not bolt:
		return
	if _loading:
		seat()
	var index := id - Models.FIRST
	match id:
		JUDGE:
			var spin := smoothstep(0.012, 0.130, age)
			magazine.rotation.z = (_chamber - 1 + spin) * TAU / 6.0
			var pivot := Vector3(0, -0.010, 0.060)
			var hammer := Basis(Vector3.RIGHT, -0.53 * _stroke(age, 0.036, 0.205))
			bolt.transform = Transform3D(hammer, pivot - hammer * pivot)
		TRIDENT:
			bolt.position.z = 0.060 * _stroke(age, 0.020, 0.065)
		FANG:
			bolt.position.z = 0.077 * _stroke(age, 0.032, 0.133)
		WHISPER:
			bolt.position.z = 0.037 * _stroke(age, 0.023, 0.071)
		TWIN:
			_pistol(true, age)
			_pistol(false, age)
		BOLT, HAMMER:
			magazine.visible = _rounds != 0 and age > 0.070
			if id == BOLT:
				var tension := 1.0 if magazine.visible else 0.012
				bolt.scale.z = tension
				bolt.position.z = -0.349 * (1.0 - tension)
			else:
				bolt.position.z = Models.BOLT_TRAVEL[index] * 0.23 * _stroke(age, 0.038, 0.168)

static func _hold(t: float, start: float, arrive: float, leave: float, end: float) -> float:
	return smoothstep(start, arrive, t) * (1.0 - smoothstep(leave, end, t))

static func _around(anchor: Vector3, angles: Vector3) -> Transform3D:
	var basis := Basis.from_euler(angles)
	return Transform3D(basis, anchor - basis * anchor)

func load_pose(t: float, remote := false) -> void:
	_loading = true
	var lift := _hold(t, 0.0, 0.18, 0.79, 1.0)
	var seat_hit := _hold(t, 0.54, 0.60, 0.61, 0.67)
	match id:
		JUDGE:
			_cylinder(t, lift, seat_hit)
		DOUBLE:
			_break_open(t, lift)
		TWIN:
			offset = Vector3(0.0, 0.076, -0.040) * lift
			rotation = Vector3(0.12, 0.0, 0.0) * lift
			_exchange(true, t, remote)
			_exchange(false, t, remote)
		BOLT:
			_draw_string(t, lift)
		HAMMER:
			_load_tube(t, lift, seat_hit)

func _cylinder(t: float, lift: float, impact: float) -> void:
	var open := _hold(t, 0.095, 0.244, 0.69, 0.81)
	var flip := _hold(t, 0.18, 0.28, 0.30, 0.40)
	var spin := smoothstep(0.30, 0.66, t)
	var angle := lerpf(_chamber * TAU / 6.0, TAU, spin)
	var press := 0.0
	var partial := _rounds > 0 and _rounds < 6
	if partial:
		# With live rounds in the drum, keep the muzzle down. The thumb
		# indexes only the spent chambers, one detent at a time.
		flip = 0.0
		var phase := clampf((t - 0.43) / 0.25, 0, 1) * (6 - _rounds)
		var step := floorf(phase)
		var local := phase - step
		angle = (_chamber - step - smoothstep(0.56, 1.0, local)) * TAU / 6.0
		press = _hold(local, 0, 0.28, 0.38, 0.65)
	var drum := Transform3D(Basis(Vector3.BACK, angle),
			Vector3(-0.094, -0.015, 0.009) * open)
	offset = Vector3(0.052, 0.064, -0.104) * lift + Vector3.UP * 0.03 * flip
	rotation = Vector3(0.020, 0.48, -0.80) * lift + Vector3(0.72, 0, 0.12) * flip
	rotation.x -= 0.085 * impact
	var reach := _hold(t, 0.03, 0.18, 0.79, 0.94)
	var fetch := _hold(t, 0.225, 0.315, 0.335, 0.43) if partial else _hold(t, 0.285, 0.40, 0.415, 0.58)
	# Keep the support glove below the reticle as it reaches for fresh rounds.
	offset += Vector3(0.10, -0.035, -0.014) * fetch
	var palm := drum.origin + Vector3(-0.023, -0.012, -0.026)
	palm += Vector3(-0.12, -0.159, 0.121) * fetch
	palm.z -= 0.019 * press
	grip = PISTOL_GRIP.lerp(palm, reach)
	wrist = PISTOL_WRIST.lerp(Vector3(0.81, -0.34, 0.29), reach)
	wrist.x += 0.14 * press
	if magazine:
		magazine.transform = drum
		bolt.transform = _around(Vector3(0, -0.010, 0.060), Vector3(-0.46 * open, 0, 0))

func _split_shells() -> void:
	# The two cartridges share a baked surface. Split its indices once
	# across all nearby operators. The normal pose keeps a single draw.
	if _retained_shell:
		return
	if _halves.is_empty():
		_double_pair = magazine.mesh
		var arrays := _double_pair.surface_get_arrays(0)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var by_side: Array[PackedInt32Array] = [PackedInt32Array(), PackedInt32Array()]
		for i: int in arrays[Mesh.ARRAY_INDEX]:
			by_side[int(vertices[i].x > 0.0)].append(i)
		for indices in by_side:
			var shell := ArrayMesh.new()
			arrays[Mesh.ARRAY_INDEX] = indices
			shell.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			shell.surface_set_material(0, _double_pair.surface_get_material(0))
			_halves.append(shell)
	_retained_shell = magazine.duplicate(0) as MeshInstance3D
	_retained_shell.name = "DoubleRetained"
	_retained_shell.mesh = _halves[0]
	magazine.get_parent().add_child(_retained_shell)

func _break_open(t: float, lift: float) -> void:
	var open := _hold(t, 0.075, 0.215, 0.735, 0.84)
	var hinge: Vector3 = Models.BOLT_GRIPS[DOUBLE - Models.FIRST]
	var barrels := _around(hinge, Vector3(-0.54 * open, 0, 0))
	var pull := smoothstep(0.205, 0.325, t)
	var insert := smoothstep(0.50, 0.62, t)
	var reach := _hold(t, 0.225, 0.375, 0.62, 0.735)
	var fresh := Vector3(-0.134, -0.158, 0.082) * (1.0 - smoothstep(0.375, 0.505, t))
	var single := _rounds == 1
	var spent := Vector3(0.031 if single else -0.055, 0.031, 0.134) * pull
	var shells := barrels.translated_local(spent if t < 0.35 else Vector3.BACK * (0.092 * (1.0 - insert)))
	if t >= 0.35:
		shells.origin += fresh
	offset = Vector3(0.025, 0.100, -0.074) * lift
	rotation = Vector3(0.115, 0.32, -0.39) * lift + Vector3(0.15, 0, -0.12) * open
	var target := (barrels * Vector3(0.024 if single else 0.0, 0.005, -0.117 + 0.092 * (1.0 - insert))) + fresh
	grip = (barrels * HAND_STOP).lerp(target, reach)
	wrist = Vector3(-0.54 * open, 0, 0).lerp(Vector3(0.61, -0.09, 0.27), reach)
	if magazine:
		if single:
			_split_shells()
			# The first shot always consumes the right chamber. Its left
			# neighbour stays seated on the hinge throughout the exchange.
			magazine.mesh = _halves[1]
			_retained_shell.transform = barrels
			_retained_shell.show()
		elif _retained_shell:
			_retained_shell.hide()
			magazine.mesh = _double_pair
		magazine.visible = t < 0.325 or t >= 0.35
		magazine.transform = shells
		bolt.transform = barrels

func _draw_string(t: float, lift: float) -> void:
	var tension := lerpf(0.012, 1.0, smoothstep(0.155, 0.50, t))
	var draw := Transform3D(Basis.from_scale(Vector3(1, 1, tension)),
			Vector3(0, 0, -0.349 * (1.0 - tension)))
	var loose := 1.0 - smoothstep(0.62, 0.79, t)
	var arrow := _around(Vector3(0, 0.04, -0.151), Vector3(-0.20, 0.23, 0.33) * loose)
	arrow.origin += Vector3(-0.132, 0.065, 0.067) * loose
	var hook := draw * Vector3(-0.026, 0.037, -0.080)
	var target := (arrow * Vector3(-0.010, 0.040, -0.151))
	var reach := _hold(t, 0.03, 0.155, 0.81, 0.96)
	grip = HAND_STOP.lerp(hook.lerp(target, smoothstep(0.51, 0.62, t)), reach)
	grip.x -= 0.068 * sin(reach * PI)
	wrist = Vector3(0.24, -0.12, -0.61) * reach
	offset = Vector3(0.045, 0.02, -0.01) * lift
	offset += Vector3(0.0, -0.027, 0.064) * (1.0 - tension) * reach
	rotation = Vector3(-0.094, 0.23, -0.65) * lift
	if magazine:
		magazine.visible = t >= 0.54
		magazine.transform = arrow
		bolt.transform = draw

func _load_tube(t: float, lift: float, impact: float) -> void:
	var open := _hold(t, 0.074, 0.225, 0.74, 0.84)
	var barrel := Vector3.FORWARD * (Models.BOLT_TRAVEL[HAMMER - Models.FIRST] * open)
	var reach := _hold(t, 0.215, 0.375, 0.62, 0.74)
	var bring := 1.0 - smoothstep(0.375, 0.52, t)
	var insert := 1.0 - smoothstep(0.52, 0.62, t)
	var pivot := Vector3(0, 0.005, -0.149)
	var charge := _around(pivot, Vector3(0.32, -0.14, 0.10) * bring)
	charge.origin += Vector3(-0.106, -0.005, 0) * insert + Vector3(-0.097, -0.182, 0.061) * bring
	offset = Vector3(0.057, 0.058, -0.035) * lift + Vector3.UP * impact * 0.015
	offset += Vector3(0.0, -0.042, 0.089) * open * (1.0 - reach)
	rotation = Vector3(0.041, 0.29, -0.68) * lift + Vector3(-0.076, 0.08, -0.14) * open
	grip = (HAND_STOP + barrel).lerp(charge * pivot, reach)
	grip.x -= 0.054 * sin(reach * PI)
	wrist = Vector3(0.54, 0.13, 0.18) * reach
	if magazine:
		magazine.visible = t >= 0.325
		magazine.transform = charge
		bolt.position = barrel

func _exchange(right: bool, t: float, remote: bool) -> void:
	# Holsters feed one side after the other. Each slide locks back separately.
	var sign_x := 1 if right else -1
	var phase := clampf((t - (0.0 if right else 0.24)) / 0.76, 0, 1)
	var rounds := (_rounds if right else _rounds + 1) / 2
	if rounds >= 12:
		phase = 0.0
	var roll := _hold(phase, 0.065, 0.28, 0.69, 0.92)
	var remove := smoothstep(0.19, 0.42, phase)
	var insert := 1.0 - smoothstep(0.48, 0.68, phase)
	var pivot := Vector3(sign_x * Models.TWIN_SPREAD, -0.079, 0.026)
	var cant := Vector3(0.165, -sign_x * 0.20, -sign_x * 0.60) * roll
	var pose := _around(pivot, cant * (0.58 if remote else 1.0))
	pose.origin += Vector3(0.012 * sign_x, -0.054, -0.049) * roll * (0.23 if remote else 1.0)
	var frame := _right if right else _left
	var cell := magazine if right else _left_magazine
	var slide := bolt if right else _left_bolt
	frame.transform = pose
	cell.visible = phase < 0.40 or phase >= 0.48
	cell.transform = pose.translated_local(Vector3(0, -0.215, 0.047) * (remove if phase < 0.42 else insert))
	var travel := 0.0 if rounds > 0 else 0.040 * _hold(phase, 0.10, 0.21, 0.69, 0.76)
	slide.transform = pose.translated_local(Vector3.BACK * travel)
