extends SceneTree
## Older revisions must fail before claiming a bot. revision 10 clients can
## still use full-precision snapshots without the packed input extension.
const Server = preload("res://logic/arena_server.gd")
const Link = preload("res://logic/arena_link.gd")
const Command = preload("res://logic/controls.gd")
const Guns = Link.Wire.Ballistics
const PORT := 31841
const LOOPBACK := "127.0.0.1"

class Client extends Link:
	var classic := false
	var old_revision := -1
	var roster := {}
	var options := 0
	var states := 0
	var frames := 0
	var problem := ""

	func _init() -> void:
		lost.connect(func(reason): problem = reason)
		snapshot.connect(_snapshot)

	func _snapshot(players: Array) -> void:
		roster.clear()
		for state: Dictionary in players:
			roster[state.slot] = state

	func join(side: int, legacy: bool) -> Error:
		classic = legacy
		roster.clear()
		options = 0
		states = 0
		frames = 0
		return join_server(LOOPBACK, PORT, side)

	func _physics_process(delta: float) -> void:
		if classic and _peer and not _sent_hello:
			_peer.poll()
			if _peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTING:
				return
			if _peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
				_sent_hello = true
				var hello := Wire.hello(_team)
				if old_revision >= 0:
					hello[5] = old_revision
				Wire.send(_peer, 1, hello)
		super._physics_process(delta)

	func _dispatch(data: PackedByteArray) -> void:
		match data[0]:
			Wire.Kind.OPTIONS:
				options += 1
			Wire.Kind.STATE:
				states += 1
				if (_team >= 0 and data.size() != Wire.TEAM_STATE_BYTES) or _packed:
					problem = "unexpected full state after negotiation or wrong full size"
			Wire.Kind.FRAME:
				frames += 1
				if data.size() >= Wire.TEAM_STATE_BYTES:
					problem = "packed frame no smaller than full"
		if classic and (options or frames):
			problem = "full peer received an unrequested extension"
			return
		super._dispatch(data)

var host := Server.new()
var red := Client.new()
var yellow := Client.new()
var failed := false

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, why: String) -> void:
	if not ok:
		failed = true
		printerr("FAIL compat: ", why, " at tick ", host.tick)
		quit(1)

func _advance(count: int) -> void:
	for i in count:
		await physics_frame
	_check(red.problem.is_empty() and yellow.problem.is_empty(), red.problem + yellow.problem)

func _pair(old: Client, modern: Client) -> void:
	_check(host.teams.humans == 2 and host.teams.fighters.size() == 60 and host.fighters.is_empty(), "one 30v30 room")
	_check(red._slot == 0 and yellow._slot == 30 and red.roster.size() == 60 and yellow.roster.size() == 60, "team roster")
	_check(not old._packed and old.states > 2 and old.options == 0 and old.frames == 0, "full format")
	_check(old._peer.get_peer(1).get_statistic(ENetPacketPeer.PEER_PACKET_THROTTLE_INTERVAL) == Link.Wire.THROTTLE_MS,
			"server did not tune the unmodified peer")
	_check(modern._packed and modern.frames > 2 and modern.options == 1, "new format")
	_check(not old.aim_enabled and modern.aim_enabled, "aim capability is per connection")
	_check(not host.teams.fighters[old._peer.get_unique_id()].aim_enabled and host.teams.fighters[modern._peer.get_unique_id()].aim_enabled,
			"replacement must negotiate again")
	_check(host._packed.size() == 1 and host._packed.has(modern._peer.get_unique_id()), "negotiation must be per connection")

func _stage(client: Client, z: float, yaw: float) -> Server.Fighter:
	var fighter := host.teams.fighters[client._peer.get_unique_id()]
	fighter.body.reset(Vector3(36.5, 0.005, z))
	fighter.body.yaw = yaw
	return fighter

func _move_both(old: Client, modern: Client) -> void:
	# Stage the two players on Long A, independent of random spawn angles.
	var a := _stage(red, -25, -PI * 0.5)
	var b := _stage(yellow, -38, PI * 0.5)
	await _advance(10)
	var cmd := Command.new()
	cmd.move.x = 1.0
	cmd.aim = true
	for i in 23:
		await physics_frame
		var before_old := old._meter.outgoing
		var before_new := modern._meter.outgoing
		red.submit(cmd, a.body)
		yellow.submit(cmd, b.body)
		var full := old._meter.outgoing - before_old
		var packed := modern._meter.outgoing - before_new
		_check(full == 9 + Link.Wire.INPUT_BYTES * mini(i + 1, 3), "full INPUT length")
		_check(packed > 0 and packed < full, "held movement should use smaller BATCH packets")
	await _advance(5)
	_check(host.teams.fighters[old._peer.get_unique_id()].body.aim_blend == 0.0, "legacy ignores unsupported aim input")
	_check(is_equal_approx(host.teams.fighters[modern._peer.get_unique_id()].body.aim_blend, 1.0), "modern team member is aiming")
	await _advance(11)
	for client in [red, yellow]:
		_check(client.roster[0].ack >= 21 and client.roster[30].ack >= 21, "movement acknowledgement")
		_check(client.roster[0].position.z < -26 and client.roster[30].position.z > -37, "opposite movement")
		_check(client.roster[0].position.distance_to(a.body.position) < 0.01, "red position")
		_check(client.roster[30].position.distance_to(b.body.position) < 0.01, "yellow position")

func _rivet() -> void:
	# Both clients buy the new ID and a shield via the real reliable channel.
	for client: Client in [red, yellow]:
		var body := host.teams.fighters[client._peer.get_unique_id()].body
		body.credits = Guns.MAX_CREDITS
		_check(client.buy_weapon(Guns.RIVET) and client.buy_weapon(Guns.HEAVY_SHIELD), "send purchase")
	await _advance(8)
	for client: Client in [red, yellow]:
		var body := host.teams.fighters[client._peer.get_unique_id()].body
		_check(body.has_weapon(Guns.RIVET) and body.armor == Guns.MAX_SHIELD, "grant weapon and shield")
		body.magazines[Guns.RIVET - 1] = 87
		var predicted := Link.Runner.new()
		predicted.weapon = Guns.RIVET
		predicted.yaw = body.yaw
		var cmd := Command.new()
		cmd.reload = true
		client.submit(cmd, predicted)
		predicted.free()
	await _advance(8)
	for client: Client in [red, yellow]:
		for slot in [0, Link.Wire.TEAM_SIZE]:
			var state: Dictionary = client.roster[slot]
			_check(state.weapon == Guns.RIVET and state.reload_ticks > 230 and state.reload_ticks <= 245,
					"new weapon and reload in full and packed states")
			_check(((state.gear >> 25) & 127) == 87 and ((state.gear >> Link.Runner.SHIELD_SHIFT) & 63) == Guns.MAX_SHIELD,
					"box and shield across connections")
			_check(state.credits == Guns.MAX_CREDITS - Guns.price(Guns.RIVET) - Guns.price(Guns.HEAVY_SHIELD), "wallet")

func _run() -> void:
	root.add_child(host)
	root.add_child(red)
	root.add_child(yellow)
	_check(host.listen(LOOPBACK, PORT) == OK, "listen")
	_check(Link.Wire.REVISION == 10 and Link.Wire.INPUT_BYTES == 22, "revision 10 input layout")
	for revision in Link.Wire.REVISION:
		for side in [-1, 1]:
			var outdated := Client.new()
			root.add_child(outdated)
			outdated.old_revision = revision
			_check(outdated.join(side, true) == OK, "old client starts")
			await _advance(20)
			_check(outdated.problem == "VERSION MISMATCH" and host.teams.fighters.is_empty() and host.fighters.is_empty()
					and host._life_id == 0 and host.teams._life_id == 0,
					"revision %d must be refused before claiming a fighter" % revision)
			outdated.queue_free()
	var duel := Client.new()
	root.add_child(duel)
	_check(duel.join(-1, true) == OK, "full precision duel starts")
	await _advance(20)
	_check(duel._slot == 0 and duel.states > 1 and not duel._packed
			and duel.problem.is_empty(), "full precision duel still usable")
	duel.leave()
	duel.queue_free()
	await _advance(10)
	host.teams._rng.seed = 3356
	_check(red.join(0, true) == OK and yellow.join(1, false) == OK, "initial join")
	await _advance(30)
	_pair(red, yellow)
	await _move_both(red, yellow)
	# Put one confirmed hit between this room and its first point.
	var attacker := host.teams.fighters[red._peer.get_unique_id()]
	var victim := host.teams.fighters[yellow._peer.get_unique_id()]
	_check(red.roster[0].weapon == 5 and yellow.roster[0].weapon == 5, "full and packed starter pistol")
	victim.body.hp = 9
	attacker.body.pitch = -0.05
	var fire := Command.new()
	fire.shoot = true
	red.submit(fire, attacker.body)
	await _advance(16)
	for client in [red, yellow]:
		_check(client.team_scores == [1, 0] and client.roster[0].kills == 1 and client.roster[30].deaths == 1, "shared score")
	_check(yellow.roster[30].hp == 0 and red.roster[30].respawn > 0, "death and countdown")
	var yellow_life: int = yellow.roster[30].life
	yellow.leave()
	await _advance(12)
	_check(red.roster[30].bot and host._packed.is_empty() and not yellow._packed, "packed disconnect left stale state")
	# Reuse both link instances with the opposite capabilities, while the
	# other player keeps this room alive. A vacated slot must not own a codec.
	_check(yellow.join(1, true) == OK, "rejoin classic")
	await _advance(24)
	_check(yellow.states > 2 and yellow.frames == 0 and yellow.roster[30].life != yellow_life, "classic replacement")
	red.leave()
	await _advance(10)
	_check(yellow.roster[0].bot and yellow.team_scores == [1, 0], "classic disconnect")
	_check(red.join(0, false) == OK, "rejoin modern")
	await _advance(26)
	_pair(yellow, red)
	await _move_both(yellow, red)
	_check(red.team_scores == [1, 0] and yellow.team_scores == red.team_scores, "score lost after rejoin")
	_check(red.roster[0].kills == 0 and yellow.roster[30].deaths == 0, "replacement inherited personal scores")
	await _rivet()
	red.leave()
	yellow.leave()
	await _advance(10)
	_check(host.teams.fighters.is_empty() and host.teams.scores == [0, 0] and host._packed.is_empty(), "cleanup")
	if not failed:
		print("PASS: pre-slot refusal of revisions 0-9, mixed ENet 30v30, RIVET and shields, shared kill and rejoin")
	quit(1 if failed else 0)
