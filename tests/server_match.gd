extends SceneTree
## Dedicated arena with two independent ENet clients on 127.0.0.1. Only this
## test controls the server bodies to stage repeatable combat sight lines.
const Server = preload("res://logic/arena_server.gd")
const Link = preload("res://logic/arena_link.gd")
const Wire = preload("res://logic/net_wire.gd")
const Spawns = preload("res://logic/net_spawns.gd")
const Runner = preload("res://logic/runner.gd")
const Command = preload("res://logic/controls.gd")
const PLAYER := preload("res://scenes/player.tscn")
const LONG_SOUTH := Vector3(36.5, 0.005, -25.0)
const LONG_NORTH := Vector3(36.5, 0.005, -46.5)
const PORT := 31822

class Client:
	var link := Link.new()
	var slot := -1
	var reason := ""
	var last: Dictionary = {}
	var roster: Array = []
	var hits := 0
	var shots := 0
	var pellets := 0
	var volleys := 0
	var last_volley := PackedVector3Array()
	var muzzle := Vector3.ZERO
	var body: Runner
	var cmd := Command.new()

	func setup(tree: SceneTree) -> void:
		tree.root.add_child(link)
		var actor := PLAYER.instantiate()
		actor.set_script(Runner)
		tree.root.add_child(actor)
		body = actor
		link.joined.connect(_joined)
		link.lost.connect(_lost)
		link.snapshot.connect(_snapshot)
		link.shot.connect(_shot)
		link.volley.connect(_volley.unbind(1))
		link.hurt.connect(_hurt)

	func _joined(index: int) -> void:
		slot = index

	func _lost(text: String) -> void:
		reason = text

	func _snapshot(players: Array) -> void:
		roster = players
		for state: Dictionary in players:
			if state.slot != slot:
				continue
			if last.is_empty() or last.life != state.life:
				body.reset(state.position)
				body.yaw = state.yaw
				body.pitch = state.pitch
			else:
				link.reconcile(body, state)
			link.reconcile_gear(body, state)
			last = state
			body.hp = state.hp

	func _shot(_slot: int, _origin: Vector3, _end: Vector3, _weapon: int) -> void:
		shots += 1

	func _volley(_slot: int, origin: Vector3, ends: PackedVector3Array, _weapon: int) -> void:
		pellets += ends.size()
		volleys += 1
		last_volley = ends
		muzzle = origin

	func _hurt(_victim: int, _attacker: int, _amount: int, _origin: Vector3) -> void:
		hits += 1

	func update(delta: float, game: Server) -> void:
		if not last.is_empty() and body.hp > 0:
			body.run_tick(cmd, delta, game._sound)
			link.submit(cmd, body)
			cmd.jump = false
			cmd.switch_to = 0

var server := Server.new()
var a := Client.new()
var b := Client.new()
var extra := Client.new()
var playing := false
var failed := false

func _initialize() -> void:
	_run.call_deferred()

func _check(condition: bool, message: String) -> void:
	if not condition:
		printerr("FAIL server: ", message, " tick ", server.tick)
		failed = true
		quit(1)

func _physics_process(delta: float) -> bool:
	if playing:
		a.update(delta, server)
		b.update(delta, server)
	return false

func _ticks(count: int) -> void:
	for i in count:
		await physics_frame

func _run() -> void:
	root.add_child(server)
	if server.listen("127.0.0.1", PORT) != OK:
		_check(false, "loopback bind")
		return
	await _ticks(3)
	_check_spawns()
	if failed:
		return
	_check_geometry()
	if failed:
		return
	a.setup(self)
	b.setup(self)
	extra.setup(self)
	_check(a.link.join_server("127.0.0.1", PORT) == OK, "first connect")
	_check(b.link.join_server("127.0.0.1", PORT) == OK, "second connect")
	for i in 180:
		if a.roster.size() == 2 and b.roster.size() == 2:
			break
		await physics_frame
	if a.roster.size() != 2 or b.roster.size() != 2:
		_check(false, "no roster " + a.reason + " / " + b.reason)
		return
	_check(a.slot != b.slot and a.slot >= 0 and b.slot >= 0, "slot assignment")
	_check(a.body.position.distance_to(b.body.position) >= Spawns.MIN_SEPARATION, "initial separation")
	_check(not Spawns.exposed(server._space, a.body.eye(), b.body.position), "initial sight line")
	print("PASS: two ENet clients, distinct slots, distant starts behind cover")
	playing = true
	_check(extra.link.join_server("127.0.0.1", PORT) == OK, "third connect")
	for i in 140:
		if not extra.reason.is_empty():
			break
		await physics_frame
	_check(extra.reason == "ROOM FULL" and server.fighters.size() == 2, "third player response: " + extra.reason)
	var first := _fighter(a)
	var second := _fighter(b)
	for client in [a, b]:
		_check(client.body.weapon == 5 and client.body.owned_mask == Runner.Ballistics.STARTER_MASK
			and client.body.ammo() == 30, "pistol start")
	_stage(a, first, LONG_SOUTH, -PI * 0.5)
	_stage(b, second, LONG_NORTH, PI * 0.5)
	await _ticks(10)
	a.cmd.move.x = 1.0
	a.cmd.sprint = true
	a.cmd.jump = true
	await _ticks(10)
	var takeoff := first.body.position
	a.cmd.move = Vector2(0, 1)
	await _ticks(15)
	_check(first.body.position.y > 0.9 and first.body.position.z < -25.25, "authoritative jump and movement")
	_check(absf(first.body.position.x - takeoff.x) < 0.001, "server mid-air steering")
	_check(absf(first.body.position.x - a.body.position.x) < 0.001, "predicted mid-air steering")
	a.cmd.move = Vector2.ZERO
	await _ticks(65)
	_check(first.body.position.distance_to(a.body.position) < 0.08 and first.body.is_on_floor(), "prediction convergence")
	print("PASS: room capacity, server movement, jump and client prediction")
	# The sites on opposite sides have solid stone between them.
	_stage(a, first, Spawns.feet(0), 0.0)
	_stage(b, second, Spawns.feet(6), 0.0)
	var direction := (b.body.eye() - a.body.eye()).normalized()
	a.body.yaw = atan2(direction.z, direction.x)
	a.body.pitch = asin(direction.y)
	a.cmd.shoot = true
	await _ticks(21)
	a.cmd.shoot = false
	await _ticks(12)
	_check(second.body.hp == 100 and a.hits == 0 and b.shots > 0, "shots passing through walls")
	_stage(a, first, LONG_SOUTH, -PI * 0.5)
	_stage(b, second, LONG_NORTH, PI * 0.5)
	b.cmd.crouch = true
	await _ticks(21)
	a.cmd.shoot = true
	await _ticks(15)
	a.cmd.shoot = false
	await _ticks(9)
	_check(second.body.hp == 100 and second.body.crouched, "crouch cover")
	b.cmd.crouch = false
	# Keep the rifle burst regression at the original 21.5 m range. DART
	# fired the preceding wall and crouch checks with the starter loadout.
	await _buy(a, first, 1)
	# Lower the sight to torso height to leave room for the burst to climb.
	a.body.pitch = -0.035
	await _ticks(40)
	var life := second.life
	var spawn := second.last_spawn
	a.cmd.shoot = true
	for i in 100:
		if b.last.hp == 0:
			break
		await physics_frame
	a.cmd.shoot = false
	await _ticks(5)
	_check(a.last.kills == 1 and b.last.deaths == 1 and b.last.hp == 0, "rifle kill and scoreboard")
	_check(a.hits == 5 and b.hits == 5 and a.shots == b.shots, "damage and shot event consistency")
	_check(b.last.respawn > 2.2, "death timer")
	print("PASS: walls, crouch, weapon cadence, damage, frags and death")
	await _ticks(185)
	_check(b.last.hp == 100 and b.last.life != life and second.last_spawn != spawn, "new life and random spawn")
	_check(b.body.weapon == 5 and b.body.ammo() == 30, "respawn equips full pistol")
	_check(first.body.position.distance_to(second.body.position) >= Spawns.MIN_SEPARATION, "respawn distance")
	_check(not Spawns.exposed(server._space, first.body.eye(), second.body.position), "respawn behind cover")
	# Stage the same shooter at three distances down the unobstructed lane.
	await _buy(b, second, 2)
	await _scatter_at(first, second, 21.5)
	_check(a.last.hp == 100 and first.body.hp == 100, "scatter beyond range caused damage")
	_check(a.last_volley.size() == 9 and a.last_volley == b.last_volley, "both clients see all nine pellets")
	for endpoint in a.last_volley:
		_check(absf(endpoint.distance_to(a.muzzle) - 15.0) < 0.001, "server pellet range")
	await _scatter_at(first, second, 10.0 + Runner.RADIUS)
	var intercepted := 0
	var expected := 0
	for endpoint in a.last_volley:
		var delta := endpoint - first.body.position
		if Vector2(delta.x, delta.z).length() < Runner.RADIUS + 0.001:
			intercepted += 1
			# The nine rays span more than one metre vertically here.
			var full_power := 11 if delta.y < 0.78 else 22 if delta.y > 1.46 else 16
			expected += roundi(full_power * (15.0 - a.muzzle.distance_to(endpoint)) / 10.0)
	_check(intercepted > 0 and a.last.hp == first.body.hp, "scatter at medium range")
	_check(100 - a.last.hp == expected and expected > 0, "damage per pellet at ten metres")
	print("PASS: capped scatter, nine synchronized trajectories, half damage at ten metres")
	await _scatter_at(first, second, 2.9)
	_check(a.last.hp == 0 and b.last.kills == 1 and b.last.weapon == 2, "shotgun and switch")
	_check(a.body.weapon == 5 and a.body.owned_mask == Runner.Ballistics.STARTER_MASK
		and a.body.ammo() == 30 and a.body.credits == 150, "death clears purchase but preserves earnings")
	_check(a.volleys == a.shots and b.volleys == b.shots, "missing volley")
	_check(a.pellets == a.shots + 3 * 8 and b.pellets == a.pellets, "missing shotgun pellets")
	print("PASS: random respawn and point blank shotgun return kill")
	await _disconnect()

func _buy(client: Client, fighter: Server.Fighter, weapon: int) -> void:
	# Only grant money in the fixture. The real BUY and subsequent weapon
	# change must travel over ENet and come back in the authoritative gear.
	fighter.body.credits = Runner.Ballistics.price(weapon)
	_check(client.link.buy_weapon(weapon), "send purchase")
	await _ticks(10)
	_check(client.body.has_weapon(weapon) and client.body.credits == 0, "purchase confirmed")
	client.cmd.switch_to = weapon
	await _ticks(Runner.SWAP_TICKS + 7)
	_check(client.body.weapon == weapon and fighter.body.weapon == weapon, "server accepted switch")

func _scatter_at(first: Server.Fighter, second: Server.Fighter, distance: float) -> void:
	_stage(a, first, LONG_SOUTH, -PI * 0.5)
	_stage(b, second, LONG_SOUTH + Vector3.FORWARD * distance, PI * 0.5)
	b.body.pitch = -atan(0.45 / distance)
	b.cmd.switch_to = 2
	await _ticks(20)
	var before := a.shots
	b.cmd.shoot = true
	await _ticks(1)
	b.cmd.shoot = false
	await _ticks(8)
	_check(a.shots == before + 1 and a.last_volley.size() == 9, "one scatter volley")

func _disconnect() -> void:
	playing = false
	b.link.leave()
	await _ticks(10)
	_check(server.fighters.size() == 1 and a.roster.size() == 1, "disconnect cleanup")
	extra.reason = ""
	_check(extra.link.join_server("127.0.0.1", PORT) == OK, "rejoin")
	await _ticks(22)
	_check(extra.slot == b.slot and extra.roster.size() == 2 and extra.last.kills == 0, "reused slot and new score")
	print("PASS: disconnect, rejoin and new session")
	a.link.leave()
	extra.link.leave()
	await _ticks(4)
	_check(server.fighters.is_empty(), "server did not release all players")
	quit(1 if failed else 0)

func _fighter(client: Client) -> Server.Fighter:
	for f: Server.Fighter in server.fighters.values():
		if f.slot == client.slot:
			return f
	return null

func _stage(client: Client, f: Server.Fighter, feet: Vector3, yaw: float) -> void:
	f.body.reset(feet)
	f.body.yaw = yaw
	f.queue.clear()
	f.history.clear()
	client.body.reset(feet)
	client.body.yaw = yaw
	client.cmd = Command.new()
	client.link.reset_prediction()

func _check_spawns() -> void:
	var shape := CylinderShape3D.new()
	shape.radius = Runner.RADIUS
	shape.height = Runner.STANDING
	var query := PhysicsShapeQueryParameters3D.new()
	query.collision_mask = 1
	query.shape = shape
	var rng := RandomNumberGenerator.new()
	rng.seed = 8409
	var dummy := PLAYER.instantiate()
	dummy.set_script(Runner)
	root.add_child(dummy)
	for i in Spawns.POINTS.size():
		var p := Spawns.feet(i)
		query.transform = Transform3D(Basis.IDENTITY, p + Vector3.UP * Runner.STANDING * 0.5)
		_check(server._space.intersect_shape(query, 1).is_empty(), "obstructed spawn %d" % i)
		var floor_hit := server._space.intersect_ray(PhysicsRayQueryParameters3D.create(p, p + 0.2 * Vector3.DOWN, 1))
		_check(not floor_hit.is_empty() and floor_hit.normal.y > 0.95, "spawn floor %d" % i)
		dummy.reset(p)
		dummy.yaw = Spawns.POINTS[i].w
		var forward := server._space.intersect_ray(PhysicsRayQueryParameters3D.create(dummy.eye(), dummy.eye() + dummy.facing() * 2.5, 1))
		_check(forward.is_empty(), "spawn facing a wall %d" % i)
		var choices := {}
		for rep in 32:
			var pick := Spawns.choose(server._space, rng, dummy, i, p)
			choices[pick] = 1
			_check(not Spawns.exposed(server._space, dummy.eye(), Spawns.feet(pick)), "unsafe pair %d/%d" % [i, pick])
		_check(choices.size() >= 3, "too few respawns near %d" % i)
	dummy.queue_free()
	if not failed:
		print("PASS: ", Spawns.POINTS.size(), " spawns, clearance, floor, facing and randomized cover")

func _check_geometry() -> void:
	var target := Vector4(0, 0, 0, Runner.STANDING)
	var t := Server.cylinder_distance(Vector3(0, 1, 3), Vector3.FORWARD, target)
	_check(absf(t - (3 - Runner.RADIUS)) < 0.0001, "body hit")
	_check(Server.cylinder_distance(Vector3(0, 2, 3), Vector3.FORWARD, target) < 0, "overhead miss")
	_check(Server.cylinder_distance(Vector3(0, 2, 0), Vector3.DOWN, target) > 0, "vertical hit")
	var f := Wire.packet(0, Wire.INPUT_BYTES)
	f.encode_float(1, NAN)
	_check(Wire.decode_input(f, 0) == null, "reject NaN")
	f.encode_float(1, 9.0)
	_check(Wire.decode_input(f, 0) == null, "reject overspeed")
	_check(Wire.players(Wire.packet(Wire.Kind.STATE, 7)).is_empty(), "reject truncated roster")
	var shot := Wire.shot(1, Vector3.ZERO, PackedVector3Array([Vector3.FORWARD]), 1)
	shot[2] = 2
	_check(Wire.endpoints(shot).is_empty(), "reject truncated volley")
	shot[2] = 1
	shot.encode_float(15, INF)
	_check(Wire.endpoints(shot).is_empty(), "reject invalid endpoint")
