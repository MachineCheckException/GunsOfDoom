extends "res://tests/objective_models.gd"
## Check the visible wall against authoritative metre and tick values, even
## when the room packet does not change during the closing animation.
const Zone = Models.Zone

func _run() -> void:
	_setup()
	await physics_frame
	var room := {"phase": Rules.LIVE, "rules": Rules.preset(Rules.ROYALE)}
	run.arena.room_state = room
	var identity := 0
	var zone := Zone.new()
	for route in Zone.ROUTES.size():
		for phase in Zone.ROUNDS:
			var plan := Zone.plan(route, phase, 100)
			room.objective = Packet.unpack(Packet.pack({"objective": plan})).objective
			for seconds in [Zone.MOVE[phase] + 1, Zone.MOVE[phase] / 2, 1]:
				var now: int = plan.until - seconds * Zone.HZ
				zone.sample(plan, now)
				run.arena._server_tick = now
				models.sync(run)
				var ring := models._ring
				if not identity:
					identity = ring.get_instance_id()
					_check(ring.mesh.get_faces().size() == 128 * 6, "open cylinder")
					_check(ring.find_children("*", "CollisionObject3D", true, false).is_empty(), "solid barrier")
					_check(ring.mesh.material.shader == Models.BOUNDARY, "missing shader")
				_check(ring.is_visible_in_tree() and models.get_child_count() == 1, "one visible rim")
				_check(identity == ring.get_instance_id(), "mesh rebuilt")
				_check(Zone.flat(ring.position).distance_to(Zone.flat(zone.center)) < .02, "wire centre drift")
				_check(ring.scale.is_equal_approx(Vector3(zone.radius, 1, zone.radius)), "wrong radius")
				if route == 0 and phase == 2 and seconds == 1:
					camera.position = ring.position + Vector3(4, 1.2, 0)
					camera.look_at(ring.position + Vector3.UP)
					await _shoot("boundary")
	run.arena._server_tick = room.objective.until
	models.sync(run)
	_check(not models.visible, "no singular scale at collapse")
	run.arena._server_tick -= Zone.HZ
	for marks in [[], [Vector3.ZERO], [Vector3.INF, Vector3.ONE], [Vector3.ZERO, Vector3.ONE * 190]]:
		room.objective.marks = marks
		models.sync(run)
		_check(not models.visible, "invalid marks")
	room.objective = Zone.plan(3, 2, 100)
	run.spectator.active = true
	models.sync(run)
	_check(models.visible, "boundary persists for spectators")
	room.phase = Rules.RESULTS
	models.sync(run)
	await process_frame
	_check(models.get_child_count() == 0 and models._ring == null, "cleanup")
	_show(Rules.FLAGS, 0, [RED, GOLD, RED, GOLD])
	_check(models.visible and models._ring == null and models._flags.size() == 2, "race to teams")
	models.clear()
	if not failures:
		print("PASS ROYALE WALL checks=", checks, " gpu=", gpu, " pictures=", pictures)
	quit(1 if failures else 0)
