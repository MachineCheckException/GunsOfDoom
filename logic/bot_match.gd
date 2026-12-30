extends "res://logic/arena_match.gd"
## Runs the same game rules as a LAN match in the existing map's world.
## No socket, second viewport, level copy or background timer is needed.
signal packet(data: PackedByteArray)
const Brain = preload("res://logic/arena_bot.gd")
var _brain := Brain.new()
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
