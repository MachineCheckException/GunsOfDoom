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

var id := 0
var magazine: MeshInstance3D
var bolt: MeshInstance3D
var _right: MeshInstance3D
var _left: MeshInstance3D
var _left_magazine: MeshInstance3D
var _left_bolt: MeshInstance3D
var _rounds := -1
var _chamber := 0
var _next := 1
var side := 1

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
