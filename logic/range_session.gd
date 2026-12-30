extends Node3D
## A self-contained, offline exercise inside the regular first-person scene.
## The host owns the running game, the armory, the camera and hit feedback.
const FirstPerson = preload("res://logic/first_person.gd")
const Runner = preload("res://logic/runner.gd")
const Rules = preload("res://logic/ballistics.gd")
const Zones = preload("res://logic/hit_zones.gd")
const Detail = preload("res://logic/arena_detail.gd")
const Data = preload("res://logic/arena_range.gd")
const Drill = preload("res://logic/range_drill.gd")
const Target = preload("res://logic/range_target.gd")
const RangePanel = preload("res://logic/range_panel.gd")
const MASK := Data.MASK
const Wood = Drill.Wood

signal armory_requested
signal impact(amount: int, zone: int, shield: int, lethal: bool)

var active := false
var playing := false
var drill: Drill
var target: Target
var wood: Wood
var panel: RangePanel
var projectiles
var _draw_effects := false
var _host: FirstPerson
var _runner: Runner
var _structure: StaticBody3D
var _saved_mask := 1
var _saved_environment: Environment
var _lighting: Environment
var _world: World3D
var _previous_distance := Data.DEFAULT_DISTANCE
var _gallery: Detail
var _quality := 1

func set_quality(level: int) -> void:
	_quality = level
	if _gallery:
		_gallery.set_quality(level)

func start(runner: Runner, interface: CanvasLayer, draw := true) -> void:
	if active:
		stop()
	_host = get_parent() as FirstPerson
	_runner = runner
	_draw_effects = draw
	_saved_mask = runner.collision_mask
	_world = get_world_3d()
	_previous_distance = Data.DEFAULT_DISTANCE
	_structure = (load("res://art/range/structure.tscn") as PackedScene).instantiate()
	_structure.collision_layer = MASK
	if draw:
		_gallery = (load("res://scenes/range.tscn") as PackedScene).instantiate()
		_gallery.set_quality(_quality)
		_structure.add_child(_gallery)
		_saved_environment = _world.environment
		_lighting = _gallery.get_meta("environment")
		_world.environment = _lighting
	add_child(_structure)
	drill = Drill.new()
	drill.impact.connect(_impact)
	target = Target.new()
	target.name = "PracticeTarget"
	_structure.add_child(target)
	target.bind(drill, draw)
	panel = RangePanel.new()
	panel.name = "RangeSheet"
	interface.add_child(panel)
	panel.bind(drill, target, _host != null and _host.mobile)
	panel.requested.connect(_action)
	active = true
	runner.world_mask(MASK)
	restart()
	set_playing(true)

func _impact(amount: int, zone: int, shield: int, lethal: bool) -> void:
	impact.emit(amount, zone, shield, lethal)
	if panel:
		_readout()

func restart() -> void:
	if not active:
		return
	var current := drill.weapon
	_runner.reset_inventory(true)
	_runner.weapon = current
	_runner.reset(Data.START)
	drill.reset(true)
	_return_to_line()

func _return_to_line() -> void:
	_runner.position = Data.START
	_runner.velocity = Vector3.ZERO
	_runner.yaw = -PI * .5
	_runner.pitch = Data.pitch(drill.metres, _runner.eye().y)
	_runner.update_camera()
	_readout()

func _release_world() -> void:
	if _world and _lighting and _world.environment == _lighting:
		_world.environment = _saved_environment
	if is_instance_valid(_runner):
		_runner.world_mask(_saved_mask)
	_runner = null
	_saved_environment = null
	_lighting = null
	_gallery = null
	_world = null
	_host = null
	wood = null
	projectiles = null
	_draw_effects = false
	if is_instance_valid(panel):
		panel.hide()
		panel.queue_free()
	panel = null

func stop() -> void:
	if not active:
		return
	active = false
	playing = false
	_release_world()
	if is_instance_valid(_structure):
		remove_child(_structure)
		_structure.queue_free()
	_structure = null
	drill = null
	target = null

func _exit_tree() -> void:
	if active:
		_release_world()
		active = false
		playing = false

func set_playing(value: bool) -> void:
	if not active:
		return
	playing = value
	panel.display(value, not value and _host != null and _host.mode == FirstPerson.Mode.MAP)

func _sheet(open: bool) -> void:
	if _host:
		_host.change_mode(FirstPerson.Mode.MAP if open else FirstPerson.Mode.PLAY)
	playing = not open
	panel.display(playing, open)

func _action(code: int) -> void:
	if not active:
		return
	match code:
		RangePanel.Action.OPEN:
			_sheet(true)
		RangePanel.Action.ARMORY:
			if panel.detailed:
				_sheet(false)
			armory_requested.emit()
		RangePanel.Action.CLOSE:
			_sheet(false)
		RangePanel.Action.SLIDE:
			drill.configure(drill.weapon, drill.metres, drill.shield, not drill.moving)
		RangePanel.Action.WOOD:
			set_wood(not drill.wood)
		RangePanel.Action.CLEAR:
			drill.reset()
		RangePanel.Action.RETURN:
			_return_to_line()
			_sheet(false)
		_:
			if code in Data.DISTANCES:
				drill.configure(drill.weapon, code, drill.shield, drill.moving)
			elif code - RangePanel.SHIELD in Data.SHIELDS:
				drill.configure(drill.weapon, drill.metres, code - RangePanel.SHIELD, drill.moving)
	_readout()

func set_wood(enabled: bool) -> void:
	if not active or drill.wood == enabled:
		return
	if enabled:
		# Do not create a solid panel around a player who walked off the line.
		var gap := (_runner.position - Wood.RANGE).abs()
		if gap.x <= Wood.HALF.x + Wood.POST.x + Runner.RADIUS and gap.z <= Wood.POST.z*.5 + Runner.RADIUS:
			_return_to_line()
		wood = Wood.mount(_structure, Wood.RANGE, 0, MASK, _draw_effects)
		if wood.visual:
			wood.sound = _host.sound if _host else null
			drill.changed.connect(wood.visual.clear)
	else:
		if wood.visual:
			drill.changed.disconnect(wood.visual.clear)
		_structure.remove_child(wood)
		wood.queue_free()
		wood = null
	drill.set_wood(enabled)
	_readout()

func handle(event: InputEvent) -> bool:
	return active and panel.handle(event)

func _measured() -> int:
	var delta := target.position - _runner.position
	return roundi(Vector2(delta.x, delta.z).length())

func _readout() -> void:
	panel.measured = _measured()
	panel.queue_redraw()

func _weapon() -> void:
	if drill.weapon == _runner.weapon:
		return
	var next := drill.metres
	if _runner.weapon == Rules.BLADE:
		_previous_distance = next
		next = 1
	elif drill.weapon == Rules.BLADE and next == 1:
		next = _previous_distance
	drill.configure(_runner.weapon, next, drill.shield, drill.moving)
	_readout()

func tick(delta: float) -> void:
	if not active or not playing:
		return
	_weapon()
	if drill.ordnance.active():
		var p := _runner.position
		drill.observer = Vector4(p.x,p.y,p.z,Runner.CROUCHED if _runner.crouched else Runner.STANDING)
		drill.looking = -_runner.camera.global_basis.z
	drill.tick(delta)
	target.sync()
	if projectiles:
		projectiles.tick(delta)
	if panel.measured != _measured():
		_readout()

func distance(origin: Vector3, dir: Vector3, reach: float) -> float:
	if not active:
		return reach
	var p := drill.target
	var hit := Zones.intersect(origin, dir, Vector4(p.x, p.y, p.z, Runner.STANDING))
	return minf(reach, hit.x) if hit.x >= 0 else reach

func _bind_flight() -> void:
	if projectiles or not _draw_effects:
		return
	projectiles = load("res://logic/ordnance_view.gd").new()
	_structure.add_child(projectiles)
	projectiles.mask = MASK
	projectiles.soft_flash = _runner.soft_flash
	projectiles.bind(_host.sound if _host else null, _runner.camera, panel.get_parent())
	drill.ordnance.event.connect(projectiles.show_event)
	drill.ordnance.blinded.connect(_flash)
	drill.changed.connect(projectiles.clear)

func _flash(slot: int, ticks: int) -> void:
	if slot == 0 and projectiles:
		projectiles.flash(ticks)

func flight_view() -> Node3D:
	if not active:
		return null
	_bind_flight()
	return projectiles

func use_gear(kind: int) -> bool:
	if not active or not playing or kind not in Drill.THROWABLE or _runner.hp <= 0:
		return false
	_weapon()
	_bind_flight()
	var eye := _runner.camera
	var ok := drill.throw_item(kind,_world.direct_space_state,eye.global_position,-eye.global_basis.z)
	if ok:
		_readout()
	return ok

func fire(origin: Vector3, rays: PackedVector3Array) -> PackedVector3Array:
	if not active or not playing:
		return PackedVector3Array()
	_weapon()
	if _runner.weapon in [Rules.BOLT,Rules.HAMMER]:
		_bind_flight()
	var ends := drill.fire(_world.direct_space_state, origin, rays)
	if wood:
		wood.volley(origin, ends, drill.weapon)
	target.sync()
	_readout()
	return ends
