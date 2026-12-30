extends SceneTree
## Inspect the baked range with Dust still live on layer 1.
const RangeData = preload("res://logic/arena_range.gd")
const Runner = preload("res://logic/runner.gd")
const Sound = preload("res://logic/sound.gd")
const Command = preload("res://logic/controls.gd")
const PLAYER = preload("res://scenes/player.tscn")
var actor: Runner
var sound := Sound.new()
var failures := 0
var beams := 0

func _initialize() -> void:
	var dust := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = preload("res://art/dust_ii/collision.res")
	dust.add_child(shape)
	root.add_child(dust)
	var range_map := preload("res://art/range/structure.tscn").instantiate()
	range_map.collision_layer = RangeData.MASK
	root.add_child(range_map)
	sound.muted = true
	root.add_child(sound)
	var node := PLAYER.instantiate()
	node.set_script(Runner)
	root.add_child(node)
	actor = node
	actor.world_mask.call_deferred(RangeData.MASK)

func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL ", message)

func _physics_process(_dt: float) -> bool:
	if actor.get_physics_process_delta_time() <= 0:
		return false
	var space := actor.get_world_3d().direct_space_state
	var ray := PhysicsRayQueryParameters3D.new()
	ray.collision_mask = RangeData.MASK
	for metres in RangeData.DISTANCES:
		var rest := RangeData.position(metres, 0, false)
		_check(rest == Vector3(0, 0, -metres), "misaligned distance")
		for i in range(-10, 11):
			var t := i * RangeData.SWEEP / RangeData.SPEED / 10.0
			var moving := RangeData.position(metres, t, true)
			_check(absf(moving.x - RangeData.SWEEP * i * .1) < .001, "rail out of line")
			ray.from = moving + Vector3.UP * .12
			ray.to = moving - Vector3.UP * .12
			_check(not space.intersect_ray(ray).is_empty(), "rail without floor")
			for stance in [Runner.EYE, Runner.LOW_EYE]:
				ray.from = RangeData.START + Vector3.UP * float(stance)
				for h in [.36, RangeData.TORSO, 1.60]:
					ray.to = moving + Vector3.UP * float(h)
					_check(space.intersect_ray(ray).is_empty(), "blocked sightline at %s" % moving)
					beams += 1
	ray.from = Vector3(-5.3, 1.24, .77)
	ray.to = Vector3(-2, 1.24, .77)
	_check(not space.intersect_ray(ray).is_empty(), "no cover in next booth")
	ray.collision_mask = 1
	_check(space.intersect_ray(ray).is_empty(), "range cover leaks into Dust")
	for side in [-1, 1]:
		var cmd := Command.new()
		cmd.sprint = true
		cmd.move.x = 1
		actor.reset(RangeData.START)
		actor.yaw = 0 if side > 0 else PI
		for i in 66:
			actor.run_tick(cmd, 1.0 / 70.0, sound)
		_check(absf(actor.position.x - 2.945 * side) < .08, "invalid strafe limit")
		actor.reset(RangeData.START)
		actor.yaw = side * PI * .5
		for i in 510:
			actor.run_tick(cmd, 1.0 / 70.0, sound)
		var end := -44.285 if side < 0 else 5.275
		_check(absf(actor.position.z - end) < .08, "open wall at %s" % actor.position)
	print("FAIL " if failures else "PASS ", "range firing lines=", beams, " errors=", failures)
	quit(1 if failures else 0)
	return true
