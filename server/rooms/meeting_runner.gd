extends "res://logic/arena_link.gd"
## A headless seat. Follow a surveyed lane and press the same controls as a
## player. Everything comes from the current received view or the static map.
const Layout = preload("res://logic/arena_layout.gd")
var body := Runner.new()
var layout: Layout
var last := {}
var roster := []
var shots := 0
var hits := 0
var frames := 0
var acknowledged := false
var playing := false
var fault := ""
var outage := false
var recovered := PackedByteArray()
var entrance := Vector3.ZERO
var distance := 0.0
var number := 0
var port := 0
var nick := ""
var _path := PackedVector2Array()
var _aim := 0
var _target := -1
var _checkpoint := Vector2.INF
var _stalled := 0
var _retry := 0
var _reposition := 0
var _ray := PhysicsRayQueryParameters3D.new()

func _ready() -> void:
	super._ready()
	lost.connect(func(error):
		if outage and not interrupted.is_empty():
			recovered = interrupted.duplicate()
		else:
			fault = error)
	snapshot.connect(_sample)
	volley.connect(func(who, _from, _ends, gun, parity):
		var paired: bool = gun in [Wire.Ballistics.TWIN, Wire.Ballistics.DOUBLE]
		if (paired and parity not in [0, 1]) or (not paired and parity != -1):
			fault = "invalid volley parity"
		if who == _slot:
			shots += 1)
	hurt.connect(func(_victim, attacker, _damage, _from):
		if attacker == _slot:
			hits += 1)

func _exit_tree() -> void:
	body.free()
	super._exit_tree()

func phase() -> int:
	return room_state.get("phase", -1)

func reset_match() -> void:
	roster.clear()
	last.clear()
	shots = 0
	hits = 0
	frames = 0
	acknowledged = false
	distance = 0.0

func _sample(states: Array) -> void:
	roster = states
	frames += 1
	for state: Dictionary in roster:
		if state.slot != _slot:
			continue
		if last.is_empty() or state.life != last.life:
			entrance = state.position
			_route()
		elif state.weapon != last.weapon:
			_aim = 0
		distance = maxf(distance, state.position.distance_to(entrance))
		acknowledged = acknowledged or state.ack > 0
		reconcile(body, state)
		last = state
		return

func _route() -> void:
	_aim = 0
	_target = -1
	_checkpoint = Vector2.INF
	_stalled = 0
	_retry = 0
	_reposition = 0
	_ray.collision_mask = Layout.mask(layout.arena)
	var nearest := INF
	var spawn := 0
	for i in Layout.DATA[layout.arena].SPAWNS.size():
		var d := entrance.distance_squared_to(layout.feet(i))
		if d < nearest:
			nearest = d
			spawn = i
	_path.clear()
	for p: Vector2 in layout.route(spawn, 0):
		_path.append(Vector2(p.x, -p.y) / Layout.UNITS)

func _visible() -> Dictionary:
	_ray.from = last.position + Vector3.UP * Runner.EYE
	var best := {}
	var closest := 34.0
	for other: Dictionary in roster:
		if other.hp <= 0 or other.slot == _slot or (_team >= 0 and other.team == _team):
			continue
		_ray.to = other.position + Vector3.UP * Runner.EYE
		var d := _ray.from.distance_to(_ray.to)
		if d >= closest or d < 0.3:
			continue
		if layout.get_world_3d().direct_space_state.intersect_ray(_ray).is_empty():
			closest = d
			best = other
	return best

func _advance(cmd: Command) -> void:
	var here := Vector2(last.position.x, last.position.z)
	while not _path.is_empty() and _path[0].distance_to(here) < 0.28:
		_path.remove_at(0)
	if _path.is_empty():
		# Never wait inside the other team's exit. Move back along the
		# same lane when a respawning opponent takes a different door.
		var line: Array = Layout.DATA[layout.arena].LANES[0]
		var a := Vector2(line[0].x, -line[0].y) / Layout.UNITS
		var b := Vector2(line[-1].x, -line[-1].y) / Layout.UNITS
		_path.append(a if here.distance_to(a) >= here.distance_to(b) else b)
	var diff := _path[0] - here
	body.yaw = diff.angle()
	body.pitch = 0
	cmd.move.x = minf(1.0, diff.length() * 1.2)
	cmd.sprint = diff.length() > 1.5
	# Snapshot delay can leave a shoulder against a corner. Briefly
	# sidestep in alternate directions if walking no longer makes progress.
	if _checkpoint.distance_to(here) > 0.45:
		_checkpoint = here
		_stalled = 0
	_stalled += 1
	if _stalled >= 45:
		if _stalled == 45:
			_retry += 1
		cmd.sprint = false
		cmd.move = Vector2(-0.2, 1.0 if _retry % 2 == 0 else -1.0)
		if _stalled >= 57:
			_stalled = 0

func _engage(cmd: Command, other: Dictionary) -> void:
	if _target != other.slot:
		_target = other.slot
		_aim = 0
	var d: Vector3 = other.position - last.position
	var flat := Vector2(d.x, d.z)
	body.yaw = flat.angle()
	body.pitch = clampf(atan2(d.y, flat.length()), -1.4, 1.4)
	if body.weapon == 2 and flat.length() > 5.2:
		cmd.move.x = 1.0
		cmd.sprint = true
		return
	cmd.aim = true
	_aim += 1
	# Stagger the pairs so these scripted mirror duels can resolve naturally.
	# Let go during every short burst, including after a weapon-race upgrade.
	var hold: int = _aim - 26 - ((number + room_state.round_id) % 4) * 11
	cmd.shoot = hold >= 0 and hold % 31 < 18

func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if not playing or phase() != Rules.LIVE or last.is_empty() or last.hp <= 0:
		return
	body.position = last.position
	body.weapon = last.weapon
	var cmd := Command.new()
	cmd.reload = last.ammo == 0 and last.reload_ticks == 0
	var other := _visible()
	if _aim > 175:
		_reposition = 14
	if other.is_empty() or _reposition > 0:
		_reposition = maxi(0, _reposition - 1)
		_aim = 0
		_target = -1
		_advance(cmd)
	else:
		_engage(cmd, other)
	submit(cmd, body)
