extends "res://logic/arena_match.gd"
## Runs the same game rules as a LAN match in the existing map's world.
## No socket, second viewport, level copy or background timer is needed.
signal packet(data: PackedByteArray)
const Brain = preload("res://logic/arena_bot.gd")

# The pilot's steering and aim reset at every spawn. Only this local duel
# keeps the last place it lost a fight, never an unseen opponent's position.
class DuelPilot extends Brain:
	const RADIUS := 5.0
	const COST := 9.0
	var last_loss := Vector3.INF
	var exposed := PackedInt64Array()

	func forget() -> void:
		for id in exposed:
			_lanes.set_point_weight_scale(id, 1.0)
		exposed.clear()
		last_loss = Vector3.INF

	func lost(space: PhysicsDirectSpaceState3D, here: Vector3) -> void:
		var previous := last_loss
		forget()
		last_loss = here
		if not previous.is_finite() or previous.distance_to(here) > RADIUS \
				or absf(previous.y - here.y) > 1.0 or not _clear(space, previous + Vector3.UP, here + Vector3.UP):
			return
		# A wall, the A bridge and the path under it may be adjacent on
		# the map. Only penalise the exposed lane on this floor. Raising
		# its cost instead of blocking it keeps dead ends reachable.
		var center := previous.lerp(here, 0.5)
		var nearest := _anchor(space, here)
		for id in _lanes.get_point_ids():
			var point := _lanes.get_point_position(id)
			if id != nearest and center.distance_to(point) > RADIUS:
				continue
			if absf(point.y - here.y) <= 1.0 and _clear(space, here + Vector3.UP, point + Vector3.UP):
				_lanes.set_point_weight_scale(id, COST)
				exposed.append(id)

var _brain := DuelPilot.new()
var _control: Command
var _ready_tick := 0

func start() -> void:
	tick = 1
	income.connect(_notify_player)
	_create_fighter(1)
	_create_fighter(2).bot = true
	packet.emit(Wire.welcome(0))
	packet.emit(Wire.state(tick, fighters.values()))

func _notify_player(id: int, reason: int, amount: int) -> void:
	if id == 1:
		packet.emit(Wire.income(reason, amount))

func _die(victim: Fighter, attacker: Fighter) -> void:
	var before := victim.deaths
	super._die(victim, attacker)
	if victim.deaths == before:
		return
	if victim.bot and attacker:
		_brain.lost(_space, victim.body.position)
	else:
		_brain.forget()

func _spawn_index(f: Fighter, opponent: Runner) -> int:
	if f.life == 0:
		# Two ends of Long A. The first fight is immediately in view.
		return 12 if f.slot == 0 else 11
	return super._spawn_index(f, opponent)

func _spawn(f: Fighter) -> void:
	var first := f.life == 0
	super._spawn(f)
	if first and f.slot == 1:
		f.body.position.z = -42.0
		f.body.update_camera()
	_brain.reset()
	_ready_tick = tick + (105 if first else 35)

func _next_command(f: Fighter, delta: float) -> Command:
	if f.slot == 0:
		f.view_tick = tick
		return _control
	var player := _other(f)
	if tick < _ready_tick or player.body.hp <= 0:
		return Command.new()
	# The bot sees current bodies, without the remote player's interpolation.
	f.view_tick = tick + VISUAL_DELAY
	return _brain.decide(f.body, player.body, delta)

func step(input: Command, delta: float) -> void:
	_control = input
	tick += 1
	_advance(delta)

func _broadcast(data: PackedByteArray, _reliable := true) -> void:
	packet.emit(data)

func _snapshot(active: Array) -> void:
	packet.emit(Wire.state(tick, active))
