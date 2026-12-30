extends SceneTree
## The local instrumented target and a real launcher share the same swept
## pass. Use the actual range structure, including the 8 m ceiling.
const Drill = preload("res://logic/range_drill.gd")
const Gear = Drill.Gear
const Rules = Drill.Rules
const Data = Drill.Data
const EYE := Vector3(0,1.58,0)
const BODY := Vector3(0,1.12,0)
var drill := Drill.new()
var gallery: StaticBody3D
var space: PhysicsDirectSpaceState3D
var hits := 0
var marks := 0
var failures := 0
var flights := 0

func _initialize() -> void:
	gallery = preload("res://art/range/structure.tscn").instantiate()
	gallery.collision_layer = Data.MASK
	root.add_child(gallery)
	drill.impact.connect(func(_amount: int, _zone: int, _shield: int, _lethal: bool): hits += 1)
	drill.puncture.connect(func(local: Vector3,_normal: Vector3,_opening: bool):
		_check(local.length() <= 1.8,"floating puncture")
		marks += 1)

func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL range flight ", message)

func _equip(kind: int, metres: int, shield := 0, moving := false) -> void:
	if Rules.valid_weapon(kind):
		_check(drill.configure(kind,metres,shield,moving), "weapon selection")
	else:
		# The flight solver can ship ahead of a network catalogue bump.
		# No game path exposes these guns until both peers advertise them.
		drill.configure(1,metres,shield,moving)
		drill.weapon = kind
	drill.reset(true)
	hits = 0
	marks = 0

func _fire(dir: Vector3) -> void:
	var count := hits
	var traces := drill.fire(space,EYE,PackedVector3Array([dir]))
	flights += 1
	_check(traces.is_empty() and drill.ordnance.active() and hits == count, "instant shot")

func _bolts() -> void:
	for d: int in Data.DISTANCES:
		for shield: int in Data.SHIELDS:
			for zone in 3:
				_equip(Rules.BOLT,d,shield)
				var p := drill.target + Vector3.UP * float([1.12,1.6,.18][zone])
				_fire(EYE.direction_to(p))
				drill.tick(maxf(0,(d-.45)/45.0))
				_check(hits == 0 and marks == 0, "early hit")
				drill.tick(.05)
				_check(hits == 1 and marks == 1 and drill.report.last_zone == zone, "missing flight mark")
				var box := Vector4(0,0,-d,Drill.Runner.STANDING)
				var contact := Drill.Zones.intersect(EYE,EYE.direction_to(p),box)
				var expected := mini(100+shield,Gear.direct_damage(Gear.BOLT,contact.x,zone))
				_check(drill.report.damage == expected and drill.report.hits == 1, "wrong bolt damage")
				drill.tick(.5)
				_check(hits == 1 and drill.report.shots == 1 and not drill.ordnance.active(), "repeat")
	_equip(Rules.BOLT,20,0,true)
	_fire(EYE.direction_to(drill.target + BODY))
	drill.tick(1.2)
	_check(drill.report.hits == 0 and not drill.ordnance.active(), "moving board ignored")
	_equip(Rules.BOLT,20,0,true)
	var lead := Data.position(20,20.0/Gear.BOLT_SPEED,true)
	_fire(EYE.direction_to(lead + BODY))
	for i in 45:
		drill.tick(Gear.DT)
	_check(drill.report.hits == 1 and drill.report.zones.x == 1, "lead failed")
	_equip(Rules.BOLT,40)
	var old := drill.report
	_fire(EYE.direction_to(drill.target + BODY))
	drill.tick(.1)
	drill.configure(1,5,0,false)
	drill.tick(2)
	_check(old.shots == 0 and old.opening_shots == 0 and drill.report.hits == 0 and marks == 0,
			"unfinished bolt charged to another exercise")

func _hammer() -> void:
	for d in [1,3,5,10,20,40]:
		_equip(Rules.HAMMER,d,25)
		var offset := drill.target + Vector3.UP * (.60 if d > 30 else 1.14) - EYE
		var distance := -offset.z
		var v2 := Gear.HAMMER_SPEED * Gear.HAMMER_SPEED
		var g := Gear.gravity(Gear.HAMMER)
		var theta := atan((v2-sqrt(v2*v2-g*(g*distance*distance+2*offset.y*v2)))/(g*distance))
		_fire(Vector3(0,sin(theta),-cos(theta)))
		drill.tick(3)
		_check(hits == 1 and drill.report.hits == 1, "missed ballistic arc at %d" % d)
		_check(drill.report.damage == 80 and drill.hp == 45 and drill.armor == 0, "wrong splash at %d" % d)
	_equip(Rules.HAMMER,10)
	_fire(Vector3(.11,0,-1).normalized())
	drill.tick(1)
	_check(hits == 1 and drill.report.damage > 0 and drill.report.damage < 80 and marks == 0, "splash mark")
	_equip(Rules.HAMMER,10)
	_fire(Vector3.UP)
	drill.tick(1.5)
	_check(not drill.ordnance.active() and hits == 0 and marks == 0, "ceiling")

func _session() -> void:
	var actor := preload("res://scenes/player.tscn").instantiate()
	actor.set_script(Drill.Runner)
	root.add_child(actor)
	var interface := CanvasLayer.new()
	root.add_child(interface)
	var session := preload("res://logic/range_session.gd").new()
	root.add_child(session)
	session.start(actor,interface)
	_check(not session.projectiles, "loaded before use")
	for gun: int in [Rules.BOLT,Rules.HAMMER]:
		if Rules.valid_weapon(gun):
			actor.select(gun,null)
			session.tick(Gear.DT)
		else:
			actor.weapon = gun
			session.drill.weapon = gun
			session.drill.reset(true)
		var aim := EYE.direction_to(session.drill.target + BODY)
		session.fire(EYE,PackedVector3Array([aim]))
		_check(session.projectiles.count() == 1, "missing local projectile")
		for i in 55:
			session.tick(Gear.DT)
		_check(session.drill.report.hits == 1 and session.projectiles.count() == 0, "missing local contact")
	session.stop()
	session.free()
	actor.free()
	interface.free()

func _physics_process(_dt: float) -> bool:
	if gallery.get_physics_process_delta_time() <= 0:
		return false
	space = gallery.get_world_3d().direct_space_state
	_bolts()
	_hammer()
	_session()
	print("FAIL " if failures else "PASS ", "range flight, shots=", flights, " errors=", failures)
	quit(1 if failures else 0)
	return true
