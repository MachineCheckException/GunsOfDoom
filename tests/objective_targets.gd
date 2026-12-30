extends "res://tests/team_signals.gd"
## Authoritative points, world-space direction badges, map route and room reset.
const Wire = preload("res://logic/objective_wire.gd")
const Layout = preload("res://logic/arena_layout.gd")

func _status(scenario: int, state: Dictionary) -> void:
	var room := run.arena.room_state
	room.rules.scenario = scenario
	room.objective = Wire.unpack(Wire.pack({"objective": state})).objective
	run.callouts.sync()

func _exercise() -> void:
	var marks := run.callouts
	var goals := Layout.objectives(Layout.FACTORY)
	_status(Rules.POINT, {"title": "Захват", "marks": [goals.center]})
	_check(marks.targets.rows.size() == 1 and marks.targets.rows[0].at == goals.center, "active point")
	_check(marks.mini.frame.hint.begins_with("Точка"), "mini target")
	_status(Rules.MOVING, {"title": "Смена через 5 с", "marks": [goals.center, goals.b]})
	_check(marks.targets.rows.size() == 2 and marks.targets.rows[1].at == goals.b, "next point")
	_check(marks.mini.frame.pins.size() == 2, "both visible on the mini map")
	await _capture("play")
	if not captures.is_empty():
		_check(marks._boxes.size() == 2, "both world labels")
		if marks._boxes.size() == 2:
			_check(not marks._boxes[0].intersects(marks._boxes[1]), "labels separated")
			for box: Rect2 in marks._boxes:
				_check(not box.has_point(marks.size * 0.5), "crosshair remains clear")
	run.change_mode(Run.Mode.MAP)
	_check(not marks.visible and not marks.mini.visible, "single projected overlay")
	await _capture("map")
	if not captures.is_empty():
		_check(marks.targets.route._last.size() > 2, "surveyed path on map")
	run.change_mode(Run.Mode.PLAY)
	_status(Rules.MOVING, {"title": "Захват", "marks": [goals.b]})
	_check(marks.targets.rows.size() == 1 and marks.targets.rows[0].at == goals.b, "next becomes active")
	_status(Rules.MOVING, {"title": "Захват"})
	_check(marks.targets.rows.is_empty() and not marks.visible, "missing data clears badges")
	_status(Rules.POINT, {"marks": [goals.a]})
	run.spectator.active = true
	marks.sync()
	_check(not marks.visible and not marks.mini.visible, "no overlays from spectator camera")
	run.spectator.active = false
	run.arena.room_state.phase = Rules.RESULTS
	marks.sync()
	_check(marks.targets.rows.is_empty() and not marks.visible, "results clear overlays")

func _drive() -> void:
	run = load("res://scenes/dust_run.tscn").instantiate()
	run.automated = true
	root.add_child(run)
	run.reset()
	run.get_node("DustII").hide()
	run.layout.configure(Layout.FACTORY, true)
	run.runner.world_mask(Layout.mask(Layout.FACTORY))
	run.runner.position = Layout.objectives(Layout.FACTORY).red
	run.runner.yaw = 0.0
	run.runner.pitch = 0.0
	run._refresh_camera()
	await physics_frame
	_room()
	await _exercise()
	run.free()
	if not failed:
		print("PASS objective labels: ", checks, " checks, active, moving, privacy, expiry, touch=", "--touch" in OS.get_cmdline_user_args())
	quit(1 if failed else 0)
