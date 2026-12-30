extends SceneTree
## Deterministic exercise matrix. Centre shots use the server's own zone
## solver. The live burst test below takes directions and kick from Runner.
const Drill = preload("res://logic/range_drill.gd")
const Data = preload("res://logic/arena_range.gd")
const Rules = preload("res://logic/ballistics.gd")
const Runner = preload("res://logic/runner.gd")
const Zones = preload("res://logic/hit_zones.gd")
const Sound = preload("res://logic/sound.gd")
const Command = preload("res://logic/controls.gd")
const PLAYER = preload("res://scenes/player.tscn")
const SIGHT := Vector3(0, Runner.EYE, 0)
const DT := 1.0 / 70.0
const LEVELS := [1.12, 1.60, .12]
var drill := Drill.new()
var space: PhysicsDirectSpaceState3D
var actor: Runner
var sound := Sound.new()
var checks := 0
var failures := 0
var marks := 0
var feedback := Vector4i.ZERO

func _initialize() -> void:
	var map := preload("res://art/range/structure.tscn").instantiate()
	map.collision_layer = Data.MASK
	root.add_child(map)
	sound.muted = true
	root.add_child(sound)
	var node := PLAYER.instantiate()
	node.set_script(Runner)
	root.add_child(node)
	actor = node
	actor.world_mask.call_deferred(Data.MASK)
	drill.impact.connect(func(amount: int, zone: int, shield: int, lethal: bool):
		feedback = Vector4i(amount, zone, shield, int(lethal)))
	drill.puncture.connect(func(local: Vector3, normal: Vector3, _early: bool):
		_check(local.is_finite() and normal.is_normalized(), "invalid mark")
		marks += 1)

func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL ", message)

func _fire(zone: int, eye := SIGHT) -> Vector3:
	var dir := eye.direction_to(drill.target + Vector3.UP * float(LEVELS[zone]))
	return drill.fire(space, eye, PackedVector3Array([dir]))[0]

func _matrix() -> void:
	for gun in range(1, Rules.WEAPON_COUNT + 1):
		if gun in [Rules.BOLT, Rules.HAMMER]:
			continue
		for metres in Data.DISTANCES:
			for moving in [false, true]:
				for shield in Data.SHIELDS:
					for zone in 3:
						_check(drill.configure(gun, metres, shield, moving), "exercise unavailable")
						drill.reset()
						drill.tick(.23)
						feedback = Vector4i.ZERO
						var dst := drill.target + Vector3.UP * float(LEVELS[zone])
						var dir := SIGHT.direction_to(dst)
						var contact := Zones.intersect(SIGHT, dir, Vector4(drill.target.x, 0, drill.target.z, Runner.STANDING))
						_check(contact.x > 0 and int(contact.y) == zone, "expected zone %d at %d" % [zone, metres])
						var dmg := Rules.damage(gun, contact.x, zone)
						actor.hp = 100
						actor.armor = shield
						var amount := actor.take_hit(dmg)
						var endpoint := _fire(zone)
						_check(drill.report.damage == amount, "damage mismatch %d at %d" % [gun, metres])
						_check(feedback.x == amount, "missing feedback")
						_check(drill.report.hits == int(amount > 0), "shot count")
						if amount > 0:
							_check(feedback.y == (Zones.BODY if gun == Rules.BLADE else zone), "wrong zone")
							_check(feedback.z == (0 if shield == 0 else 1 if actor.armor else 2), "shield state")
							_check(feedback.w == int(actor.hp == 0), "death state")
							_check(absf(SIGHT.distance_to(endpoint) - contact.x) < .001, "tracer through target")
						checks += 1

func _bursts() -> void:
	drill.configure(1, 10, 0, false)
	drill.reset(true)
	actor.reset_inventory(true)
	actor.reset(Data.START)
	actor.yaw = -PI * .5
	actor.pitch = Data.pitch(10, Runner.EYE)
	var cmd := Command.new()
	cmd.shoot = true
	for tick in 46:
		actor.run_tick(cmd, DT, sound)
		drill.tick(DT)
		if actor.wants_shot(true):
			drill.fire(space, actor.eye(), actor.shot_directions())
			actor.kick_weapon()
	var result := drill.report
	_check(result.shots == 5 and actor.ammo() == 25, "wrong fire rate")
	_check(result.opening_shots == 3 and result.opening_hits == 3, "missing opening group")
	_check(result.kills == 1 and result.last_rounds == 5, "PULSE kill benchmark")
	_check(absf(result.last_ttk - 40 * DT) < .0001, "wrong PULSE TTK")
	_check(result.damage == 100 and result.best_streak == 5, "uncapped damage or streak")
	drill.tick(Rules.RESET_TIME)
	drill.fire(space, SIGHT, PackedVector3Array([Vector3.RIGHT]))
	_check(drill.burst == 1 and result.opening_shots == 4, "burst did not recover")
	_check(result.current_streak == 0 and result.accuracy() == 83, "miss not counted")
	drill.configure(1, 5, 0, true)
	_check(drill.report.shots == 0, "records leaked between exercises")
	drill.configure(1, 10, 0, false)
	_check(drill.report == result and drill.hp == 100, "lost previous record")
	_check(not drill.configure(1, 0, 0, false) and not drill.configure(-1, 1, 25, true), "invalid exercise")
	_check(not drill.configure(1, 10, 100, false) and drill.report == result, "invalid target armor")

func _pellets() -> void:
	drill.configure(2, 5, 50, false)
	drill.reset()
	var before := marks
	var rays := PackedVector3Array()
	for i in Rules.SCATTER_PELLETS:
		rays.append(SIGHT.direction_to(drill.target + Vector3.UP * float(LEVELS[i % 3])))
	var ends := drill.fire(space, SIGHT, rays)
	_check(ends.size() == rays.size() and marks == before + rays.size(), "missing pellet marks")
	_check(drill.report.hits == 1 and drill.report.shots == 1, "pellets counted as separate shots")
	_check(drill.report.zones == Vector3i(3, 3, 3), "pellet zones")
	_check(drill.report.damage == 147 and drill.armor == 0 and drill.hp == 3, "sum then armor")
	drill.tick(.7)
	_fire(Zones.BODY)
	_check(feedback == Vector4i(3, Zones.BODY, 0, 1), "overkill not capped")
	_check(drill.report.kills == 1 and drill.armor == 50 and drill.hp == 100, "next target not restored")
	_check(drill.report.last_rounds == 2 and is_equal_approx(drill.report.last_ttk, .7), "wrong hit timing")

func _special() -> void:
	drill.configure(Rules.BLADE, 1, 0, false)
	drill.reset()
	_fire(Zones.BODY, Vector3(0, 1.2, -2.02))
	_check(drill.report.kills == 1 and drill.report.damage == 100, "backstab")
	drill.configure(1, 10, 0, false)
	drill.reset()
	var eye := Vector3(-4.42, 1.6, 2.45)
	var end := _fire(Zones.BODY, eye)
	_check(drill.report.hits == 0 and end.z > -1, "shot crossed divider")
	drill.configure(1, 10, 0, true)
	drill.reset()
	drill.tick(.62)
	drill.fire(space, SIGHT, PackedVector3Array([Vector3.FORWARD]))
	_check(drill.report.hits == 0, "target still at previous position")
	drill.tick(.91)
	_fire(Zones.HEAD)
	_check(drill.report.hits == 1 and drill.report.zones.y == 1, "moving helmet")
	_check(drill.report.last_zone == Zones.HEAD, "last zone")
	drill.tick(.51)
	_fire(Zones.HEAD)
	_check(drill.report.last_misses == 1 and drill.report.last_rounds == 3, "cost of miss")
	_check(is_equal_approx(drill.report.last_ttk, .51) and is_equal_approx(drill.report.last_time, 1.42), "miss timing")

func _physics_process(_dt: float) -> bool:
	if actor.get_physics_process_delta_time() <= 0:
		return false
	space = actor.get_world_3d().direct_space_state
	_matrix()
	_bursts()
	_pellets()
	_special()
	print("FAIL " if failures else "PASS ", "range shots=", checks, " marks=", marks, " errors=", failures)
	quit(1 if failures else 0)
	return true
