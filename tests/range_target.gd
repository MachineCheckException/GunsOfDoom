extends SceneTree
const Drill = preload("res://logic/range_drill.gd")
const Target = preload("res://logic/range_target.gd")
const Runner = preload("res://logic/runner.gd")
const Zones = preload("res://logic/hit_zones.gd")
var target := Target.new()
var drill := Drill.new()
var failures := 0

func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL ", message)

func _initialize() -> void:
	root.add_child(target)
	target.bind(drill)

func _physics_process(_dt: float) -> bool:
	if target.get_physics_process_delta_time() <= 0:
		return false
	var space := target.get_world_3d().direct_space_state
	for shield in [0, 25, 50]:
		drill.configure(1, 10, shield, false)
		target.sync()
		var bbox := target._dummy.mesh.get_aabb()
		_check(absf(bbox.size.x - Zones.BODY_RADIUS*2) < .001, "incorrect torso")
		_check(absf(bbox.size.y - Runner.STANDING) < .001, "incorrect height")
		_check(target._tier == shield / 25, "incorrect shield")
	for i in range(Target.MAX_MARKS + 5):
		var aim := Vector3(0, 1.12, -10)
		var origin := Vector3(0, 1.6, 0)
		drill.fire(space, origin, PackedVector3Array([origin.direction_to(aim)]))
		drill.tick(.08)
		if i == 3:
			_check(target.history.size() == 4, "missing opening group")
			_check(target.history[2].w == 1 and target.history[3].w == 0, "opening count")
			# The headless dummy renderer returns zero for every GPU colour.
			if DisplayServer.get_name() != "headless":
				_check(target._marks.get_instance_color(0) != target._marks.get_instance_color(3), "unreadable group")
	_check(target.history.size() == Target.MAX_MARKS and target._next == 5, "unbounded mark count")
	_check(target._marks.visible_instance_count == Target.MAX_MARKS, "hidden entries")
	drill.configure(1, 5, 0, true)
	_check(target.history.is_empty() and target._marks.visible_instance_count == 0, "stale entries")
	drill.fire(space, Vector3(0, 1.6, 0), PackedVector3Array([Vector3.FORWARD]))
	var pos := target.history[0]
	_check(absf(pos.z - Zones.HEAD_RADIUS) < .001, "helmet surface")
	drill.tick(.43)
	target.sync()
	_check(target.position.x > .8 and target.history[0] == pos, "decal drift during motion")
	_check(target._forms.size() == 3 and target.get_child_count() == 2, "excessive draw objects")
	var offline := Target.new()
	root.add_child(offline)
	offline.bind(Drill.new(), false)
	_check(not offline._dummy and not offline._marks and not offline._spots, "graphics allocated without renderer")
	offline._drill.fire(space, Vector3(0, 1.6, 0), PackedVector3Array([Vector3.FORWARD]))
	_check(offline.history.size() == 1, "marks lost in collision-only run")
	offline.free()
	print("FAIL " if failures else "PASS ", "range target, errors=", failures)
	quit(1 if failures else 0)
	return true
