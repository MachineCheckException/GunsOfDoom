extends SceneTree
## Two loopback UDP sockets, real ENet, real physics, one human and 59 bots.
## Run in real time. -- --rough adds repeatable delay, loss and reordering.
## Count the ENet datagrams before loss, without IP/UDP or Wi-Fi headers.
const Server = preload("res://logic/arena_server.gd")
const Link = preload("res://logic/arena_link.gd")
const Runner = preload("res://logic/runner.gd")
const Command = preload("res://logic/controls.gd")
const Wire = preload("res://logic/net_wire.gd")
const LOOPBACK := "127.0.0.1"
const DT := 1.0 / 70.0
const DURATION := 700
var host := Server.new()
var link := Link.new()
var runner: Runner
var relay := PacketPeerUDP.new()
var port := 31831
var phone := 0
var clock := 0
var frame := -1
var rough := false
var packets := [0, 0]
var sizes := [0, 0]
var drops := [0, 0]
var due: Array[Dictionary] = []
var snaps := 0
var strikes := 0
var peak_gap := 0
var last_snap := -1
var highest_ack := 0
var corrections: Array[float] = []
var lags: Array[int] = []
var problem := ""
var jumped := false
var state: Dictionary = {}
var shot_frames: Dictionary[int, int] = {}
var server_delay: Array[int] = []
var requested := 0
var old_build := false
var burst := false
var rivet := false
var saw_scatter := false
var aimed_shots := 0

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	rough = "--rough" in args
	old_build = "--baseline" in args
	rivet = "--rivet" in args
	burst = "--burst" in args
	if rivet:
		port += 12
	elif burst:
		port += 4
	if rough:
		port += 2
	root.add_child(host)
	root.add_child(link)
	var node := preload("res://scenes/player.tscn").instantiate()
	node.set_script(Runner)
	root.add_child(node)
	runner = node
	_start.call_deferred()

func _start() -> void:
	host.teams._rng.seed = 3356
	for slot in Wire.TEAM_SLOTS:
		host.teams._brains[slot]._pilot._rng.seed = 100 + slot
	if host.listen(LOOPBACK, port) != OK or relay.bind(port + 1, LOOPBACK) != OK:
		_fail("loopback port already used")
		return
	link.lost.connect(_fail)
	link.snapshot.connect(_sync)
	link.volley.connect(_shot.unbind(1))
	host.teams.outgoing.connect(_server_event)
	if link.join_server(LOOPBACK, port + 1, 0) != OK:
		_fail("connect")

func _fail(reason: String) -> void:
	problem = reason
	printerr("FAIL path: ", reason)
	quit(1)

func _shot(slot: int, _origin: Vector3, _ends: PackedVector3Array, _weapon: int) -> void:
	strikes += int(slot == link._slot)
	if slot == link._slot and _weapon == 2 and _ends.size() == 9:
		saw_scatter = true

func _server_event(data: PackedByteArray, _reliable: bool) -> void:
	if data[0] != Wire.Kind.SHOT or data[1] != link._slot:
		return
	var shooter = host.teams.fighters.values()[0]
	if not old_build and shooter.body.aim_blend >= 0.999:
		aimed_shots += 1
	if not shot_frames.has(shooter.ack):
		_fail("shot duplicated or assigned to a different input")
		return
	server_delay.append(frame - shot_frames[shooter.ack])
	shot_frames.erase(shooter.ack)

func _sync(players: Array) -> void:
	for member: Dictionary in players:
		if member.slot != link._slot:
			continue
		if state.is_empty() or member.life != state.life:
			runner.reset(member.position)
			runner.yaw = member.yaw
			runner.pitch = member.pitch
			if frame < 0:
				frame = 0
		runner.hp = member.hp
		state = member
		var before := runner.position
		link.reconcile(runner, member)
		link.reconcile_gear(runner, member)
		if frame > 0 and frame <= DURATION:
			snaps += 1
			if last_snap >= 0:
				peak_gap = maxi(peak_gap, clock - last_snap)
			last_snap = clock
			highest_ack = maxi(highest_ack, member.ack)
			lags.append(link._seq - member.ack)
			corrections.append(before.distance_to(runner.position))
		if member.position.y > 3.65:
			jumped = true

func _deliver() -> void:
	while relay.get_available_packet_count() > 0:
		var data := relay.get_packet()
		var source := relay.get_packet_port()
		var down := int(source == port)
		if phone == 0 and not down:
			phone = source
		if source != phone and source != port:
			continue
		var delay := 0
		if frame >= 1 and frame <= DURATION:
			packets[down] += 1
			sizes[down] += data.size()
			if rough:
				var index: int = packets[down]
				# Isolated losses and occasional back-to-back losses.
				if index % 17 == 4 or index % 113 in [43, 44]:
					drops[down] += 1
					continue
				delay = 1 + (index * 7 + down) % 3
				if index % 53 == 19:
					delay += 3
		due.append({"time": clock + delay, "port": phone if down else port, "data": data})
	var i := 0
	while i < due.size():
		if due[i].time > clock:
			i += 1
			continue
		var job := due[i]
		due.remove_at(i)
		relay.set_dest_address(LOOPBACK, job.port)
		relay.put_packet(job.data)

func _physics_process(_dt: float) -> bool:
	clock += 1
	if not relay.is_bound():
		return false
	_deliver()
	if frame < 0:
		if clock > 320:
			_fail("no first frame")
		return false
	frame += 1
	# Cover the new starter in all runs. In the automatic-fire test,
	# fund two purchases server-side and send both orders over lossy ENet.
	if burst and not old_build and frame == 1:
		var account: Runner = host.teams.fighters.values()[0].body
		account.credits = Wire.Ballistics.price(1) + Wire.Ballistics.price(2)
		if runner.weapon != Wire.Ballistics.PISTOL or not link.buy_weapon(1) or not link.buy_weapon(2):
			_fail("starter or order")
			return false
	elif rivet and frame == 1:
		var account: Runner = host.teams.fighters.values()[0].body
		account.credits = Wire.Ballistics.price(Wire.Ballistics.RIVET)
		if runner.weapon != Wire.Ballistics.PISTOL or not link.buy_weapon(Wire.Ballistics.RIVET):
			_fail("starter or order")
			return false
	var cmd := Command.new()
	if frame <= DURATION - 70:
		var phase := frame % 112
		cmd.move.x = 1.0 if phase < 45 else -1.0 if phase >= 56 and phase < 101 else 0.0
		cmd.sprint = frame < 270
		cmd.jump = frame in [18, 243, 470]
		cmd.shoot = frame % 81 in [14, 35]
		if rivet:
			cmd.switch_to = Wire.Ballistics.RIVET if frame == 48 else 0
			cmd.shoot = frame >= 70 and frame < 613
			cmd.look.y = 1.1 - runner.pitch
			cmd.aim = frame >= 124 and frame < 395
			if cmd.aim:
				cmd.sprint = false
		elif burst:
			cmd.switch_to = 2 if frame == 260 else 1 if frame in [48, 472] else 0
			cmd.shoot = (frame >= 16 and frame < 45) or (frame >= 70 and frame < 245) or (frame >= 290 and frame < 461) or (frame >= 505 and frame < 625)
			if not old_build:
				cmd.aim = (frame >= 66 and frame < 206) or (frame >= 310 and frame < 440) or (frame >= 520 and frame < 600)
				if cmd.aim:
					cmd.sprint = false
		cmd.look.x = 0.0025 * cos(frame * 0.071) if frame > 330 else 0.0
	runner.run_tick(cmd, DT, host._sound)
	link.submit(cmd, runner)
	if cmd.shoot and runner.can_fire():
		shot_frames[link._seq] = frame
		requested += 1
		runner.kick_weapon()
	if frame <= DURATION:
		return false
	var drift: float = runner.position.distance_to(state.position)
	corrections.sort()
	lags.sort()
	server_delay.sort()
	if corrections.is_empty() or server_delay.is_empty():
		_fail("no snapshots or shots")
		return false
	var p95 := floori(corrections.size() * 0.95)
	print("NET_RESULT ", JSON.stringify({
		"rough": rough, "seconds": DURATION / 70.0, "packets": packets, "bytes": sizes, "dropped": drops,
		"snapshots": snaps, "shots": strikes, "jump": jumped, "final_error_m": drift,
		"correction_max_m": corrections.back(), "correction_p95_m": corrections[p95],
		"input_lag_p95_ticks": lags[p95], "max_gap_ticks": peak_gap, "highest_ack": highest_ack,
		"burst": burst, "rivet": rivet, "requested": requested, "resolved": server_delay.size(), "commands": link._seq,
		"aimed_shots": aimed_shots,
		"fire_median_ticks": server_delay[server_delay.size() >> 1],
		"fire_max_ticks": server_delay.back(),
	}))
	if link.has_method("net_stats"):
		print("NET_METRICS ", link.call("net_stats"))
	if rivet and (requested != 100 or strikes != requested or not shot_frames.is_empty() or runner.ammo() != 0 \
			or runner.spin != 0 or runner.reload_ticks <= 0 or state.weapon != Wire.Ballistics.RIVET \
			or state.gear != runner.gear() or state.credits != 0 or state.reload_ticks <= 0):
		_fail("RIVET shot, box, spin or credits mismatch")
	elif (burst or rivet) and not old_build and (aimed_shots < 10 or host.teams.fighters.values()[0].body.aim_blend != 0.0):
		_fail("aim or release lost over impaired link")
	elif not jumped or (burst and not saw_scatter) or strikes < (12 if old_build else requested) or highest_ack < link._seq - 35 or snaps < 228 or drift > 0.10:
		_fail("movement, firing or delivery")
	elif problem.is_empty():
		print("PASS: UDP/ENet 30v30 rough=", rough, " rivet=", rivet)
		quit()
	link.leave()
	relay.close()
	return false
