extends SceneTree
## Use the same slot, camera and hit feedback as the game. Keep training
## equipment effects out of the selected weapon's statistics.
const Run = preload("res://logic/dust_run.gd")
const Slot = preload("res://logic/gear_slot.gd")
const Gear = Slot.Gear
var game: Run = preload("res://scenes/dust_run.tscn").instantiate()
var session: Run.RangeSession
var slot := Slot.new()
var failures := 0
var accepted := 0
var contact := Vector3.INF

func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL range equipment ", message)

func _initialize() -> void:
	game.automated = true
	root.add_child(game)
	_run.call_deferred()

func _throw(kind: int) -> void:
	slot.present(kind)
	var before := accepted
	for pressed in [true,false]:
		var ev: InputEvent
		if game.mobile:
			ev = InputEventScreenTouch.new()
			ev.index = 3
			ev.position = slot.center
		else:
			ev = InputEventKey.new()
			ev.physical_keycode = KEY_X
		ev.pressed = pressed
		_check(slot.handle(ev), "input not routed")
		if pressed:
			slot.preview(game.runner.eye(),-game.runner.camera.global_basis.z,game.world,Run.RangeSession.MASK)
			_check(not session.projectiles.trails.arc.is_empty(), "preview")
	_check(accepted == before + 1 and session.projectiles.trails.arc.is_empty(), "use on release")

func _view(at: Vector3, pitch: float) -> void:
	game.runner.position = at
	game.runner.yaw = -PI*.5
	game.runner.pitch = pitch
	game.runner.update_camera()

func _steps(ticks: int) -> void:
	for i in ticks:
		session.tick(Gear.DT)

func _run() -> void:
	await process_frame
	session = game.range_session
	_check(not session.use_gear(Gear.FRAG) and not session.flight_view(), "inactive exercise")
	game.begin_range()
	await physics_frame
	game.get_node("Interface").add_child(slot)
	slot.bind(game.mobile,game.touch,session.flight_view())
	slot.used.connect(func(kind: int): accepted += int(session.use_gear(kind)))
	for kind in [0, Gear.MINE, Gear.MEDKIT, Gear.BARRIER, Gear.HAMMER]:
		_check(not session.use_gear(kind), "not a throwable")
	session.drill.configure(1,10,25,false)
	session.drill.ordnance.event.connect(func(record:Dictionary):
		if record.kind == Gear.FRAG and record.op == Gear.END:
			contact = record.pos)
	var r := session.drill.report
	var edge := Vector3(0,.005,-9)
	_view(edge,-PI*.5)
	_throw(Gear.FRAG)
	game.change_mode(Run.Mode.MAP)
	_check(not session.use_gear(Gear.KNIFE), "throw from menu")
	_steps(Gear.FRAG_FUSE)
	_check(r.gear.damage == 0 and session.drill.armor == 25, "pause")
	game.change_mode(Run.Mode.PLAY)
	_steps(Gear.FRAG_FUSE)
	var metres := Vector2(contact.x,contact.z + 10).length()
	var expected := roundi(Gear.FRAG_DAMAGE * (1.0 - metres/Gear.FRAG_RADIUS))
	_check(session.drill.armor == 0 and r.gear.damage == expected and game.hit_shield == 2, "frag")
	_check(game.runner.hp == 100, "training blast killed shooter")
	_view(Vector3(0,.005,0),0)
	_throw(Gear.KNIFE)
	_check(not session.use_gear(Gear.KNIFE), "duplicate knife")
	_steps(40)
	_check(r.gear.kills == 1 and r.gear.damage == 125 and session.drill.armor == 25, "knife on damaged board")
	_view(edge,-PI*.5)
	_throw(Gear.FIRE)
	_steps(60)
	_check(r.gear.damage == 145, "burning cadence")
	_throw(Gear.SMOKE)
	_steps(Gear.SMOKE_FUSE)
	var after := r.gear.damage
	_steps(90)
	_check(after == r.gear.damage and session.projectiles.overlay.smoke, "incendiary suppression")
	_throw(Gear.FLASH)
	_steps(Gear.FLASH_FUSE)
	_check(not r.gear.flash_ticks and session.projectiles.overlay.shade == 0, "blind through smoke")
	_steps(Gear.SMOKE_TICKS)
	_throw(Gear.FLASH)
	_steps(Gear.FLASH_FUSE)
	_check(r.gear.flash_ticks > 0 and session.projectiles.overlay.shade > .8, "visible flash")
	_check(r.shots == 0 and r.hits == 0 and r.kills == 0 and r.damage == 0 and r.gear.throws == 6, "polluted firearm stats")
	session.restart()
	_check(session.drill.report.gear.throws == 0 and not session.projectiles.active(), "stale item on restart")
	for i in Gear.PER_OWNER:
		_check(session.use_gear(Gear.FRAG), "low cap")
	_check(not session.use_gear(Gear.FRAG), "overflow")
	game.return_to_title()
	await process_frame
	_check(not session.projectiles and not session.active, "view leak")
	print("FAIL " if failures else "PASS ", "range equipment, touch=", game.mobile, ", errors=",failures)
	quit(1 if failures else 0)
