extends SceneTree
## Each actor has a separate ENet peer, input queue, acknowledgments, frame
## assembly and combat decoder. No rendering, audio or predicted physics.
const Run = preload("res://tests/dedicated_run.gd")
const Link = preload("res://logic/arena_link.gd")
const Rules = Link.Rules
const HZ := int(Link.Wire.HZ)

class DecodedFrame:
	var wire := PackedByteArray()
	var rows := []
	var members := {}

class SharedFrame:
	# Workers can get several datagrams during one poll. Keeping only the
	# newest frame would make delayed peers all decode the same backlog.
	const HISTORY := 16
	var frames: Array[DecodedFrame] = []

	func _init() -> void:
		frames.resize(HISTORY)
		for i in frames.size():
			frames[i] = DecodedFrame.new()

	func select_frame(at: int) -> DecodedFrame:
		return frames[(at / Link.Wire.STATE_TICKS) % HISTORY]

class Player extends Link:
	var actor: Runner
	var cache: SharedFrame
	var current: DecodedFrame
	var pilot := false
	var index := 0
	var first := 0
	var last := 0
	var live := 0
	var applied := 0
	var grant := 0
	var next_buy := 0
	var base_yaw := 0.0
	var standing := false
	var reason := ""
	var combat_at := 0
	var reliable: Array[int] = []
	var frames := 0
	var previous_frame := 0
	var longest_gap := 0
	var tx := 0
	var rx := 0
	var peak := 0
	var sent := 0
	var acknowledged := 0
	var lag := 0
	var shots := 0
	var hits := 0
	var frags := 0
	var repairs := 0
	var decoded := 0
	var sample_rtt := PackedInt32Array()
	var assembling := PackedByteArray()
	var last_copy := false

	func _ready() -> void:
		super._ready()
		var model := preload("res://scenes/player.tscn").instantiate()
		model.set_script(Runner)
		model.get_node("Camera").current = false
		add_child(model)
		actor = model
		snapshot.connect(_sync)
		lost.connect(func(message): reason = message)
		receipt.connect(func(item, accepted):
			if item == 1 and accepted:
				grant += 1)

	func _in_window(at: int) -> bool:
		return first > 0 and at >= first and at < last

	func _receive(data: PackedByteArray) -> void:
		peak = maxi(peak, data.size())
		var at := _server_tick
		match data[0]:
			Wire.Kind.FRAME, Wire.Kind.STATE, Wire.Kind.PART, Wire.Kind.REPAIR:
				at = data.decode_u32(1)
				if data[0] == Wire.Kind.REPAIR and _in_window(at):
					repairs += 1
			Wire.Kind.COMBAT:
				at = data.decode_u32(5)
				combat_at = at
				# Private income is sent directly, outside the shared batch set.
				if _in_window(at) and data[Combat.HEADER + 1] != Wire.Kind.INCOME:
					reliable.append(data.decode_u32(1))
		if _in_window(at):
			rx += data.size()
		super._receive(data)

	func _dispatch(data: PackedByteArray) -> void:
		if data[0] in [Wire.Kind.FRAME, Wire.Kind.STATE]:
			var at := data.decode_u32(1)
			if at <= _server_tick or _slot < 0:
				return
			# In the stress profiles only, reuse a sibling's validated roster
			# after exact byte comparison, never use a sibling's packet or ACK.
			# A reference connection in each worker always takes the full path.
			current = cache.select_frame(at)
			if not pilot and data == current.wire and current.members.has(_slot):
				var own: Dictionary = current.members[_slot]
				if own.team == _team and not own.bot:
					_last_receive = Time.get_ticks_msec()
					_server_tick = at
					_meter.snapshot(_server_tick, _last_receive)
					if own.life != _life:
						_new_life(own.life)
					last_copy = true
					snapshot.emit(current.rows)
					_combat.observe(current.rows, _slot, _dispatch)
					last_copy = false
					return
			assembling = data
		elif _in_window(combat_at):
			match data[0]:
				Wire.Kind.SHOT: shots += 1
				Wire.Kind.HURT: hits += 1
				Wire.Kind.FRAG: frags += 1
		super._dispatch(data)

	func _sync(roster: Array) -> void:
		if not last_copy:
			current.wire = assembling
			current.rows = roster
			current.members.clear()
			for row: Dictionary in roster:
				current.members[row.slot] = row
		var own: Dictionary = current.members[_slot]
		if live != own.life:
			live = own.life
			applied = 0
			actor.reset(own.position)
			base_yaw = own.yaw
			next_buy = 0
		actor.hp = own.hp
		if _in_window(_server_tick):
			frames += 1
			decoded += int(not last_copy)
			var previous := previous_frame if previous_frame else first - Wire.STATE_TICKS
			longest_gap = maxi(longest_gap, (_server_tick - previous) / Wire.STATE_TICKS - 1)
			previous_frame = _server_tick
			acknowledged += maxi(0, own.ack - applied)
			if own.hp > 0:
				lag = maxi(lag, _seq - own.ack)
			if frames % 10 == 1:
				sample_rtt.append(roundi(_peer.get_peer(1).get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME)))
		applied = own.ack
		reconcile(actor, own)
		reconcile_gear(actor, own)
		if own.hp > 0 and own.weapon == 1 and _ack > 0 and grant:
			standing = true

	func _physics_process(delta: float) -> void:
		super._physics_process(delta)
		if not live or _slot < 0 or actor.hp <= 0 or _life != live:
			return
		if not actor.has_weapon(1) and actor.credits >= Wire.Ballistics.price(1) and _server_tick >= next_buy:
			next_buy = _server_tick + HZ
			buy_weapon(1)
		var cmd := Command.new()
		var t := Engine.get_physics_frames() + 13 * index
		cmd.move = Vector2(.72 * cos(.067*t), .75 * sin(.067*t))
		actor.yaw = wrapf(base_yaw + .16 * cos(.021*t), -PI, PI)
		actor.pitch = -.035 + .025 * sin(.065*t)
		cmd.aim = (t % 175) < 50 and actor.can_aim()
		if actor.has_weapon(1) and actor.weapon != 1:
			cmd.switch_to = 1
			# InputWindow transmits the locally equipped number. The server
			# still verifies ownership, switch delay, cooldown and magazine.
			actor.weapon = 1
			actor.ballistics.profile = 1
		elif first and _server_tick >= first - 28 and _server_tick < last:
			cmd.shoot = actor.weapon == 1 or t % 2 == 0
		var before := _meter.outgoing
		var sequence := _seq
		submit(cmd, actor)
		if _in_window(_server_tick):
			sent += _seq - sequence
			tx += _meter.outgoing - before

	func report(ledger: Array) -> Dictionary:
		var arrived := true
		if reliable.size() == ledger.size():
			for i in reliable.size():
				if reliable[i] != int(ledger[i]):
					arrived = false
					break
		else:
			arrived = false
		longest_gap = maxi(longest_gap, (last - previous_frame) / Wire.STATE_TICKS - 1)
		return {"slot":_slot, "pilot":pilot, "tx_bytes":tx, "rx_bytes":rx, "largest":peak,
				"frames":frames, "full_decodes":decoded, "gap":longest_gap,
				"repair_parts":repairs, "batches":reliable.size(), "exact_batches":arrived,
				"shots":shots, "frags":frags, "hits":hits, "rtt_ms":sample_rtt,
				"sent":sent, "ack_steps":acknowledged, "max_lag":lag, "purchases":grant}

var run := Run.new()
var players: Array[Player] = []
var share := SharedFrame.new()
var job: Dictionary
var party := false
var leader := false

func _initialize() -> void:
	if not run.configure() or run.worker < 0:
		quit(2)
		return
	job = run.spec.workers[run.worker]
	party = job.room == "friends"
	leader = party and job.offset == 0
	_run.call_deferred()

func _die(message: String) -> void:
	printerr("FAIL dedicated worker ", run.worker, " ", message)
	quit(2)

func _wait(check: Callable, target: String) -> void:
	var deadline := Time.get_ticks_msec() + 35000
	while not check.call():
		await physics_frame
		if Time.get_ticks_msec() > deadline:
			_die("timeout " + target)
			return
		for p in players:
			if not p.reason.is_empty():
				_die(p.reason + " during " + target)
				return

func _open(index: int) -> Player:
	var p := Player.new()
	p.index = index
	p.pilot = players.is_empty() or int(job.count) <= 2
	p.cache = share
	root.add_child(p)
	players.append(p)
	var err := p.join_friends(Run.ADDRESS, run.port, "Bench%02d" % index) if party \
			else p.join_server(Run.ADDRESS, run.port, index % 2 if job.room == "quick" else -1)
	if err != OK:
		_die("open connection")
	return p

func _run() -> void:
	var first := int(job.offset)
	var total := int(job.count)
	var head: Player
	if leader:
		head = _open(0)
		await _wait(func(): return not head.room_state.is_empty(), "leader admission")
		var r := Rules.defaults()
		r.size = int(run.spec.size)
		r.bots = int(run.spec.friends) < 2 * int(run.spec.size)
		r.cash = 400
		r.limit = 0
		if not head.room_action("config", r):
			_die("configure")
			return
		await _wait(func(): return head.room_state.rules == r, "config confirmation")
		run.write("lobby")
	elif party:
		await _wait(func(): return run.exists("lobby"), "lobby")
	for i in range(1 if leader else 0, total):
		_open(first + i)
		if i % 5 == 4:
			for _t in 10:
				await physics_frame
	if party:
		await _wait(func(): return players.all(func(p):
			return p.room_state.get("players", []).size() == int(run.spec.friends)), "all friends")
		for p in players:
			if p != head and not p.room_action("ready", {"ready":true}):
				_die("ready request")
				return
		if leader:
			await _wait(func(): return head.room_state.can_start, "ready")
			if not head.room_action("start"):
				_die("start request")
				return
	await _wait(func(): return players.all(func(p): return p.standing), "PULSE and ACK")
	run.write("ready" + str(run.worker))
	await _wait(func(): return run.exists("window"), "server window")
	var limits := run.read("window")
	for p in players:
		p.first = int(limits.first)
		p.last = int(limits.last)
	await _wait(func(): return players.all(func(p): return p._server_tick >= p.last + 45), "drain")
	var ids: Array = run.read("ledger")[job.room].batches
	var data := []
	for p in players:
		data.append(p.report(ids))
	run.write("worker" + str(run.worker), {"players":data})
	await _wait(func(): return run.exists("leave"), "finish")
	for p in players:
		p.leave()
	for _t in 45:
		await physics_frame
	print("PASS dedicated worker ", run.worker)
	quit(0)
