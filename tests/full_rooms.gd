extends SceneTree
## Exercise the 62 quick-play peers, optionally alongside a full friends lobby.
## Check each client's shot count against its own room, including slot 59.
const Rules = preload("res://logic/party_rules.gd")
const Server = preload("res://logic/arena_server.gd")
const Link = preload("res://logic/arena_link.gd")
const Command = preload("res://logic/controls.gd")
const PORT := 31839
var port := PORT
const SIZE := Server.Wire.TEAM_SIZE
const TOTAL := Server.Wire.TEAM_SLOTS
const DURATION := 700

class TimedHost extends Server:
	var measuring := false
	var samples := PackedInt64Array()

	func _physics_process(delta: float) -> void:
		var before := Time.get_ticks_usec()
		super._physics_process(delta)
		if measuring:
			samples.append(Time.get_ticks_usec() - before)

class Player extends Link:
	var room := 0
	var body: Runner
	var generation := 0
	var updates := 0
	var shots := 0
	var payload := 0
	var reason := ""
	var start_seq := -1

	func _ready() -> void:
		super._ready()
		var actor := preload("res://scenes/player.tscn").instantiate()
		actor.set_script(Runner)
		actor.get_node("Camera").current = false
		add_child(actor)
		body = actor
		lost.connect(func(error): reason = error)
		snapshot.connect(_sync)
		volley.connect(func(_who, _start, _ends, _weapon, _parity): shots += 1)

	func _receive(data: PackedByteArray) -> void:
		payload += data.size()
		super._receive(data)

	func _physics_process(delta: float) -> void:
		super._physics_process(delta)
		# Opening 60 more seats can take longer than the quick room's
		# idle timeout on a loaded host. Use real neutral input while waiting.
		if start_seq < 0 and generation and (body.cooldown > 0 or (Engine.get_physics_frames() + _slot) % 7 == 0):
			submit(Command.new(), body)

	func _sync(members: Array) -> void:
		updates += 1
		for member: Dictionary in members:
			if member.slot != _slot:
				continue
			if generation != member.life:
				generation = member.life
				body.reset(member.position)
				body.yaw = member.yaw
				body.pitch = member.pitch
			body.hp = member.hp
			reconcile(body, member)
			reconcile_gear(body, member)
			return

var host := TimedHost.new()
var clients: Array[Player] = []
var volleys: Array[int] = [0, 0]
var failed := false

func _initialize() -> void:
	root.add_child(host)
	_run.call_deferred()

func _check(ok: bool, why: String) -> void:
	if not ok:
		failed = true
		printerr("FAIL full rooms: ", why)

func _count(data: PackedByteArray, _reliable: bool, room: int) -> void:
	if data[0] == Server.Wire.Kind.SHOT:
		volleys[room] += 1

func _friends() -> void:
	var group: Array[Player] = []
	var rules := Rules.defaults()
	rules.size = SIZE
	rules.bots = false
	for i in TOTAL:
		var player := Player.new()
		root.add_child(player)
		player.room = 2
		group.append(player)
		clients.append(player)
		_check(player.join_friends("127.0.0.1", port, "Игрок_%02d" % i) == OK, "join friends")
		if i == 0:
			# Wait for the host to open all seats before the rest connect.
			await _until(func(): return not player.room_state.is_empty(), 110, "admit leader")
			if failed:
				return
			player.room_action("config", rules)
			await _until(func(): return player.room_state.rules == rules, 110, "resize lobby")
			if failed:
				return
	await _until(func(): return group.all(func(p): return p.room_state.get("players", []).size() == TOTAL),
			180, "friends roster")
	if failed:
		return
	var leader := group[0]
	for player in group.slice(1):
		player.room_action("ready", {"ready": true})
	await _until(func(): return leader.room_state.can_start, 110, "ready votes")
	if failed:
		return
	leader.room_action("start")
	await _until(func(): return host.party.fighters.size() == TOTAL and group.all(func(p): return p.generation > 0),
			320, "friends countdown and first snapshot")

func _until(test: Callable, ticks: int, why: String) -> void:
	for i in ticks:
		await physics_frame
		if test.call():
			return
	_check(false, why)

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if "--port" in args:
		var at := args.find("--port") + 1
		port = args[at].to_int() if at < args.size() else 0
		if port < 1024 or port > 65535 or port in [31820,31821]:
			printerr("FAIL invalid test port")
			quit(1)
			return
	host._rng.seed = 83
	host.teams._rng.seed = 3356
	_check(host.listen("127.0.0.1", port) == OK, "bind")
	if failed:
		quit(1)
		return
	for i in TOTAL + 2:
		var client := Player.new()
		clients.append(client)
		root.add_child(client)
		client.room = int(i >= TOTAL)
		var team := 0 if i < SIZE else 1 if i < TOTAL else -1
		_check(client.join_server("127.0.0.1", port, team) == OK, "join")
	# All 62 handshakes start together. Let ENet retry the burst before
	# starting the timed window, within the normal four-second join timeout.
	for i in 270:
		await physics_frame
		if host.teams.humans == TOTAL and host.fighters.size() == 2 \
				and clients.all(func(client): return client.generation > 0):
			break
	_check(host.teams.humans == TOTAL and host.fighters.size() == 2, "capacity")
	if "--friends" in OS.get_cmdline_user_args():
		volleys.append(0)
		await _friends()
		if failed:
			quit(1)
			return
		host.party.outgoing.connect(_count.bind(2))
	# Grant only the cost on the host. Every purchase travels over ENet.
	var rivet := "--rivet" in OS.get_cmdline_user_args()
	var weapon := Server.Ballistics.RIVET if rivet else 1
	for fighter in host.fighters.values() + host.teams.fighters.values() + host.party.fighters.values():
		fighter.body.credits = Server.Ballistics.price(weapon)
	for client in clients:
		_check(client.generation != 0 and client.reason.is_empty(), "first snapshot")
		_check(client.body.weapon == Server.Ballistics.PISTOL and client.buy_weapon(weapon), "starter and weapon order")
	for i in 100:
		await physics_frame
		if clients.all(func(client): return client.body.has_weapon(weapon)):
			break
	for client in clients:
		_check(client.body.has_weapon(weapon) and client.body.credits == 0, "weapon received")
		var equip := Command.new()
		equip.switch_to = weapon
		client.body.run_tick(equip, 1.0 / 70, host._sound)
		client.submit(equip, client.body)
	for i in 24:
		await physics_frame
	for client in clients:
		client.start_seq = client._seq
		_check(client.body.weapon == weapon and client.body.can_fire(), "weapon ready")
		client.updates = 0
		client.payload = 0
		client.shots = 0
	if failed:
		quit(1)
		return
	host.teams.outgoing.connect(_count.bind(0))
	host.outgoing.connect(_count.bind(1))
	host.measuring = true
	for tick in DURATION:
		for i in clients.size():
			var client := clients[i]
			var body := client.body
			if body.hp <= 0:
				continue
			var cmd := Command.new()
			cmd.move.y = sin((tick + i) * 0.15)
			# Stagger changes of stance across rooms and magazines.
			cmd.aim = (tick + i * 3) % 140 < 70 and body.can_aim()
			# Aim up so everyone can keep firing for the full ten seconds.
			cmd.look = Vector2(0.003 * cos(tick * 0.07), 1.36 - body.pitch)
			cmd.shoot = tick < DURATION - 35
			body.run_tick(cmd, 1.0 / 70, host._sound)
			client.submit(cmd, body)
			if cmd.shoot and body.can_fire():
				body.kick_weapon()
		await physics_frame
	host.measuring = false
	var samples := host.samples
	samples.sort()
	var smallest := DURATION
	var payload := 0
	for i in clients.size():
		var client := clients[i]
		_check(client.aim_enabled, "missing aim handshake at %d" % i)
		_check(client.reason.is_empty(), client.reason)
		_check(client.shots == volleys[client.room], "missing or cross-room shot at %d" % i)
		_check(client._ack - client.start_seq >= DURATION - 20, "stalled commands at %d" % i)
		_check(client.updates > 300, "client %d received only %d updates" % [i, client.updates])
		if rivet:
			_check(client.body.ammo() == 0 and client.body.reload_ticks > 0 and client.body.spin == 0,
				"empty RIVET and automatic reload at %d" % i)
		smallest = mini(smallest, client.updates)
		payload += client.payload
		client.leave()
	# 30 rounds at ticks 0..290, then 126 ticks reloading and 25 more
	# shots at 416..656. Allow two late inputs in each 665-tick burst.
	for room in volleys.size():
		var count := 2 if room == 1 else TOTAL
		if rivet:
			# Shot 100 falls on tick 507. Reload lasts past the timed window.
			_check(volleys[room] == 100 * count, "one full box per player")
		else:
			_check(volleys[room] >= 53 * count and volleys[room] <= 55 * count, "sustained fire with reloads")
	for i in 20:
		await physics_frame
	_check(host.teams.fighters.is_empty() and host.fighters.is_empty() \
			and host.party.members.is_empty() and host.party.fighters.is_empty(), "room cleanup")
	print("LOAD_RESULT ", JSON.stringify({
		"weapon": Server.Ballistics.weapon_name(weapon), "ticks": samples.size(), "min_frames": smallest, "server_shots": volleys, "payload": payload,
		"server_p50_us": samples[samples.size() >> 1],
		"server_p99_us": samples[floori(samples.size() * 0.99)], "server_max_us": samples[-1],
	}))
	if not failed:
		print("PASS: ", clients.size(), " simultaneous moving and firing clients, isolated rooms, shot delivery and cleanup, ", Server.Ballistics.weapon_name(weapon))
	quit(1 if failed else 0)
