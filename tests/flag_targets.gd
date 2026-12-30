extends "res://tests/objective_targets.gd"

func _exercise() -> void:
	var goals := Layout.objectives(Layout.FACTORY)
	var targets := run.callouts.targets
	var points := [goals.red, goals.yellow, goals.red, goals.yellow]
	run.runner.position = goals.center
	run._refresh_camera()
	_status(Rules.FLAGS, {"marks": points})
	_check(targets.rows.size() == 2 and targets.rows[0].side == 1, "start with opposing flag")
	_check(targets.rows[1].detail == "На базе", "own flag protected")
	points[0] = goals.a
	_status(Rules.FLAGS, {"marks": points, "stage": 1, "star": 30, "title": "Вернуть флаг"})
	run.peers.append({"slot": 30, "hp": 100, "team": 1, "bot": false, "position": goals.center})
	run.peers[0].position = goals.b
	_check(targets.rows[0].name == "Вернуть" and targets.rows[0].detail == "Унесён", "stolen priority")
	_check(targets.rows[0].at.distance_to(goals.a) < 0.001, "never follow the enemy carrier")
	await _capture("stolen")
	points[1] = goals.b
	_status(Rules.FLAGS, {"marks": points, "stage": 6, "carrier": 1, "title": "Флаги"})
	_check(targets.rows[0].detail == "Брошен" and targets.rows[1].name == "Прикрыть", "dropped + escort")
	run.change_mode(Run.Mode.MAP)
	await _capture("flags")
	run.change_mode(Run.Mode.PLAY)
	_status(Rules.FLAGS, {"marks": points, "stage": 6, "carrier": 0})
	_check(targets.rows[0].name == "Домой" and targets.rows[0].at.distance_to(goals.red) < 0.001, "bring home")
	_check(targets.rows.size() == 2 and targets.rows[1].detail == "Брошен", "recover missing flag")
	run.local_team = 1
	run.local_slot = 30
	_status(Rules.FLAGS, {"marks": points, "stage": 1, "star": 30})
	_check(targets.rows.size() == 1 and targets.rows[0].at.distance_to(goals.yellow) < 0.001, "yellow home")
	_status(Rules.FLAGS, {"marks": [goals.red], "stage": 2})
	_check(targets.rows.is_empty(), "incomplete status")
