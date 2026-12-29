extends SceneTree
## Authoritative command pacing under bursts, a short outage and a phone
## going idle. No socket timing or scheduler jitter in these assertions.
const Match = preload("res://logic/arena_match.gd")
const Link = preload("res://logic/arena_link.gd")
const Command = preload("res://logic/controls.gd")
const Wire = preload("res://logic/net_wire.gd")
const InputWindow = preload("res://logic/net_input.gd")
const Guns = Match.Ballistics
const DT := 1.0 / Wire.HZ
var arena := Match.new()
var writer := InputWindow.new()
var player: Match.Fighter
var fire_ticks: Array[int] = []
var sequence := 0
var failed := false

func _initialize() -> void:
	var map := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var ground := BoxShape3D.new()
	ground.size = Vector3(100, 1, 100)
	shape.shape = ground
	map.position.y = -0.5
	map.add_child(shape)
	root.add_child(map)
	root.add_child(arena)
	arena.outgoing.connect(_event)

func _event(data: PackedByteArray, _reliable: bool) -> void:
	if data[0] == Wire.Kind.SHOT:
		fire_ticks.append(arena.tick)

func _check(ok: bool, why: String) -> void:
	if not ok and not failed:
		failed = true
		printerr("FAIL timing: ", why, " at ", arena.tick)

func _write(cmd: Command) -> PackedByteArray:
	if not writer.push(cmd, player.body, arena.tick):
		return PackedByteArray()
	sequence += 1
	return writer.encode(player.life, sequence, player.ack)

func _advance(data := PackedByteArray()) -> void:
	if not data.is_empty():
		arena._inputs(player, data)
	arena.tick += 1
	arena._advance(DT)

func _burst(weapon: int, cooldown: int, minimum: int, maximum: int) -> void:
	_check(player.body.weapon == weapon, "wrong weapon before burst")
	var shoot := Command.new()
	shoot.shoot = true
	var first := fire_ticks.size()
	for i in 100:
		var batch := _write(shoot)
		_advance(PackedByteArray() if i in [13, 14, 50, 51, 52] else batch)
	var count := fire_ticks.size() - first
	_check(count >= minimum and count <= maximum, "weapon %d shot count %d" % [weapon, count])
	for i in range(first + 1, fire_ticks.size()):
		_check(fire_ticks[i] - fire_ticks[i-1] >= cooldown, "burst bypassed cooldown")

func _pacing() -> void:
	var walk := Command.new()
	walk.move.x = 1.0
	walk.sprint = true
	# Pre-stuff the queue. Arrival of six inputs only permits one movement.
	var batch: PackedByteArray
	for i in 6:
		batch = _write(walk)
	_advance(batch)
	_check(player.ack == 1 and player.queue.size() == 5, "burst without a skipped tick")
	for i in 5:
		_advance()
	var start := player.body.position
	for i in 18:
		var before := player.ack
		batch = _write(walk)
		_advance(PackedByteArray() if i in [3, 4, 5] else batch)
		_check(player.ack <= arena.tick and player.ack - before <= 2, "unbounded recovery")
		_check(player.body.position.x - start.x <= (i + 1) * DT * Match.Runner.RUN + 0.0001, "speed budget exceeded")
	_check(player.ack == sequence and player.skipped == 0, "outage permanently added latency")
	_burst(Match.Ballistics.PISTOL, 17, 6, 6)
	for i in 18:
		_advance()
	_check(player.queue.is_empty() and player.body.ammo() == 24, "pistol backlog or extra shot")
	player.body.credits = Match.Ballistics.price(1)
	_check(player.body.purchase(1), "pulse purchase")
	player.body.select(1, arena._sound)
	for i in 22:
		_advance(_write(Command.new()))
	_burst(1, Match.Ballistics.PULSE_COOLDOWN, 9, 10)
	for i in 18:
		_advance()
	_check(player.queue.is_empty() and player.skipped == 0 and player.body.velocity.is_zero_approx(), "brake and cancel old credit")
	var neutral := Command.new()
	var first := sequence
	for i in 280:
		_advance(_write(neutral))
	_check(sequence - first < 110 and sequence - first > 65, "rest cadence")
	var shots := fire_ticks.size()
	var shoot := Command.new()
	shoot.shoot = true
	_advance(_write(shoot))
	_check(player.ack == sequence and fire_ticks.size() == shots + 1, "instant fire after idle")
	_advance(_write(neutral))
	_advance(_write(walk))
	_check(player.ack == sequence and player.body.velocity.x > 0, "instant movement after idle")

func _rivet() -> void:
	var body := player.body
	body.credits = Guns.price(Guns.RIVET)
	_check(body.purchase(Guns.RIVET), "RIVET purchase")
	body.select(Guns.RIVET, arena._sound)
	var neutral := Command.new()
	for i in 22:
		_advance(_write(neutral))
	var first := fire_ticks.size()
	_burst(Guns.RIVET, Guns.cooldown_ticks(Guns.RIVET, Guns.RAMP_MAX), 16, 18)
	for i in range(first + 1, fire_ticks.size()):
		var spin := mini(Guns.RAMP_MAX, (i - first - 1) * Guns.RAMP_STEP)
		_check(fire_ticks[i] - fire_ticks[i-1] >= Guns.cooldown_ticks(Guns.RIVET, spin), "recovery skipped spin-up")
	_check(body.spin == Guns.RAMP_MAX and body.ammo() == Guns.capacity(Guns.RIVET) - (fire_ticks.size() - first),
			"spin and ammunition after lost packets")
	# Held fire can leave recovered commands in the queue. Once the last
	# shot has cooled and the spin is gone, idle heartbeats let it drain.
	for i in InputWindow.REST_TICKS + 40:
		var data := _write(neutral)
		_check(body.spin == 0 or not data.is_empty(), "suppressed spin-down input")
		_advance(data)
	_check(body.spin == 0 and player.queue.is_empty(), "release drains spin (%d) and command backlog (%d)" % [body.spin, player.queue.size()])

func _history() -> void:
	var history := Match.HitHistory.new()
	for tick in range(1, 40):
		history.record(tick, Vector3(tick, 0, 0), tick % 2 == 0)
	_check(history.sample(27, 39).x == 27 and history.sample(38, 39).w < 1.2, "sample window and crouch")
	_check(history.sample(26, 39).x == 39, "wrapped sample")
	history.clear()
	history.record(40, Vector3.ZERO, false)
	_check(history.sample(39, 40).x == 0, "no hits on a previous life")
	var link := Link.new()
	root.add_child(link)
	var body := player.body
	body.position = Vector3.ZERO
	link._slot = 0
	link._new_life(33)
	link._seq = Link.PREDICTIONS + 3
	var frame := {"slot": 0, "life": 33, "ack": 3, "hp": 100, "position": Vector3.RIGHT * 0.5}
	link.reconcile(body, frame)
	_check(body.position == Vector3.ZERO, "expired prediction")
	frame.ack = link._seq - 1
	link.reconcile(body, frame)
	_check(absf(body.position.x - 0.19) < 0.0001, "correct predicted tick")
	frame.ack += 1
	frame.position = body.position
	link.reconcile(body, frame)
	_check(absf(body.position.x - 0.19) < 0.0001, "correction carried into pending tick")
	link.reset_prediction()
	frame.position = Vector3.LEFT
	link.reconcile(body, frame)
	_check(body.position.x > 0, "ignore pre-teleport state")

func _physics_process(_dt: float) -> bool:
	if arena.get_physics_process_delta_time() <= 0:
		return false
	player = arena._create_fighter(71)
	player.body.reset(Vector3(0, 0.001, 0))
	for i in 5:
		player.body.run_tick(Command.new(), DT, arena._sound)
	_pacing()
	_rivet()
	_history()
	if not failed:
		print("PASS: fixed movement budget, stall recovery, RIVET spin and ammunition, idle wake and position history")
	quit(1 if failed else 0)
	return false
