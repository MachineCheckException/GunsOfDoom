extends Node3D
## Local walk-through of the actual editor geometry. Uses the normal player,
## rate of fire, recoil, ammunition, first-person model, tracer and impacts.
const Yard = preload("res://tools/forge/yard.gd")
const Doc = Yard.Doc
const Routes = Yard.Routes
const Runner = preload("res://logic/runner.gd")
const Rig = preload("res://logic/view_weapon.gd")
const Combat = preload("res://logic/combat.gd")
const Trails = preload("res://logic/tracers.gd")
const Model = preload("res://scenes/player.tscn")
const Command = Runner.Command
const DT := 1.0 / 70.0
var runner: Runner
var hands := Rig.new()
var sound := Runner.Sound.new()
var combat := Combat.new()
var trails := Trails.new()
var site: Yard
var started := false
var starts: Array[Vector2i] = []
var slot := 0
var team := 0
var total := 0
var target_hits: Dictionary[Vector2i, int] = {}
var feedback := 0
var elapsed := 0.0
var _document: Doc

func _ready() -> void:
	var model := Model.instantiate()
	model.set_script(Runner)
	runner = model
	runner.name = "Player"
	add_child(runner)
	runner.world_mask(Yard.Structure.MASK)
	runner.camera.add_child(hands)
	sound.name = "Sound"
	sound.muted = DisplayServer.get_name() == "headless" or AudioServer.get_driver_name() == "Dummy"
	add_child(sound)
	combat.practice = true
	var sparks := Combat.Sparks.new()
	sparks.name = "Sparks"
	combat.add_child(sparks)
	add_child(combat)
	add_child(trails)
	runner.camera.clear_current()
	hide()

func begin(yard: Yard, doc: Doc, start: Vector2i) -> bool:
	var checked := Routes.new()
	checked.assess(doc, start)
	if not checked.playable() or checked.source != start:
		return false
	site = yard
	_document = doc
	starts = checked.red + checked.yellow
	total = checked.targets.size()
	target_hits.clear()
	started = true
	site.horizon.show()
	site.guide.hide()
	show()
	runner.camera.make_current()
	spawn(starts.find(start))
	return true

func spawn(index: int) -> void:
	if not started:
		return
	slot = posmod(index, starts.size())
	var routes := Routes.new()
	routes.assess(_document, starts[slot])
	team = int(_document.tile(starts[slot]) == Doc.YELLOW)
	var path := routes.path()
	var at := Doc.center(starts[slot]) + Vector3.UP * .005
	runner.reset_inventory(true)
	runner.equip_fixed(1, false)
	runner.reset(at)
	var d := Doc.center(path[1]) - at
	runner.yaw = _facing(at, d.normalized())
	runner.pitch = -.03
	feedback = 0
	elapsed = 0.0
	sound.stop_all()
	combat.reset()
	trails.reset()
	_pose()

func _facing(start: Vector3, onward: Vector3) -> float:
	# A shortest route may turn immediately after spawning. Prefer an open
	# lane in the same general direction over looking into a nearby wall.
	var best := -INF
	var angle := 0.0
	for i in 64:
		var candidate := TAU * i / 64.0
		var forward := Vector3(cos(candidate), 0.0, sin(candidate))
		var eye := start + Vector3.UP * 1.47
		var hit := site.field.trace(eye, eye + forward * 60)
		var distance := eye.distance_to(hit.get("position", eye + forward * 60))
		var score := minf(16.0, distance) + 2.5 * forward.dot(onward) - 1.8 * forward.dot(start.normalized())
		if site.field.target(hit) != Routes.NONE:
			score += 2.5
		if score > best:
			best = score
			angle = candidate
	return angle

func _pose() -> void:
	runner.update_camera()
	hands.pose(runner, elapsed, 0, team)

func trace(origin: Vector3, end: Vector3) -> Dictionary:
	return site.field.trace(origin, end)

func discharge() -> void:
	var at := runner.shot_origin()
	var origin := hands.muzzle_position(runner.ammo())
	var ends := PackedVector3Array()
	for direction in runner.shot_directions():
		var end := at + direction * Runner.Ballistics.shot_range(runner.weapon)
		var hit := trace(at, end)
		if not hit.is_empty():
			end = hit.position
			var goal := site.field.target(hit)
			if goal != Routes.NONE:
				target_hits[goal] = target_hits.get(goal, 0) + 1
				combat.hits += 1
				feedback = 10
				sound.confirm_hit(false, false, false)
		ends.append(end)
	trails.launch(origin, at, ends, runner.weapon, true)
	runner.kick_weapon()

func tick(cmd: Command) -> void:
	if not started:
		return
	elapsed += DT
	feedback = maxi(0, feedback - 1)
	runner.run_tick(cmd, DT, sound)
	_pose()
	if runner.wants_shot(cmd.shoot):
		combat.shoot()
		_pose()
	trails.tick(DT, runner.camera)
	combat.sparks.tick(DT)
	if runner.position.y < -2 or not Doc.inside(Doc.coordinate(runner.position)):
		spawn(slot)

func stop() -> void:
	if not started:
		return
	started = false
	sound.stop_all()
	trails.reset()
	combat.reset()
	site.horizon.hide()
	site.guide.show()
	site.view.make_current()
	hide()
	starts.clear()
	_document = null
	site = null
