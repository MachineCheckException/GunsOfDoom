extends "res://tests/objective_targets.gd"
const Plan = preload("res://logic/escape_plan.gd")
var goals := Layout.objectives(Layout.FACTORY)

class Cue:
	var events := PackedStringArray()
	func play(key: String) -> void:
		events.append(key)

func _capture(label: String) -> void:
	if captures.is_empty():
		return
	for frame in 2:
		await process_frame
		RenderingServer.force_draw(false)
	var image := root.get_texture().get_image()
	_check(image.save_png(captures.path_join(label + ".png")) == OK, label + " capture")

func _view(at: Vector3, toward: Vector3) -> void:
	run.runner.position = at + Vector3.UP * .005
	var forward := toward - run.runner.shot_origin()
	run.runner.yaw = Vector2(forward.x,forward.z).angle()
	run.runner.pitch = asin(forward.normalized().y)
	run._refresh_camera()

func _case(stage: int, at: Vector3, slot := -1, progress := 0) -> void:
	var site := Plan.site(stage)
	var status := {"stage": stage, "marks": [at, goals.a, goals.b], "carrier": slot, "progress": progress,
		"total": Plan.SECONDS[site] * 70 if site >= 0 else 0}
	if site >= 0:
		status.title = ("СПОР  " if Plan.blocked(stage) else "ВЫВОЗ  ") + Plan.SITES[site]
		status.detail = "Войдите в круг для перехвата" if slot < 0 else "Держите круг до вывоза"
	elif stage == Plan.TRANSIT:
		status.title = "ПЕРЕХВАТ" if slot < 0 else "ГРУЗ У НАС"
		status.detail = "Засечка · прикройте выходы" if slot < 0 else "A · насосная %d с     B · галерея %d с" % Plan.SECONDS
	else:
		status.title = "ГРУЗ В ЦЕХУ" if stage == Plan.DEPOT else "КЕЙС УПАЛ"
		status.detail = "Доставьте кейс на A или B"
	if stage == Plan.DROPPED:
		status.until = run.arena._server_tick + 18 * 70
		status.detail = "Подберите кейс до возврата"
	if Plan.blocked(stage):
		status.detail = "Выбейте врага из круга" if slot >= 0 else "Удерживайте круг"
	_status(Rules.ESCAPE, status)
	run.objective_models.sync(run)
	run.hud.queue_redraw()

func _audio() -> void:
	var rig := run.objective_models._escape
	var cue := Cue.new()
	var session := {"local_slot": run.local_slot, "sound": cue}
	var status := {"marks": [goals.center, goals.a, goals.b], "carrier": run.local_slot, "total": 560}
	for stage in [Plan.TRANSIT, Plan.TRANSIT, Plan.EXTRACT_A, Plan.EXTRACT_A, Plan.BLOCK_A,
			Plan.EXTRACT_A, Plan.TRANSIT, Plan.EXTRACT_B]:
		status.stage = stage
		rig.sync(session, Vector3.ZERO, status, func(_run, _a, _b): return false)
	_check(cue.events == PackedStringArray(["item","charge","charge"]), "one cue per pickup and alarm")

func _exercise() -> void:
	run.arena.room_state.rules = Rules.preset(Rules.ESCAPE)
	run.arena.room_state.merge({"red":0,"yellow":0}, true)
	run.team_mode = true
	run.sound.muted = true
	var labels := run.callouts.targets
	var models := run.objective_models
	_view(Vector3(-3.8,0,0), goals.center + Vector3.UP * .66)
	_case(Plan.DEPOT, goals.center)
	var rig := models._escape
	_check(rig.case_mesh.visible and rig.case_mesh.global_position == goals.center, "public case")
	_check(rig.find_children("*", "CollisionObject3D", true, false).is_empty(), "graphics only")
	_check(labels.sites and labels.rows.size() == 3 and labels.rows[0].case_tag, "one pickup and two gates")
	_check(run.callouts.objectives().is_empty() and run.callouts.mini.frame.pins.size() == 3, "no raw duplicate pins")
	await _capture("case")
	_audio()
	_view(Vector3(9,0,0), Vector3(-6.3,0,-10.5))
	_case(Plan.DROPPED, Vector3(-6.3,0,-10.5))
	_check(not rig.case_mesh.visible, "occluded case")
	_view(Vector3(-6.3,0,-8), Vector3(-6.3,0,-10.5))
	_case(Plan.DROPPED, Vector3(-6.3,0,-10.5))
	_check(rig.case_mesh.visible and labels.rows[0].detail == "На земле" and labels.rows[0].name == "Кейс 18 с", "dropped case")
	await _capture("drop")
	_view(goals.center, goals.b)
	_case(Plan.TRANSIT, goals.center, 0)
	_check(not rig.case_mesh.visible and labels.rows.size() == 2 and labels.rows[1].alternate, "carrier chooses")
	_check(labels.rows[0].site != labels.rows[1].site and labels.rows[0].name.contains("6"), "both durations")
	for row in labels.rows:
		var path := labels.route.find(run.world, Layout.FACTORY, goals.center, row.at)
		_check(path.size() > 2 and path[-1].distance_to(row.at) < .01, "safe route to " + row.badge)
	await _capture("choices")
	run.change_mode(Run.Mode.MAP)
	await _capture("map")
	run.change_mode(Run.Mode.PLAY)
	_case(Plan.TRANSIT, Vector3(4,0,0), 1)
	_check(labels.rows[0].name == "Прикрыть" and labels.rows[0].at == Vector3(4,0,0), "escort")
	run.peers.append({"slot": 30, "team": 1, "bot": false, "position": goals.b, "hp": 100})
	_case(Plan.TRANSIT, goals.center)
	run.peers[0].position = goals.a
	_check(labels.rows[0].at == goals.center and labels.rows[0].detail == "Засечка", "no blind tracking")
	_check(not rig.case_mesh.visible, "never show hidden carrier")
	_view(Vector3(-6.3,0,-11.4), goals.a)
	_case(Plan.EXTRACT_A, goals.a, -1, Plan.SECONDS[0] * 35)
	_check(labels.rows.size() == 1 and labels.rows[0].name == "Отбить A" and labels.rows[0].progress == .5, "counter")
	_check(rig.pads[0].visible and rig.arcs[0].visible and rig.arcs[0].multimesh.visible_instance_count == 24, "half progress")
	await _capture("alarm")
	_case(Plan.BLOCK_A, goals.a, 0, 140)
	_check(rig._blocked == 0 and labels.rows[0].detail == "Пауза", "contested")
	await _capture("blocked")
	_view(Vector3(5,1.2,12.4), goals.b)
	_case(Plan.EXTRACT_B, goals.b, 1, 70)
	_check(rig._blocked == -1 and rig.pads[1].visible and labels.rows[0].site == 1, "gallery")
	await _capture("gallery")
	_status(Rules.ESCAPE, {"stage": Plan.DROPPED, "marks":[goals.a]})
	models.sync(run)
	_check(not models.visible and labels.rows.is_empty() and run.callouts.objectives().is_empty(), "malformed")
	run.arena.room_state.phase = Rules.RESULTS
	models.sync(run)
	run.callouts.sync()
	_check(not models._escape and labels.rows.is_empty(), "leave cleanup")
