extends SceneTree
## One unprivileged loopback client for tests/server_walk.sh. Two independent
## processes navigate back from their random spawns using regular game inputs.
## No server references, scripted spawns, teleports, health or inventory edits.
const Link = preload("res://logic/arena_link.gd")
const Spawns = preload("res://logic/net_spawns.gd")
const Runner = preload("res://logic/runner.gd")
const Sound = preload("res://logic/sound.gd")
const Command = preload("res://logic/controls.gd")
const Routes = preload("res://tests/dust.gd")
const PORT := 31822
const TIMEOUT_TICKS := 3400
const GOALS := [Vector2(-1370, 700) / 40.0, Vector2(-1560, 700) / 40.0]
# Each spawn lies on one of the tested walk-out routes. Reverse that path;
# both players should emerge through different parts of the spawn courtyard.
const BACKTRACK := [
	["", 0], ["long A", 4], ["upper B", 2], ["upper B", 5],
	["lower tunnel", 9], ["upper B", 10], ["upper B", 12],
	["mid doors", 19], ["mid doors", 21], ["short A", 18],
	["short A", 22], ["long A", 15], ["long A", 16], ["long A", 12],
	["long A", 7], ["mid doors", 10], ["short A", 15],
]
var link := Link.new()
var body: Runner
var sound := Sound.new()
var slot := -1
var target: Array[Vector2] = []
var rival: Dictionary = {}
var current: Dictionary = {}
var ticks := 0
var finished := false
var previous := Vector3.ZERO
var stuck := 0
var shots := 0
var hits := 0
var peak_error := 0.0
var victim_life := -1
var finish_tick := -1

func _initialize() -> void:
	var map := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = load("res://art/dust_ii/collision.res")
	map.add_child(shape)
	root.add_child(map)
	root.add_child(link)
	var player: Node = load("res://scenes/player.tscn").instantiate()
	player.set_script(Runner)
	root.add_child(player)
	body = player
	sound.muted = true
	root.add_child(sound)
	link.joined.connect(_joined)
	link.lost.connect(_failure)
	link.snapshot.connect(_snapshot)
	link.volley.connect(_volley.unbind(1))
	link.hurt.connect(_hurt)
	if link.join_server("127.0.0.1", PORT) != OK:
		_failure("connection")

func _volley(who: int, _origin: Vector3, ends: PackedVector3Array, weapon: int) -> void:
	if who != 0 or weapon != Runner.Ballistics.PISTOL or ends.size() != 1:
		_failure("unexpected shot")
	shots += 1

func _hurt(victim: int, attacker: int, _damage: int, _source: Vector3) -> void:
	if victim != 1 or attacker != 0:
		_failure("wrong target")
	hits += 1

func _failure(reason: String) -> void:
	if finished:
		return
	finished = true
	printerr("FAIL ", reason, " slot ", slot, " tick ", ticks, " at ", body.position,
		" next ", target.front() if not target.is_empty() else "arrived")
	quit(1)

func _joined(index: int) -> void:
	slot = index

func _start_route(pos: Vector3) -> void:
	var spawn := -1
	for i in Spawns.POINTS.size():
		if Spawns.feet(i).distance_to(pos) < 0.20:
			spawn = i
	if spawn < 0:
		_failure("unknown spawn")
		return
	var route: Array = BACKTRACK[spawn]
	if spawn != 0:
		var path: Array = Routes.PATHS[route[0]]
		for j in range(route[1] - 1, -1, -1):
			target.append(Vector2(path[j][0], -path[j][1]) / 40.0)
	target.append(GOALS[slot])
	print("Client ", slot, " spawn ", spawn, " via ", route[0], " waypoints=", target.size())

func _snapshot(roster: Array) -> void:
	var mine := {}
	for state: Dictionary in roster:
		if state.slot == slot:
			mine = state
		else:
			rival = state
	if mine.is_empty():
		return
	if current.is_empty():
		if mine.weapon != Runner.Ballistics.PISTOL or mine.credits != 0:
			_failure("unexpected opening gear")
		body.reset(mine.position)
		body.yaw = mine.yaw
		body.pitch = mine.pitch
		_start_route(mine.position)
	elif current.life == mine.life:
		var old := body.position
		link.reconcile(body, mine)
		peak_error = maxf(peak_error, old.distance_to(body.position))
	body.hp = mine.hp
	link.reconcile_gear(body, mine)
	current = mine
	if rival.is_empty():
		return
	var victim := current if slot == 1 else rival
	var attacker := current if slot == 0 else rival
	if victim.hp == 0:
		victim_life = victim.life
	elif victim_life > 0 and victim.life != victim_life and finish_tick < 0:
		if victim.hp != 100 or victim.deaths != 1 or attacker.kills != 1 or attacker.credits != 150 or victim.credits != 150:
			_failure("incorrect respawn or score")
		elif victim.position.distance_to(attacker.position) < Spawns.MIN_SEPARATION:
			_failure("respawn too close")
		else:
			finish_tick = ticks + 25

func _walk(cmd: Command) -> void:
	var pos := body.position
	var diff := target[0] - Vector2(pos.x, pos.z)
	if diff.length() < 0.23:
		target.pop_front()
		if target.is_empty():
			print("Arrived ", slot, " at ", pos, " tick ", ticks)
		return
	cmd.look.x = clampf(wrapf(diff.angle() - body.yaw, -PI, PI), -0.18, 0.18)
	var heading := Vector2.from_angle(body.yaw + cmd.look.x)
	cmd.move = Vector2(heading.dot(diff), heading.cross(diff)).limit_length(0.65) / 0.65
	cmd.sprint = true
	stuck = stuck + 1 if previous.distance_to(pos) < 0.002 else 0
	if stuck == 18:
		cmd.jump = true
	if stuck > 68:
		_failure("stuck")
	previous = pos

func _physics_process(delta: float) -> bool:
	ticks += 1
	if ticks > TIMEOUT_TICKS:
		_failure("timeout")
	if finished:
		return false
	if finish_tick > 0 and ticks >= finish_tick:
		if shots < 12 or hits != 12:
			_failure("expected five damage events")
		else:
			print("PASS: independent client ", slot, " ticks=", ticks, " shots=", shots,
				" hits=", hits, " max correction=", peak_error, " deaths=", current.deaths, " frags=", current.kills)
			finished = true
			quit()
		return false
	if current.is_empty() or current.hp <= 0 or finish_tick > 0:
		return false
	var cmd := Command.new()
	if not target.is_empty():
		_walk(cmd)
	elif not rival.is_empty() and rival.hp > 0 and victim_life < 0:
		var direction: Vector3 = rival.position + Vector3.UP * 0.99 - body.eye()
		cmd.look = Vector2(wrapf(atan2(direction.z, direction.x) - body.yaw, -PI, PI),
			asin(direction.normalized().y) - body.pitch)
		var other_pos := Vector2(rival.position.x, rival.position.z)
		cmd.aim = link.aim_enabled
		cmd.shoot = slot == 0 and other_pos.distance_to(GOALS[1]) < 0.55 and rival.velocity.length() < 0.1
	body.run_tick(cmd, delta, sound)
	link.submit(cmd, body)
	if cmd.shoot and body.can_fire():
		body.kick_weapon()
		body.cooldown = Runner.Ballistics.cooldown_ticks(body.weapon)
	return false
