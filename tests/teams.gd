extends SceneTree
## Real ENet peers on one port. Stage lines of fire only after every bot has
## been replaced to make the damage, score and respawn assertions repeatable.
const Server = preload("res://logic/arena_server.gd")
const Link = preload("res://logic/arena_link.gd")
const Wire = preload("res://logic/net_wire.gd")
const Command = preload("res://logic/controls.gd")
const Bases = preload("res://logic/team_spawns.gd")
const PORT := 31826
const SIZE := Wire.TEAM_SIZE
const TOTAL := Wire.TEAM_SLOTS
const LAST := TOTAL - 1
var host := Server.new()
var failed := false
var idle: Array[Client] = []
var neutral := Command.new()
var slow := "--slow" in OS.get_cmdline_user_args()

class Client:
	var link := Link.new()
	var roster: Dictionary = {}
	var shots := 0
	var hurts := 0
	var reason := ""

	func _init() -> void:
		link.lost.connect(func(error): reason = error)
		link.snapshot.connect(_snapshot)
		link.volley.connect(func(_slot, _origin, _ends, _weapon, _parity): shots += 1)
		link.hurt.connect(func(_victim, _attacker, _amount, _source): hurts += 1)

	func _snapshot(players: Array) -> void:
		roster.clear()
		for member: Dictionary in players:
			roster[member.slot] = member

	func bots() -> int:
		var count := 0
		for member: Dictionary in roster.values():
			count += int(member.bot)
		return count

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, why: String) -> void:
	if not ok:
		printerr("FAIL teams: ", why, " tick ", host.tick)
		failed = true
		quit(1)

# Even standing players send inputs. Without them the server expires the
# first peers after 8 s of wall time on slower machines, during the respawn
# check. Leave the deliberately stale client out of this group.
func _keep_playing(except: Client = null) -> void:
	if slow:
		OS.delay_msec(18)
	if host.tick % 28:
		return
	for client in idle:
		if client == except or client.link._slot < 0 or not client.link._peer:
			continue
		var id := client.link._peer.get_unique_id()
		var f: Server.Fighter = host.fighters.get(id, host.teams.fighters.get(id))
		if f and f.body.hp > 0:
			client.link.submit(neutral, f.body)

func _wait_ticks(count: int) -> void:
	for i in count:
		await physics_frame
		_keep_playing()

func _connect(team: int) -> Client:
	var c := Client.new()
	idle.append(c)
	root.add_child(c.link)
	_check(c.link.join_server("127.0.0.1", PORT, team) == OK, "connect")
	return c

func _on_base(member: Dictionary) -> bool:
	for i in Bases.POINTS[member.team].size():
		if member.position.distance_to(Bases.feet(member.team, i)) < 0.05:
			return true
	return false

func _stage(client: Client, z: float, yaw: float) -> Server.Fighter:
	var f := host.teams.fighters[client.link._peer.get_unique_id()]
	f.body.reset(Vector3(36.5, 0.005, z))
	f.body.yaw = yaw
	return f

func _run() -> void:
	root.add_child(host)
	_check(host.listen("127.0.0.1", PORT) == OK, "listen")
	var peers: Array[Client] = []
	var yellow := _connect(1)
	await _wait_ticks(30)
	_check(yellow.link._slot == SIZE and yellow.roster.size() == TOTAL and yellow.bots() == TOTAL - 1, "first yellow and 59 bots")
	_check(_on_base(yellow.roster[SIZE]), "CT spawn")
	var red_life: int = yellow.roster[0].life
	var red := _connect(0)
	var duel := _connect(-1)
	var guest := _connect(-1)
	await _wait_ticks(24)
	_check(red.link._slot == 0 and yellow.bots() == TOTAL - 2 and red.bots() == TOTAL - 2, "selected team did not replace exactly one bot")
	_check(not yellow.roster[0].bot and yellow.roster[0].life != red_life and _on_base(red.roster[0]), "red fresh T spawn")
	_check(duel.roster.size() == 2 and guest.roster.size() == 2 and duel.roster[0].team == -1, "duel isolation")
	if not failed:
		print("PASS: same port, two isolated rooms, first join on either side, 59 then 58 bots")
	var clients := [red, yellow]
	for i in SIZE - 1:
		peers.append(_connect(0))
	await _wait_ticks(30)
	var full := _connect(0)
	for i in SIZE - 1:
		peers.append(_connect(1))
	clients.append_array(peers)
	# ENet may deliver the final roster to one peer a few snapshots later.
	# Require all 60 actual peers to converge, with a bounded 10-frame margin.
	for i in 35 + 10 * Wire.STATE_TICKS:
		await physics_frame
		if host.teams.humans == TOTAL and full.reason == "TEAM FULL" \
				and clients.all(func(p): return p.roster.size() == TOTAL and p.bots() == 0):
			break
	_check(full.reason == "TEAM FULL" and host.teams.humans == TOTAL, "full side message and other side available")
	_check(host.fighters.size() == 2 and host.teams.fighters.size() == TOTAL and red.bots() == 0, "room capacity")
	var slots := {}
	for c: Client in clients:
		slots[c.link._slot] = c
		_check(c.roster.size() == TOTAL and c.bots() == 0 and c.roster[c.link._slot].team == c.link._team, "roster and side")
	_check(slots.size() == TOTAL, "slot aliased")
	_check(red.roster[LAST].weapon == 5 and yellow.roster[0].weapon == 5, "pistol start across teams")
	var snapshot := Wire.state(host.tick, host.teams.fighters.values(), host.teams.scores)
	_check(snapshot.size() == Wire.TEAM_STATE_BYTES and Wire.players(snapshot).size() == TOTAL, "state size")
	snapshot[5 + LAST * Wire.PLAYER_BYTES] = snapshot[5 + 3 * Wire.PLAYER_BYTES]
	_check(Wire.players(snapshot).is_empty(), "duplicate slot")
	snapshot.resize(snapshot.size() - 1)
	_check(Wire.players(snapshot).is_empty(), "truncated roster")
	if not failed:
		print("PASS: sixty team clients plus two duel clients, full side, unique slots, packet validation")
	var shooter: Client = slots[LAST]
	var shooter_body := _stage(shooter, -25, -PI * 0.5)
	shooter_body.body.pitch = -0.060 # aimed at the torso, not the helmet
	var teammate := _stage(yellow, -29, PI * 0.5)
	var closest := _stage(red, -33, PI * 0.5)
	var rear := _stage(slots[4], -37, PI * 0.5)
	await _wait_ticks(16)
	var old_life := closest.life
	var cmd := Command.new()
	cmd.shoot = true
	# Twelve close torso hits at 9 each. Stop well before a thirteenth
	# could travel through the dead defender and hit the fighter behind.
	for tick in 11 * 17 + 6:
		await physics_frame
		_keep_playing(shooter)
		shooter.link.submit(cmd, shooter_body.body)
	await _wait_ticks(14)
	_check(duel.shots == 0 and duel.hurts == 0, "team traffic leaked into duel")
	_check(closest.body.hp == 0 and teammate.body.hp == 100 and rear.body.hp == 100, "friendly fire or pass-through")
	for c: Client in clients:
		_check(c.shots == 12 and c.hurts == 12 and c.link.team_scores == [0, 1], "reliable shot events and score")
		_check(c.roster[LAST].kills == 1 and c.roster[0].deaths == 1, "personal score")
	await _wait_ticks(179)
	_check(red.roster[0].life != old_life and red.roster[0].hp == 100 and _on_base(red.roster[0]), "return to T spawn")
	_check(red.roster[0].weapon == 5 and closest.body.ammo() == 30, "pistol and full magazine after respawn")
	if not failed:
		print("PASS: slot 59 firing, nearest enemy, no friendly fire, personal and team scores, base respawn")
	var retired: int = yellow.roster[LAST].life
	shooter.link.leave()
	await _wait_ticks(18)
	_check(yellow.roster.size() == TOTAL and yellow.bots() == 1 and yellow.roster[LAST].bot, "vacated slot not filled")
	_check(yellow.roster[LAST].life != retired and yellow.roster[LAST].kills == 0, "replacement inherited human stats")
	_check(yellow.link.team_scores == [0, 1] and host.teams.humans == TOTAL - 1, "other players and team score survive replacement")
	var newcomer := _connect(1)
	await _wait_ticks(24)
	_check(newcomer.link._slot == LAST and _on_base(newcomer.roster[LAST]) and red.bots() == 0, "rejoin full team")
	_check(newcomer.link.team_scores == [0, 1] and newcomer.roster[LAST].kills == 0, "late join score")
	idle.erase(newcomer)
	await _wait_ticks(4)
	var stale := newcomer.link._peer.get_unique_id()
	host.teams.fighters[stale].last_packet -= Server.IDLE_TIMEOUT + 1
	await _wait_ticks(15)
	_check(red.bots() == 1 and red.roster[LAST].bot and host.teams.humans == TOTAL - 1, "timeout replacement")
	for c: Client in clients:
		c.link.leave()
	await _wait_ticks(20)
	_check(host.teams.humans == 0 and host.teams.fighters.is_empty() and host.teams.scores == [0, 0], "empty room cleanup")
	_check(duel.roster.size() == 2, "independent duel interrupted")
	var restart := _connect(0)
	await _wait_ticks(30)
	_check(restart.bots() == TOTAL - 1 and restart.link.team_scores == [0, 0], "new room")
	for c: Client in [restart, duel, guest, newcomer, full]:
		c.link.leave()
	await _wait_ticks(6)
	if not failed:
		print("PASS: replacement on leave and timeout, late join, round cleanup, fresh match")
	quit(1 if failed else 0)
