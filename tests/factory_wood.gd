extends SceneTree
## Exercise the same mounted obstacle on the client and the server.
const Layout = preload("res://logic/arena_layout.gd")
const Runner = Layout.Runner
const Wood = Layout.Wood
var layout := Layout.new()
var checks := 0
var errors := 0
var sweep := PhysicsShapeQueryParameters3D.new()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		errors += 1
		push_error(label)

func _pass(space: PhysicsDirectSpaceState3D, a: Vector3, b: Vector3) -> bool:
	sweep.transform.origin = a + Vector3.UP * (Runner.STANDING * .5 + .01)
	sweep.motion = b - a
	var fraction := space.cast_motion(sweep)
	return fraction[0] == 1

func _initialize() -> void:
	root.add_child(layout)
	var hull := CylinderShape3D.new()
	hull.radius = Runner.RADIUS
	hull.height = Runner.STANDING
	sweep.shape = hull
	sweep.collision_mask = Layout.mask(Layout.FACTORY)
	for draw in [false,true]:
		layout.configure(Layout.FACTORY,draw)
		await physics_frame
		var board := layout.wood
		_check(board != null and is_instance_valid(board.visual) == draw, "missing or unexpected artwork")
		var space := layout.get_world_3d().direct_space_state
		var west := Wood.FACTORY + Vector3.LEFT * 1.14
		var east := Wood.FACTORY + Vector3.RIGHT * 1.14
		for side in [-1,1]:
			var a := west if side == -1 else east
			var b := east if side == -1 else west
			_check(not _pass(space,a,b), "crossed panel")
			for offset: float in [-1.96,1.96]:
				var c := a + Vector3.BACK * offset
				var d := b + Vector3.BACK * offset
				_check(_pass(space,a,c) and _pass(space,c,d) and _pass(space,d,b), "no side path")
			for y: float in [.23,1.0,1.62,2.1]:
				var ray := PhysicsRayQueryParameters3D.create(a + Vector3.UP*y,b + Vector3.UP*y,sweep.collision_mask)
				_check(space.intersect_ray(ray).get("collider") == board, "missing solid face")
				var shot := Wood.trace(space,ray,1)
				_check(shot.get("position") == ray.to and shot.has("wood"), "bullet did not pass")
				_check(Wood.damage(shot,1.6,22) == 11, "incorrect damage")
				if draw:
					_check(board.volley(ray.from,PackedVector3Array([ray.to]),1) == 1, "missing cue")
			if draw:
				_check(board.visual.marks.visible_instance_count == 8, "one mark per surface")
				board.visual.clear()
		layout.configure(Layout.FULL,false)
		await process_frame
		await process_frame
		_check(not layout.wood and not is_instance_valid(board), "retained collider in Full")
	print("FAIL " if errors else "PASS ", "factory wood checks=",checks," errors=",errors)
	quit(1 if errors else 0)
