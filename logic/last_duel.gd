extends Node3D
## Short local reconstruction in quick play. The replay camera sees only
## the static map and one recorded rig, never the active match's actors.
const Actor = preload("res://logic/rival.gd")
const Runner = preload("res://logic/runner.gd")
const Mode = preload("res://logic/first_person.gd").Mode
const LAYER := 1 << 19
const HZ := 70.0
const REST := 0.18
var camera := Camera3D.new()
var active := false
var shot := false
var _target: Actor
var _run
var _clip := {}
var _age := 0.0
var _index := 0
var _wait := 0.0

func _ready() -> void:
	_run = get_parent()
	set_process(false)
	camera.cull_mask = LAYER
	camera.fov = Runner.HIP_FOV
	camera.name = "LastEncounter"
	add_child(camera)

func _allowed() -> bool:
	return _run.online and not _run.friends and not _run.connecting and _run.mode == Mode.PLAY \
			and _run.options.values.replay and _run.layout.arena == 0

func prepare(clip: Dictionary) -> void:
	stop()
	if clip.is_empty() or not _allowed() or clip.life != _run.life:
		return
	_clip = clip
	_wait = 0.35
	set_process(true)

func stop() -> void:
	set_process(false)
	_clip = {}
	active = false
	shot = false
	if _target:
		_target.hide()
	if _run and camera.current and _run.runner:
		_run.runner.camera.make_current()
	if _run and _run.hud:
		_run.hud.queue_redraw()

func handle(event: InputEvent) -> bool:
	if not active:
		return false
	var skip: bool = event is InputEventScreenTouch and event.pressed and not event.canceled
	skip = skip or (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT)
	skip = skip or (event is InputEventKey and event.pressed and not event.echo \
			and (event.keycode in [KEY_SPACE, KEY_ENTER] or event.physical_keycode in [KEY_SPACE, KEY_ENTER]))
	if skip:
		stop()
	return skip

func _begin() -> void:
	var map := _run.get_node("DustII/Courtyards") as MeshInstance3D
	map.layers |= LAYER
	camera.near = _run.runner.camera.near
	camera.far = _run.runner.camera.far
	camera.make_current()
	if not _target:
		_target = Actor.new()
		_target.name = "Recording"
		add_child(_target)
	_target.begin_recording(_run.local_slot, _run.local_team if _run.team_mode else -1, _clip.frames.front().gun)
	_isolate()
	_age = 0.0
	_index = 0
	active = true
	_run.hud.queue_redraw()

func _isolate() -> void:
	for model: VisualInstance3D in _target.find_children("*", "VisualInstance3D", true, false):
		model.layers = LAYER

func _process(delta: float) -> void:
	if _clip.is_empty() or not _allowed() or _run.life != _clip.life:
		stop()
		return
	if not active:
		# HURT and FRAG can precede the snapshot that confirms the death.
		if _run.runner.hp > 0 or _run.respawn <= 0.0:
			_wait -= delta
			if _wait <= 0:
				stop()
			return
		if _run.respawn < 0.9:
			stop()
			return
		_begin()
	if _run.runner.hp > 0 or _run.respawn < 0.42 or not camera.current:
		stop()
		return
	_age += delta
	if _age > (_clip.end - _clip.start) / HZ + REST:
		stop()
		return
	var stamp := minf(_clip.end, _clip.start + _age * HZ)
	var frames: Array = _clip.frames
	while _index + 2 < frames.size() and frames[_index + 1].at <= stamp:
		_index += 1
	var a: Dictionary = frames[_index]
	var b: Dictionary = frames[_index + 1]
	var span := float(b.at - a.at)
	var mix := clampf((stamp - a.at) / span, 0.0, 1.0)
	var eyes: Vector3 = a.eyes.lerp(b.eyes, mix)
	var finish := smoothstep(_clip.end - 6, _clip.end, stamp)
	camera.global_position = eyes.lerp(_clip.origin, finish)
	camera.rotation = Vector3(lerpf(a.pitch, b.pitch, mix), -PI / 2 - lerp_angle(a.yaw, b.yaw, mix), 0)
	_target.global_position = a.position.lerp(b.position, mix)
	_target._duck = lerpf(a.low, b.low, mix)
	if _target.weapon != a.gun:
		_target._show_weapon(a.gun)
		_isolate()
	_target._pose((b.position - a.position) * (HZ / span), lerp_angle(a.heading, b.heading, mix),
			lerpf(a.tilt, b.tilt, mix), delta)
	_target._floor()
	var flash := false
	for tick in _clip.shots:
		if stamp >= tick and stamp - tick < 3.0:
			flash = true
			break
	if flash != shot:
		shot = flash
		_run.hud.queue_redraw()
