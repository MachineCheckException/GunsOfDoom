extends SceneTree
const Run = preload("res://logic/dust_run.gd")
const Assist = preload("res://logic/trigger_assist.gd")
const Cmd = preload("res://logic/controls.gd")
const Rules = Run.PartyRules
const DT := 1.0 / 70.0
var game: Run = preload("res://scenes/dust_run.tscn").instantiate()
var failed := false

func check(ok: bool, why: String) -> void:
	if not ok:
		printerr("FAIL assisted fire: ", why)
		failed = true

func _initialize() -> void:
	game.automated = true
	root.add_child(game)
	_run.call_deferred()

func _aligned(target: bool) -> void:
	game.assist.reset()
	for i in Assist.HOLD + 2:
		var cmd := Cmd.new()
		game.assist.apply(game, cmd)
		check(cmd.shoot == (target and i >= Assist.HOLD - 1), "line of sight tick %d" % i)

func _run() -> void:
	await physics_frame
	var state := {"phase": Rules.LIVE, "rules": Rules.defaults()}
	check(not Assist.permits(false, false, false, state) and not Assist.permits(false, false, true, state), "disabled by default")
	state.rules.auto_fire = true
	check(Assist.permits(false, false, true, state) and Rules.valid(state.rules), "host enabled")
	state.phase = Rules.RESULTS
	check(not Assist.permits(false, false, true, state), "no results")
	game.begin_range()
	await physics_frame
	for i in 18:
		game.step(Cmd.new(), DT)
	var body := game.runner
	check(body.ammo() == 30, "local opt-in required")
	game.options.change(game, "assist", 1)
	for i in 18:
		game.step(Cmd.new(), DT)
	check(body.ammo() == 30, "ADS only")
	var yaw := body.yaw
	for i in Assist.HOLD:
		var cmd := Cmd.new()
		cmd.aim = true
		game.step(cmd, DT)
	check(body.ammo() == 29 and game.range_session.drill.report.hits == 1, "range hit")
	check(is_equal_approx(body.yaw, yaw), "no aim movement")
	game.change_mode(Run.Mode.PAUSE)
	check(not game.assist._time, "paused")
	game.begin_bot()
	await physics_frame
	game.options.change(game, "assist", 2)
	body.position = Vector3(0, 60, 0)
	body.yaw = 0.0
	body.pitch = 0.0
	body.ballistics.reset()
	var avatar = game.avatars.values()[0]
	avatar.show()
	avatar.alive = true
	avatar.position = body.position + Vector3.RIGHT * 4
	_aligned(true)
	game.assist.obscured = func(_from, _to): return true
	_aligned(false)
	game.assist.obscured = Callable()
	game.team_mode = true
	game.local_team = 0
	avatar.team = 0
	_aligned(false)
	avatar.team = 1
	avatar.alive = false
	_aligned(false)
	avatar.alive = true
	var wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(0.01, 4.0, 1.0)
	wall.add_child(shape)
	wall.position = body.position + Vector3(2, 1, 0)
	root.add_child(wall)
	await physics_frame
	_aligned(false)
	game.leave_match()
	if not failed:
		print("PASS trigger assist, opt-in and host policy, uninterrupted hold, ADS, target, allies, cover and smoke")
	quit(int(failed))
