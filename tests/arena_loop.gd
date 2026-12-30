extends RefCounted
## A controlled transport for local probes. No sockets, server discovery,
## operating-system input, credentials or file-backed settings.
const Run = preload("res://logic/dust_run.gd")
const Match = preload("res://logic/arena_match.gd")
const Wire = Match.Wire
const Frame = preload("res://logic/net_frame.gd")
const DT := 1.0 / Wire.HZ
const SPAWN := Vector3(35.1, .005, -21.45)
const TARGET := SPAWN + Vector3.FORWARD * 2.45
var game: Run
var room := Match.new()
var shooter: Match.Fighter
var rival: Match.Fighter
var outgoing: Array[Dictionary] = []
var incoming: Array[Dictionary] = []
var lag := 2
var sequence := 0

func setup(parent: Node, level: int) -> void:
	game = load("res://scenes/dust_run.tscn").instantiate()
	game.automated = true
	game.server_address = "in-memory"
	game.server_port = 0
	parent.add_child(game)
	game.reset()
	game.options.change(game, "quality", level)
	game.options.change(game, "assist", 0)
	parent.add_child(room)
	room.tick = 70
	room._rng.seed = 1817
	shooter = room._create_fighter(1)
	shooter.aim_enabled = true
	rival = room._create_fighter(2)
	room.outgoing.connect(_broadcast)
	connect_client()

func connect_client() -> void:
	game.connecting = true
	game.change_mode(Run.Mode.PLAY)
	game.arena._receive(Wire.welcome(0))
	game.arena._receive(Wire.aim_option())
	shooter.ack = 0
	shooter.received = 0
	shooter.queue.clear()
	sequence = 0
	outgoing.clear()
	incoming.clear()

func new_life() -> void:
	room.tick += 1
	outgoing.clear()
	incoming.clear()
	sequence = 0
	room._start_life(shooter, 0, SPAWN, -PI * .5)
	room._start_life(rival, 1, TARGET, PI * .5)
	shooter.body.equip_fixed(1)
	shooter.body.pitch = -.18
	snapshot()

func snapshot() -> void:
	var packet := Frame.encode(room.tick, room.fighters.values(), room.scores)
	for part in Frame.packets(packet):
		game.arena._receive(part)

func press(index: int, point: Vector2, down := true) -> void:
	var touch := InputEventScreenTouch.new()
	touch.index = index
	touch.position = point
	touch.pressed = down
	game._input(touch)

func drag(index: int, point: Vector2) -> void:
	var touch := InputEventScreenDrag.new()
	touch.index = index
	touch.position = point
	game._input(touch)

func sample() -> Run.Command:
	# Bypass sample_held(), which would merge the user's desktop keyboard.
	var cmd := Run.Command.new()
	game.touch.sample(cmd)
	return cmd

func _broadcast(data: PackedByteArray, _reliable: bool) -> void:
	if data[0] in [Wire.Kind.HURT, Wire.Kind.SHOT]:
		incoming.append({"due": room.tick + lag, "packet": data})

func step() -> Run.Command:
	var cmd := sample()
	game.step(cmd, DT)
	room.tick += 1
	sequence += 1
	var input: Array[PackedByteArray] = [Wire.input_frame(cmd, game.runner, room.tick, true)]
	outgoing.append({"due": room.tick + lag, "packet": Wire.inputs(shooter.life, sequence, input)})
	while not outgoing.is_empty() and outgoing.front().due <= room.tick:
		room._inputs(shooter, outgoing.pop_front().packet)
	room._advance(DT)
	while not incoming.is_empty() and incoming.front().due <= room.tick:
		game.arena._receive(incoming.pop_front().packet)
	return cmd

func dispose() -> void:
	room.outgoing.disconnect(_broadcast)
	game.free()
	room.free()
