extends SceneTree
## The knife is predicted by the client but reach and orientation are resolved
## against actual server collision and the target's pose.
const Arena = preload("res://logic/arena_match.gd")
const Guns = Arena.Ballistics
const DT := 1.0 / 70.0
var room := Arena.new()
var a: Arena.Fighter
var b: Arena.Fighter
var failed := false

func _initialize() -> void:
	root.add_child(room)
	_run.call_deferred()

func _check(ok: bool, why: String) -> void:
	if not ok:
		printerr("FAIL BLADE: ", why)
		failed = true

func _box(p: Vector3, size: Vector3) -> StaticBody3D:
	var node := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	node.position = p
	node.add_child(shape)
	root.add_child(node)
	return node

func _target(start: Vector3, distance: float, yaw: float, shield := 0) -> void:
	room.tick += 20
	room._start_life(a, 0, start, 0.0)
	room._start_life(b, 1, start + Vector3.RIGHT * distance, yaw)
	a.body.equip_fixed(Guns.BLADE)
	a.body.pitch = -0.15
	b.body.armor = shield
	b.history.record(room.tick, b.body.position, false)
	room._fire(a, [a, b])

func _run() -> void:
	var start := Vector3(0, 60, 0)
	_box(start + Vector3.DOWN * 0.5, Vector3(48, 1, 24))
	_box(start + Vector3(0.65, 1, -3), Vector3(0.04, 2, 1))
	await physics_frame
	a = room._create_fighter(1)
	b = room._create_fighter(2)
	_target(start, 1.35, PI)
	_check(b.body.hp == 55 and a.body.cooldown == 39, "normal attack")
	room._fire(a, [a, b])
	_check(b.body.hp == 55, "spam during recovery")
	_target(start, 1.35, 0.0, 25)
	_check(b.body.hp == 15 and b.body.armor == 0, "backstab respects armor")
	_target(start, 1.35, 0.0)
	_check(b.body.hp == 0 and b.respawn > 0, "backstab")
	_target(start, 2.2, 0.0)
	_check(b.body.hp == 100, "out of reach")
	_target(start + Vector3.FORWARD * 3, 1.4, 0.0)
	_check(b.body.hp == 100, "thin barrier")
	_target(start, 1.4, PI / 2)
	_check(b.body.hp == 55, "side hit")
	var cmd := Arena.Command.new()
	cmd.aim = true
	cmd.reload = true
	cmd.sprint = true
	cmd.move = Vector2.RIGHT
	for i in 41:
		await physics_frame
		a.body.run_tick(cmd, DT, room._sound)
	_check(is_equal_approx(a.body.velocity.x, Arena.Runner.RUN * 1.08), "sprint speed")
	_check(a.body.can_fire() and not a.body.can_aim() and a.body.reload_ticks == 0, "melee has no ammo")
	cmd.switch_to = Guns.PISTOL
	cmd.aim = false
	await physics_frame
	a.body.run_tick(cmd, DT, room._sound)
	_check(a.body.weapon == Guns.PISTOL and a.body.velocity.x <= Arena.Runner.RUN + 0.001, "speed after switch")
	if not failed:
		print("PASS: BLADE front, side, back, guard, reach, shield, thin cover, recovery and sprint")
	quit(int(failed))
