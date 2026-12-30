extends SceneTree
const Structure = preload("res://tools/forge/structure.gd")
const Doc = Structure.Doc
const Routes = Structure.Routes
const Runner = preload("res://logic/runner.gd")
const DT := 1.0 / 70.0
const BODY := preload("res://scenes/player.tscn")
var document := Doc.new()
var routes := Routes.new()
var board := Structure.new()
var sound := Runner.Sound.new()
var actor: Runner
var failures := 0
var runs := 0
var targets := 0
var furthest := 0
var ticks := 0

func _check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		if failures < 12:
			printerr("FAIL forge routes ", why)

func _initialize() -> void:
	_run.call_deferred()

func _invalid() -> void:
	routes.assess(document)
	_check(not routes.playable() and routes.path().is_empty(), "empty")
	document.paint(Vector2i.ZERO, Doc.RED)
	document.paint(Vector2i(1, 1), Doc.YELLOW)
	document.paint(Vector2i.RIGHT, Doc.COVER)
	document.paint(Vector2i.DOWN, Doc.WALL)
	routes.assess(document)
	_check(not routes.playable() and routes.blocked.size() == 1, "diagonal leak")
	document.paint(Vector2i.DOWN, Doc.FLOOR)
	routes.assess(document)
	_check(routes.playable() and routes.path().size() == 3 and routes.meters() == 4, "corridor")
	var center := Vector2i(12, 8)
	document.paint(center, Doc.TARGET)
	for step: Vector2i in Routes.STEPS:
		document.paint(center + step, Doc.CRATE)
	routes.assess(document)
	_check(routes.playable() and routes.hidden == [center], "buried target")
	document.paint(center, Doc.FLOOR)
	routes.assess(document)
	_check(routes.reachable.size() == routes.open_cells - 1 and not routes.warning.is_empty(), "sealed floor")

func _walk(points: Array[Vector2i]) -> bool:
	if points.size() < 2:
		return false
	actor.reset(Doc.center(points[0]) + Vector3.UP * .005)
	furthest = maxi(furthest, 2 * (points.size() - 1))
	var command := Runner.Command.new()
	for i in range(1, points.size()):
		var end := Doc.center(points[i])
		var reached := false
		for j in 70:
			var d := Vector2(end.x - actor.position.x, end.z - actor.position.z)
			if d.length() < .13:
				reached = true
				break
			actor.yaw = d.angle()
			command.move.x = clampf(d.length() * 2, .22, 1.0)
			actor.run_tick(command, DT, sound)
			ticks += 1
			if absf(actor.position.y) > .05 or not Doc.inside(Doc.coordinate(actor.position)):
				return false
		if not reached:
			return false
	return true

func _inspect() -> void:
	routes.assess(document)
	_check(routes.playable() and routes.warning.is_empty(), "invalid template " + routes.warning)
	var places := routes.red + routes.yellow
	for start in places:
		routes.assess(document, start)
		_check(routes.source == start and routes.path().size() > 2 and routes.meters() > 2, "shortest path")
		for end in places:
			if start != end:
				var lane := routes.path_to(end)
				_check(_walk(lane), "blocked %s to %s at %s" % [start, end, actor.position])
				runs += 1
	for cell in routes.targets:
		var at := Doc.center(cell) + Vector3.UP * 1.5
		for delta: Vector2i in Routes.STEPS:
			if not routes.reachable.has(cell + delta):
				continue
			var from := Doc.center(cell + delta) + Vector3.UP * 1.5
			_check(board.target(board.trace(from, at)) == cell, "wrong target")
			targets += 1
			break
	for dir in [Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK]:
		var origin := Vector3.UP * 4.2
		var wall := board.trace(origin, origin + dir * 30)
		_check(not wall.is_empty() and board.target(wall) == Routes.NONE, "perimeter")

func _run() -> void:
	_invalid()
	root.add_child(board)
	sound.muted = true
	root.add_child(sound)
	var model := BODY.instantiate()
	model.set_script(Runner)
	actor = model
	root.add_child(actor)
	actor.world_mask(Structure.MASK)
	for name in Doc.SAMPLES:
		_check(document.example(name), "load " + name)
		board.build(document)
		await physics_frame
		_inspect()
		print("FORGE arena=", name, " paths=", runs, " ticks=", ticks)
	_check(runs == 42 and targets == 12 and ticks > 10000, "coverage")
	print("FAIL " if failures else "PASS ", "forge routes paths=", runs, " targets=", targets, " longest_m=", furthest,
		" ticks=", ticks, " errors=", failures)
	quit(1 if failures else 0)
