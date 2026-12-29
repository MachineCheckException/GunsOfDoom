extends SceneTree
## Deterministic effect lifetimes and visibility, independent of the HUD.
const Sparks = preload("res://logic/sparks.gd")
const Trails = preload("res://logic/tracers.gd")

class Stage extends Node3D:
	var combat := {"sparks": Sparks.new()}

	func trace(start: Vector3, end: Vector3) -> Dictionary:
		# A wall at the reported endpoint of the shot.
		return {"position": end - start.direction_to(end) * 0.06, "normal": Vector3.BACK}

var stage := Stage.new()
var sparks: Sparks = stage.combat.sparks
var camera := Camera3D.new()
var trails := Trails.new()
var failed := false

func _initialize() -> void:
	root.add_child(stage)
	stage.add_child(camera)
	stage.add_child(sparks)
	stage.add_child(trails)
	camera.fov = 65
	camera.near = 0.028
	_run.call_deferred()

func _check(ok: bool, message: String) -> void:
	if not ok:
		printerr("FAIL ", message)
		failed = true

func _particles() -> void:
	sparks.reset()
	for tick in 180:
		if tick == 6 or tick == 71:
			sparks.spray(Vector3.ZERO, Sparks.LIMIT + 9, Color.WHITE)
		if tick % 5 == 0:
			sparks.spray(Vector3.UP, 27, Color.ORANGE, 0.88)
		# An expiring particle contributes one last small cube during this tick.
		var live := 0
		for life in sparks._life:
			live += int(life > 0)
		sparks.tick(1.0 / 70)
		_check(sparks.multimesh.visible_instance_count == live, "ring wrap or expired particle")
	sparks.tick(0.5)
	sparks.tick(0.01)
	_check(sparks.multimesh.visible_instance_count == 0, "last frame not cleared")

func _remote() -> void:
	var start := Vector3(32, 0, -6)
	var stop := start + Vector3.FORWARD * 10
	trails.launch(start, start, PackedVector3Array([stop]), 1, false)
	var held := trails.rounds[0]
	trails.tick(0.015, camera)
	_check(trails.mesh.get_surface_count() == 0 and held.age > 0, "offscreen motion")
	camera.look_at(start + Vector3.FORWARD * 4)
	trails.tick(0.01, camera)
	_check(trails.mesh.get_surface_count() == 1, "round lost after turning camera")
	camera.rotation = Vector3.ZERO
	trails.tick(0.035, camera)
	sparks.tick(0.01)
	_check(trails.mesh.get_surface_count() == 0 and trails.impacts == 1, "hidden impact")
	_check(sparks.multimesh.visible_instance_count == 8, "hidden impact sparks")
	trails.tick(0.25, camera)
	# Opposite endpoints can both be offscreen while the segment crosses the view.
	var left := Vector3(-8, 0, -3)
	trails.launch(left, left, PackedVector3Array([Vector3(8, 0, -3)]), 1, false)
	trails.tick(0.062, camera)
	_check(trails.mesh.get_surface_count() == 1, "crossing tracer clipped")
	_check(held.impact and held.stop.is_equal_approx(stop), "retained round mutated")
	trails.tick(0.25, camera)
	# Clip conservatively when the centre is outside but the glow overlaps the edge.
	var edge := camera.get_frustum()[4]
	var tip := Vector3(5 * edge.normal.z / edge.normal.x + 0.03, 0, -5)
	trails.launch(tip, tip, PackedVector3Array([tip + Vector3.UP]), 1, false)
	trails.tick(0.015, camera)
	_check(trails.mesh.get_surface_count() == 1, "edge glow clipped")
	_check(not trails.rounds[0].impact, "stale impact state")

func _run() -> void:
	await physics_frame
	_particles()
	_remote()
	trails.reset()
	sparks.reset()
	_check(trails.rounds.is_empty() and trails.impacts == 0 and trails.mesh.get_surface_count() == 0, "reset")
	if not failed:
		print("PASS: spark ring, lifetime, offscreen impacts, camera turn, crossing and edge glow")
	quit(1 if failed else 0)
