extends "res://tests/objective_targets.gd"

func _exercise() -> void:
	var targets := run.callouts.targets
	for arena in range(Layout.FULL, Layout.LAB + 1):
		var lane: Array = Layout.objectives(arena).route
		for reverse in [false, true]:
			if reverse:
				lane.reverse()
			var endpoints := PackedVector3Array([lane.front(), lane.back()])
			targets.clear()
			targets._cargo(endpoints, {"stage": 2 if reverse else 1}, arena)
			_check(targets.track == PackedVector3Array(lane), "every bend in the lane on arena %d" % arena)
	var goals := Layout.objectives(Layout.FACTORY)
	var rail: Array = goals.route
	var first: Vector3 = rail[1].lerp(rail[2], 0.45)
	var last: Vector3 = rail[-2].lerp(rail[-1], 0.2)
	run.runner.position = goals.a
	run.runner.yaw = PI * 0.5
	run._refresh_camera()
	_status(Rules.PAYLOAD, {"marks": [first, last], "progress": 17, "total": 40, "stage": 1})
	_check(targets.rows.size() == 2 and targets.rows[0].name == "Груз" and targets.rows[1].name == "Рубеж", "goals")
	_check(is_equal_approx(targets.rows[0].progress, 0.425), "progress")
	_check(targets.track.size() > 2 and targets.track[0].is_equal_approx(first) and targets.track[-1].is_equal_approx(last),
			"interpolated endpoints")
	_check(run.callouts.mini.frame.hint.begins_with("Груз"), "active cargo in mini plan")
	await _capture("cargo")
	run.change_mode(Run.Mode.MAP)
	await _capture("route")
	_status(Rules.PAYLOAD, {"marks": [last, first], "stage": 2})
	_check(targets.title == "Попытка 2" and targets.track[0].is_equal_approx(last), "return trip")
	_status(Rules.PAYLOAD, {"marks": [last, Vector3.UP * 30]})
	_check(targets.track.is_empty(), "ignore a disconnected checkpoint")
	_status(Rules.PAYLOAD, {"marks": [last]})
	_check(targets.rows.size() == 1 and targets.track.is_empty(), "no stale next checkpoint")
