extends SceneTree
const Walk = preload("res://tools/forge/walk.gd")
const Yard = Walk.Yard
const Doc = Walk.Doc
const Routes = Walk.Routes
const Cmd = Walk.Command
var layout := Yard.new()
var player := Walk.new()
var doc := Doc.new()
var failed := 0
var starts := 0
var hits := 0

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, why: String) -> void:
	if not ok:
		failed += 1
		if failed < 10:
			printerr("FAIL forge walk ", why)

func _test_weapon() -> void:
	var cmd := Cmd.new()
	var body := player.runner
	var routes := Routes.new()
	routes.assess(doc)
	for goal in routes.targets:
		for step: Vector2i in Routes.STEPS:
			var start := goal + step
			if not routes.reachable.has(start):
				continue
			body.reset(Doc.center(start) + Vector3.UP * .005)
			var facing := Doc.center(goal) - body.position
			body.yaw = Vector2(facing.x, facing.z).angle()
			cmd.shoot = false
			for i in 4:
				player.tick(cmd)
			cmd.shoot = true
			player.tick(cmd)
			_check(player.feedback > 0 and player.target_hits.get(goal) == 1, "hit")
			_check(body.ammo() == 29 and player.trails.rounds.size() > 0, "shot")
			cmd.shoot = false
			for i in 17:
				player.tick(cmd)
			hits += 1
			_check(player.trails.impacts == player.combat.hits, "impact")
			break
	_check(player.total == player.target_hits.size(), "total")
	cmd.reload = true
	player.tick(cmd)
	_check(body.reload_ticks > 0, "reload")
	cmd.reload = false
	for i in 180:
		player.tick(cmd)
	_check(body.ammo() == 30 and not body.reload_ticks, "reload completion")
	cmd.aim = true
	for i in 25:
		player.tick(cmd)
	_check(body.aim_blend >= .99, "aim")

func _run() -> void:
	root.add_child(layout)
	root.add_child(player)
	layout.build(doc)
	_check(not player.begin(layout, doc, Vector2i.ZERO), "invalid start")
	for name in Doc.SAMPLES:
		doc.example(name)
		var start := doc.locate(Doc.RED)[0]
		layout.build(doc)
		await physics_frame
		_check(player.begin(layout, doc, start), "begin")
		_check(player.runner.camera.current and not layout.guide.visible and layout.horizon.visible, "presentation")
		for index in player.starts.size():
			player.spawn(index)
			var here := player.runner.position
			_check(Doc.coordinate(here) == player.starts[index], "start")
			var cmd := Cmd.new()
			cmd.move.x = 1.0
			for i in 24:
				player.tick(cmd)
			_check(player.runner.position.distance_to(here) > 1.0, "stuck")
			starts += 1
		_test_weapon()
		player.stop()
		_check(not player.visible and layout.view.current and layout.guide.visible and not layout.horizon.visible, "return")
		_check(player.trails.rounds.is_empty() and player.combat.shots == 0, "cleanup")
	_check(starts == 10 and hits == 12, "coverage")
	print("FAIL " if failed else "PASS ", "forge walk starts=", starts, " hits=", hits, " errors=", failed)
	quit(1 if failed else 0)
