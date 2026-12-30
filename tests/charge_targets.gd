extends "res://tests/objective_targets.gd"

func _exercise() -> void:
	var goals := Layout.objectives(Layout.FACTORY)
	var targets := run.callouts.targets
	var mini := run.callouts.mini
	run.runner.position = goals.center
	run._refresh_camera()
	_status(Rules.CHARGE_ONE, {"marks": [goals.a, goals.b]})
	_check(targets.rows.size() == 1 and targets.rows[0].badge == "A", "single site")
	_check(mini.frame.pins.size() == 1, "no default B on the mini map")
	run.change_mode(Run.Mode.MAP)
	await _capture("single")
	run.change_mode(Run.Mode.PLAY)
	_status(Rules.CHARGE, {"marks": [goals.a, goals.b], "stage": 0, "carrier": 0})
	_check(targets.rows.size() == 2 and targets.rows[0].badge != targets.rows[1].badge, "both sites in the buy phase")
	_check(mini.frame.pins.size() == 2 and mini.frame.hint.begins_with("Точка"), "letter targets")
	await _capture("sites")
	run.peers.append({"slot": 30, "hp": 100, "team": 1, "bot": false, "position": goals.center})
	_status(Rules.CHARGE_FIVE, {"marks": [goals.a, goals.b], "carrier": 30, "stage": 1})
	var before := targets.rows.duplicate(true)
	run.peers[0].position = goals.b
	run.callouts.sync()
	_check(targets.rows == before, "no enemy carrier tracking")
	run.runner.position = goals.b.lerp(goals.center, 0.1)
	run._refresh_camera()
	_status(Rules.CHARGE, {"marks": [goals.a, goals.b], "carrier": 0, "stage": 1})
	_check(targets.rows[0].badge == "B" and targets.rows[0].at.is_equal_approx(goals.b), "nearest B")
	_status(Rules.CHARGE, {"marks": [goals.a, goals.b, goals.center], "stage": 1})
	_check(targets.rows.size() == 3 and targets.rows[0].charge and targets.rows[0].at.is_equal_approx(goals.center),
			"dropped charge takes priority")
	_check(mini.frame.hint.begins_with("Заряд") and mini.frame.pins.size() == 3, "drop visible")
	await _capture("dropped")
	run.change_mode(Run.Mode.MAP)
	await _capture("recover")
	run.change_mode(Run.Mode.PLAY)
	_status(Rules.CHARGE, {"marks": [goals.a, goals.b], "stage": 1, "carrier": 1})
	_check(targets.rows.size() == 2 and not targets.rows[0].has("charge"), "pickup clears last coordinate")
	_status(Rules.CHARGE, {"marks": [goals.a, goals.b], "stage": 2, "carrier": 1})
	_check(targets.rows.size() == 2 and targets.title == "Установка", "arming without revealing carrier")
	_check(not targets.rows[0].has("progress"), "teammate position not inferred")
	_status(Rules.CHARGE, {"marks": [goals.a, goals.b], "stage": 2, "carrier": 0, "progress": 105, "total": 210})
	_check(targets.rows[0].badge == "B" and targets.rows[0].progress == 0.5, "arm on local site")
	await _capture("arming")
	_status(Rules.CHARGE, {"marks": [goals.a, goals.b], "stage": 1, "carrier": 0})
	_check(not targets.rows[0].has("progress"), "interrupted plant clears progress")
	run.runner.position = goals.red
	run._refresh_camera()
	for index in 2:
		var site: Vector3 = [goals.a, goals.b][index]
		var charge := site.lerp(goals.center, 0.03)
		for stage in [3, 4]:
			_status(Rules.CHARGE_FIVE, {"marks": [goals.a, goals.b, charge],
					"stage": stage, "progress": 132, "total": 350})
			_check(targets.rows.size() == 1 and targets.rows[0].at.is_equal_approx(charge), "published exact position")
			_check(targets.rows[0].name.ends_with("B" if index else "A"), "planted site %d" % index)
			_check(targets.rows[0].has("progress") == (stage == 4), "disarm progress only")
			if stage == 4:
				_check(is_equal_approx(targets.rows[0].progress, 132.0 / 350), "progress normalized")
	await _capture("disarm")
	run.change_mode(Run.Mode.MAP)
	await _capture("planted")
	run.change_mode(Run.Mode.PLAY)
	for phase in [5, 6, 100]:
		_status(Rules.CHARGE, {"marks": [goals.a, goals.b, goals.center], "stage": phase})
		_check(targets.rows.is_empty() and not run.callouts.visible, "end hides markers")
		_check(mini.frame.pins.is_empty() and run.callouts.objectives().is_empty(), "never fall back to raw marks")
	_status(Rules.CHARGE_FIVE, {"marks": [goals.a], "stage": 3})
	_check(targets.rows.is_empty() and mini.frame.pins.is_empty(), "incomplete status")
	run.arena.room_state.objective = {"marks": [goals.a, Vector3.RIGHT * 256, goals.center], "stage": 1}
	run.callouts.sync()
	_check(targets.rows.is_empty() and mini.frame.pins.is_empty(), "invalid site does not reindex the charge")
	_status(Rules.POINT, {"marks": [goals.b]})
	_check(not targets.sites and targets.rows[0].name == "Точка", "different scenario restores static map")
