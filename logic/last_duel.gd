extends Node3D
## Short local reconstruction, immediate in quick play, delayed in charge rounds.
## The replay camera sees only the static map and one recorded rig.
const Actor = preload("res://logic/rival.gd")
const Runner = preload("res://logic/runner.gd")
const Rules = preload("res://logic/party_rules.gd")
const Phase = preload("res://logic/charge_match.gd").Phase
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
var _pending := {}
var _round := Vector3i.ZERO
var _deadline := 0

func _ready() -> void:
	_run = get_parent()
	set_process(false)
	camera.cull_mask = LAYER
	camera.fov = Runner.HIP_FOV
	camera.name = "LastEncounter"
	add_child(camera)

func _watching() -> bool:
	return _run.online and not _run.connecting and _run.mode == Mode.PLAY and _run.options.values.replay

func _allowed() -> bool:
	if not _watching():
		return false
	if not _deadline:
		return not _run.friends and _run.layout.arena == 0
	var state: Dictionary = _run.arena.room_state
	return _same_round(state) and _finished(state) and state.objective.until == _deadline

# Round results last five seconds. The match id, start tick and number of
# decided rounds distinguish rematches and consecutive rounds in one match.
static func _scope(state: Dictionary) -> Vector3i:
	return Vector3i(state.round_id, state.start_tick, state.red + state.yellow + int(state.objective.stage != Phase.RESULT))

func _same_round(state: Dictionary) -> bool:
	return _run.friends and state.get("phase") == Rules.LIVE and Rules.charge(state.rules) \
			and state.has("objective") and state.objective.stage != Phase.BUY and _scope(state) == _round

func _finished(state: Dictionary) -> bool:
	var status: Dictionary = state.objective
	return status.stage == Phase.RESULT and _run.local_slot >= 0 and status.out & (1 << _run.local_slot) \
			and status.until > maxi(state.tick, _run.arena._server_tick) + 10

func after_round(clip: Dictionary, state: Dictionary) -> void:
	if clip.is_empty() or not _watching() or clip.life != _run.life or not state.has("objective"):
		return
	stop()
	# Save the two recorded tracks only. No replay camera, target or process
	# while the round is live, even when the last teammate is eliminated.
	_pending = clip
	_round = _scope(state)
	room_update(state)

func room_update(state: Dictionary) -> void:
	if _deadline:
		if not _allowed():
			stop()
		return
	if _pending.is_empty():
		return
	if not _watching() or not _same_round(state) or _pending.life != _run.life:
		stop()
		return
	if state.objective.stage != Phase.RESULT:
		return
	if not _finished(state):
		stop()
		return
	_clip = _pending
	_pending = {}
	_deadline = state.objective.until
	_wait = 0.35
	set_process(true)

func prepare(clip: Dictionary) -> void:
	stop()
	if clip.is_empty() or not _allowed() or clip.life != _run.life:
		return
	_clip = clip
	_wait = 0.35
	set_process(true)

func stop() -> void:
	if not active and _pending.is_empty() and _clip.is_empty():
		return
	var resume := active and _deadline != 0
	set_process(false)
	_clip = {}
	_pending = {}
	_round = Vector3i.ZERO
	_deadline = 0
	active = false
	shot = false
	if _target:
		_target.hide()
	if resume:
		camera.transform = Transform3D.IDENTITY
		_target.transform = Transform3D.IDENTITY
	if _run and camera.current and _run.runner:
		_run.runner.camera.make_current()
	if resume and _run and _run.mode == Mode.PLAY:
		_run.spectator.sync(_run, _run._eliminated())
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
	if _run.layout.arena:
		# Terminal and Factory expose one static mesh. Never include a
		# changing actor, projectile or objective in the recording layer.
		var model = _run.layout._model
		if not is_instance_valid(model):
			stop()
			return
		map = model.get_node(model.geometry) as MeshInstance3D
	if _deadline:
		_run.spectator.stop()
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
		if _run.runner.hp > 0 or (not _deadline and _run.respawn <= 0.0):
			_wait -= delta
			if _wait <= 0:
				stop()
			return
		if not _deadline and _run.respawn < 0.9:
			stop()
			return
		_begin()
	if _run.runner.hp > 0 or (not _deadline and _run.respawn < 0.42) or not camera.current:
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
	_target._remote.peek = lerpf(a.get("peek", 0.0), b.get("peek", 0.0), mix)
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
