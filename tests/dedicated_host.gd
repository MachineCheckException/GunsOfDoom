extends SceneTree
## Run the real arena server, with no discovery listener or client in this
## process. The production tick includes ENet polling, all matches and flush.
const Run = preload("res://tests/dedicated_run.gd")
const Server = preload("res://logic/arena_server.gd")
const Wire = Server.Wire
const HZ := int(Wire.HZ)
const IDLE := 2 * HZ
const ROOMS := ["duel", "quick", "friends"]

class TimedServer extends Server:
	var poll_us := 0
	var send_us := 0
	var advance_begin := 0
	var advance_end := 0
	var driver

	func _poll() -> void:
		var t := Time.get_ticks_usec()
		super._poll()
		poll_us = Time.get_ticks_usec() - t

	func _advance(delta: float) -> void:
		advance_begin = Time.get_ticks_usec()
		super._advance(delta)

	# ArenaServer always flushes after advancing teams, then again after
	# the friends step if occupied. The last call bounds all active rooms.
	func _flush(batch: PackedByteArray, room: Dictionary) -> void:
		advance_end = Time.get_ticks_usec()
		super._flush(batch, room)

	func _broadcast_to(data: PackedByteArray, reliable: bool, room: Dictionary) -> void:
		if driver.phase == "active" and data[0] == Wire.Kind.COMBAT:
			var name := "friends" if is_same(room, party.members) else ("quick" if is_same(room, teams.fighters) else "duel")
			driver.events[name].batches.append(data.decode_u32(1))
		super._broadcast_to(data, reliable, room)

	func _send_snapshot(at: int, members: Array, points: Array[int], batch := PackedByteArray(), room := {}) -> void:
		var t := Time.get_ticks_usec()
		super._send_snapshot(at, members, points, batch, room)
		send_us += Time.get_ticks_usec() - t

	func _physics_process(delta: float) -> void:
		driver.before(tick + 1)
		send_us = 0
		var t := Time.get_ticks_usec()
		super._physics_process(delta)
		var duration := Time.get_ticks_usec() - t
		driver.after(tick, t, duration)

	func transport() -> Dictionary:
		var host := _peer.host
		return {"tx_bytes":int(host.pop_statistic(ENetConnection.HOST_TOTAL_SENT_DATA)),
				"rx_bytes":int(host.pop_statistic(ENetConnection.HOST_TOTAL_RECEIVED_DATA)),
				"tx_datagrams":int(host.pop_statistic(ENetConnection.HOST_TOTAL_SENT_PACKETS)),
				"rx_datagrams":int(host.pop_statistic(ENetConnection.HOST_TOTAL_RECEIVED_PACKETS))}

	func population() -> Dictionary:
		return {"duel":fighters.size(), "quick":teams.fighters.size(), "friends":party.fighters.size(),
				"members":party.members.size(), "reserved":party.reservations.size(), "pending":_pending.size(),
				"packed":_packed.size(), "repairs":_repairs.size(), "peers":_peer.host.get_peers().size()}

var run := Run.new()
var arena := TimedServer.new()
var rooms := []
var first := 0
var last := 0
var leaving := 0
var exit_tick := 0
var phase := ""
var ends := 0
var t_start := 0
var series := {}
var spans := {}
var events := {}
var players := {}
var credited := {}
var start_scores := {}
var result := {}

func _initialize() -> void:
	if not run.configure() or run.worker >= 0:
		quit(2)
		return
	var stage := Node3D.new()
	stage.name = "DustRun"
	root.add_child(stage)
	arena.name = "Arena"
	arena.driver = self
	stage.add_child(arena)
	rooms = [arena, arena.teams, arena.party]
	for i in rooms.size():
		rooms[i].outgoing.connect(_event.bind(ROOMS[i]))
		rooms[i].snapshot_ready.connect(_frame.bind(ROOMS[i]))
	if arena.listen(Run.ADDRESS, run.port) != OK:
		printerr("Cannot bind dedicated test port ", run.port)
		quit(2)

func _frame(_tick: int, _fighters: Array, _points: Array, name: String) -> void:
	if phase == "active":
		events[name].frames += 1

func _event(data: PackedByteArray, _reliable: bool, name: String) -> void:
	if phase != "active":
		return
	var count: Dictionary = events[name]
	match data[0]:
		Wire.Kind.SHOT:
			count.shots += 1
			var key := name + str(data[1])
			if players.has(key):
				players[key].shots += 1
		Wire.Kind.FRAG:
			count.frags += 1
		Wire.Kind.HURT:
			count.hits += 1

func _trace() -> void:
	# Outside the timed server callback. Track per-life progress, never the
	# distance from a death position to the next spawn or a reset ACK.
	for i in rooms.size():
		for f: Server.Fighter in rooms[i].fighters.values():
			if f.bot or f.id <= 0:
				continue
			var key: String = ROOMS[i] + str(f.slot)
			if not players.has(key):
				players[key] = {"room":ROOMS[i], "slot":f.slot, "ack_steps":0, "input_steps":0,
						"shots":0, "metres":0.0, "lives":0, "life":0, "last":0, "received":0}
			var p: Dictionary = players[key]
			if p.life == f.life:
				p.metres += f.body.position.distance_to(p.pos)
				p.ack_steps += maxi(0, f.ack - p.last)
				p.input_steps += maxi(0, f.received - p.received)
			else:
				p.lives += 1
			p.life = f.life
			p.last = f.ack
			p.received = f.received
			p.pos = f.body.position

func _begin(label: String, stop: int) -> void:
	phase = label
	ends = stop
	series = {"step_us":PackedInt64Array(), "advance_us":PackedInt64Array(), "poll_us":PackedInt64Array(),
			"snapshot_us":PackedInt64Array(), "clock_us":PackedInt64Array()}
	if label == "active":
		for i in rooms.size():
			events[ROOMS[i]] = {"frames":0, "shots":0, "frags":0, "hits":0, "batches":[]}
			start_scores[ROOMS[i]] = rooms[i].scores.duplicate()
		_trace()
	arena.transport()
	run.write(label + "_begin", {"population":arena.population()})
	t_start = Time.get_ticks_usec()

func _end() -> void:
	var elapsed := Time.get_ticks_usec() - t_start
	var traffic := arena.transport()
	run.write(phase + "_end", {"population":arena.population()})
	spans[phase] = {"elapsed_us":elapsed, "transport":traffic, "series":series}
	if phase == "active":
		_trace()
		run.write("ledger", events)
		for i in rooms.size():
			events[ROOMS[i]]["score_before"] = start_scores[ROOMS[i]]
			events[ROOMS[i]]["score_after"] = rooms[i].scores.duplicate()
		for p in players.values():
			p.metres = snappedf(p.metres, .01)
			for key in ["pos","life","last","received"]:
				p.erase(key)
	if phase == "after":
		result["cleanup"] = arena.population()
		result["spans"] = spans
		result["events"] = events
		result["actors"] = players
		result["protocol"] = Wire.REVISION
		result["friends"] = Server.Packet.VERSION
		run.write("host", result)
		# Keep the PID alive for one more second for the last CPU/RSS sample.
		exit_tick = arena.tick + HZ
	phase = ""

func before(at: int) -> void:
	if phase and at == ends:
		_end()
	if exit_tick:
		if at >= exit_tick:
			print("PASS dedicated host")
			quit(0)
		return
	if at == 36:
		# All _ready() hooks have run. Connection order can still vary.
		for i in rooms.size():
			rooms[i]._rng.seed = 803 + i
		_begin("before", at + IDLE)
	elif first > 0 and at == first:
		_begin("active", last)
	elif not phase and at > 36 + IDLE and at % 7 == 0:
		if not first:
			# The two quick modes ordinarily start with no cash. Fund one
			# real purchase during setup. Do not alter a live measured tick.
			for match_room in [arena, arena.teams]:
				for f: Server.Fighter in match_room.fighters.values():
					if f.id > 0 and not f.bot and not credited.has(f.id):
						f.body.credits = Server.Ballistics.price(1)
						credited[f.id] = true
			if run.complete("ready"):
				first = (at + 2 * HZ + 1) & ~1
				last = first + int(run.spec.ticks)
				run.write("window", {"first":first, "last":last})
		elif at > last and not leaving and run.complete("worker"):
			leaving = at
			run.write("leave")
		elif leaving > 0 and arena.population().values().all(func(x): return x == 0):
			result["cleanup_ticks"] = at - leaving
			_begin("after", at + IDLE)

func after(at: int, t: int, duration: int) -> void:
	if not phase:
		return
	series.step_us.append(duration)
	series.advance_us.append(arena.advance_end - arena.advance_begin - arena.send_us)
	series.poll_us.append(arena.poll_us)
	series.snapshot_us.append(arena.send_us)
	series.clock_us.append(t - t_start)
	if phase == "active" and at % 7 == 0:
		_trace()
