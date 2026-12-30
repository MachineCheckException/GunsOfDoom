extends "res://tests/range_session.gd"
## Toggle the physical panel with the production pointer recognizer.
const Wood = Session.Wood

func _physics_process(_dt: float) -> bool:
	if session.get_physics_process_delta_time() <= 0:
		return false
	match step:
		0:
			session.start(actor, interface, true)
		1:
			var start := actor.eye()
			var dirs := actor.shot_directions()
			session.fire(start,dirs)
			_check(session.drill.report.damage == 22, "wrong open damage")
			actor.position = Wood.RANGE
			_key(KEY_TAB)
			_tap(Sheet.WOOD)
			_check(session.drill.wood and session.wood and actor.position == Data.START, "enabled inside player")
			_check(session.drill.report.shots == 0, "combined exercises")
			_tap(Sheet.RESUME)
		2:
			var start := actor.eye()
			var dirs := actor.shot_directions()
			var ends := session.fire(start,dirs)
			_check(ends.size() == 1 and start.distance_to(ends[0]) > 9.5, "bullet stopped at board")
			_check(session.drill.report.last_damage == 11 and session.drill.hp == 89, "wrong body damage")
			_check(session.wood.visual.marks.visible_instance_count == 2, "missing entry or exit")
			_check(session.target.history.size() == 1, "target hit not recorded")
			var head := Vector3(0,Runner.STANDING - Zones.HEAD_RADIUS,-10)
			session.fire(start,PackedVector3Array([start.direction_to(head)]))
			_check(session.drill.report.last_damage == 28 and session.drill.hp == 61, "head damage")
			_key(KEY_TAB)
			_tap(Sheet.distance_box(0))
			_tap(Sheet.RETURN)
			session.fire(actor.eye(),actor.shot_directions())
			_check(session.drill.report.damage == 22 and session.wood.visual.marks.visible_instance_count == 0, "damage in front")
			_key(KEY_TAB)
			_tap(Sheet.distance_box(3))
			_check(session.drill.report.damage == 39, "lost covered report")
			_tap(Sheet.WOOD)
			_check(not session.wood and not session.drill.wood, "toggle stayed on")
			_check(session.drill.report.damage == 22, "lost open report")
			_tap(Sheet.RETURN)
		3:
			session.fire(actor.eye(),actor.shot_directions())
			_check(session.drill.report.damage == 44, "lingering collision")
			session.set_wood(true)
			session.restart()
			_check(session.wood and session.drill.wood and session.drill.report.damage == 0, "inconsistent restart")
			session.stop()
			_check(not session.active and not session.wood, "retained in Full")
			session.start(actor,interface,false)
			session.set_wood(true)
		4:
			session.fire(actor.eye(),actor.shot_directions())
			_check(not session.wood.visual and session.drill.report.damage == 11, "draw mode affected damage")
			session.stop()
			print("FAIL " if failures else "PASS ","range marked cover, pointer, holes, damage, reset errors=",failures)
			quit(1 if failures else 0)
			return true
	step += 1
	return false
