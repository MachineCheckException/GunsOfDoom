extends SceneTree
## Exercise both codecs without opening a socket. The real ENet compatibility
## and impaired-path tests are separate, so truncation checks stay deterministic.
const Server = preload("res://logic/arena_server.gd")
const Frame = preload("res://logic/net_frame.gd")
const InputWindow = preload("res://logic/net_input.gd")
const Meter = preload("res://logic/net_meter.gd")
const Wire = preload("res://logic/net_wire.gd")
const Guns = Wire.Ballistics
const Command = preload("res://logic/controls.gd")
const DT := 1.0 / 70.0
var host := Server.new()
var failed := false

func _initialize() -> void:
	root.add_child(host)
	_run.call_deferred()

func _check(ok: bool, why: String) -> void:
	if not ok and not failed:
		failed = true
		printerr("FAIL protocol: ", why)

func _frames() -> void:
	var room := host.teams
	room.claim(17, 0)
	room.claim(19, 1)
	var actors := room.fighters.values()
	var scores: Array[int] = [4294967295, 70123]
	for f: Server.Fighter in actors:
		var i := f.slot
		f.body.position = Vector3(i - 6.12345, 0.0019, i * -1.811)
		f.body.velocity = Vector3(-2.01, 0, 7.04) if i & 1 else Vector3.ZERO
		if i & 2:
			f.body.velocity.y = -31.992
			f.body.crouched = true
		f.body.owned_mask = Wire.Ballistics.ALL_WEAPONS
		f.body.weapon = 1 + i % Wire.Ballistics.WEAPON_COUNT
		for j in 6:
			f.body.magazines[j] = [0, 7, 30, 11, 23, 100 - i][j]
		f.body.armor = 0 if f.bot else (i % 51)
		f.body.credits = Guns.MAX_CREDITS - i
		f.body.spin = i % (Guns.RAMP_MAX + 1)
		f.body.cooldown = 42
		var phase := float(i) / (Wire.TEAM_SLOTS - 1)
		f.body.yaw = lerpf(-PI, PI, phase)
		f.body.pitch = lerpf(1.49, -1.49, phase)
		f.life = 70000 + i if i & 1 else i + 1
		f.ack = 0 if f.bot else 4000001234
		f.kills = [0, 17, 255, 256, 65535][i % 5]
		f.deaths = f.kills
		f.body.hp = 0 if i in [3, 5] else 100 - i
		f.respawn = 1.857 if f.body.hp == 0 else 0.0
		f.body.reload_ticks = mini(Guns.reload_duration(f.body.weapon), 69) if f.body.hp > 0 and i % 4 != 2 else 0
	var frame := Frame.encode(7654321, actors, scores)
	var recovered := Frame.players(frame)
	_check(frame[0] == Wire.Kind.FRAME and frame.size() < 33 * Wire.TEAM_SLOTS
			and recovered.size() == Wire.TEAM_SLOTS, "packed roster")
	if failed:
		return
	for i in actors.size():
		var f: Server.Fighter = actors[i]
		var state: Dictionary = recovered[i]
		_check(state.slot == f.slot and state.team == f.team and state.bot == f.bot, "identity")
		_check(state.tick == 7654321 and state.life == f.life and state.ack == f.ack, "counters")
		_check(state.kills == f.kills and state.deaths == f.deaths and state.hp == f.body.hp, "stats")
		_check(state.weapon == f.body.weapon and state.crouched == f.body.crouched, "stance")
		_check(state.reload_ticks == f.body.reload_ticks, "reload animation")
		if not f.bot:
			_check(state.gear == f.body.gear() and state.credits == f.body.credits, "wallet and ammo")
		_check(state.position.distance_to(f.body.position) < 0.0034, "position precision")
		_check(state.velocity.distance_to(f.body.velocity) < 0.0034, "velocity precision")
		_check(absf(state.yaw - f.body.yaw) < 0.00005 and absf(state.pitch - f.body.pitch) < 0.000025, "aim")
		_check(absf(state.respawn - f.respawn) < DT * 0.51, "respawn time")
	_check(frame.decode_u32(frame.size() - 8) == scores[0] and frame.decode_u32(frame.size() - 4) == scores[1], "team score")
	for length in frame.size():
		_check(Frame.players(frame.slice(0, length)).is_empty(), "truncated roster %d" % length)
	var invalid := frame.duplicate()
	invalid.append(0)
	_check(Frame.players(invalid).is_empty(), "trailing bytes")
	invalid = frame.duplicate()
	invalid[Frame.HEADER] |= 0xf0
	invalid[Frame.HEADER + 2] |= Frame.SLOT_HIGH
	_check(Frame.players(invalid).is_empty(), "invalid slot")
	invalid = frame.duplicate()
	invalid[Frame.HEADER + 2] |= Frame.STATS | Frame.WIDE_STATS
	_check(Frame.players(invalid).is_empty(), "ambiguous stats")
	# A compact bot carries no gear block. Reject impossible IDs before
	# looking up the optional reload timer, even on this fast path.
	var first_bot := actors.find_custom(func(f): return f.bot)
	var sorted := actors.duplicate()
	sorted.push_front(sorted.pop_at(first_bot))
	invalid = Frame.encode(99, sorted, scores)
	invalid[Frame.HEADER] |= 4
	invalid[Frame.HEADER + 2] |= Frame.WEAPON_HIGH | 128
	invalid[Frame.HEADER + Frame.BASE] = 0
	_check(Frame.players(invalid).is_empty(), "invalid compact bot weapon")
	var saved_slot: int = actors[1].slot
	actors[1].slot = actors[0].slot
	_check(Frame.players(Frame.encode(99, actors, scores)).is_empty(), "duplicate slot")
	actors[1].slot = saved_slot
	actors[0].body.position.x = -142.5
	var fallback := Frame.encode(99, actors, scores)
	var full := Wire.players(fallback)
	_check(fallback[0] == Wire.Kind.STATE and fallback.size() == 4153 and full.size() == actors.size()
			and full[0].position.x == -142.5, "large map fallback")
	for i in full.size():
		_check(full[i].gear == actors[i].body.gear() and full[i].credits == actors[i].body.credits
				and full[i].weapon == actors[i].body.weapon, "full roster equipment")
	_parts(fallback, frame)
	_maximum(actors, scores)
	room.release(17)
	room.release(19)

func _maximum(actors: Array, scores: Array[int]) -> void:
	# Force every optional field, including the 32-bit life escape and all
	# 60 wallets. This record size is also the encoder's allocation bound.
	for f: Server.Fighter in actors:
		f.bot = false
		f.life = 0xffffffff
		f.ack = 0xffffffff
		f.kills = 65535
		f.deaths = 65535
		f.respawn = 0.0
		f.body.position = Vector3(3, 5, 7)
		f.body.velocity = Vector3(8, 9, 10)
		f.body.weapon = Guns.RIVET
		f.body.owned_mask = 63
		f.body.hp = 100
		f.body.reload_ticks = 245
		f.body.armor = Guns.MAX_SHIELD
		f.body.spin = Guns.RAMP_MAX
		f.body.credits = Guns.MAX_CREDITS
	var frame := Frame.encode(123, actors, scores)
	var parts := Frame.packets(frame)
	_check(frame.size() == 2654 and parts.size() == 3, "maximum compact roster")
	var assembly := Frame.Assembly.new()
	var assembled := PackedByteArray()
	parts.reverse()
	for part in parts:
		_check(part.size() <= Wire.PACKET_LIMIT, "maximum compact fragment")
		assembled = assembly.accept(part, 0)
	var states := Frame.players(assembled)
	_check(assembled == frame and states.size() == Wire.TEAM_SLOTS, "maximum compact reassembly")
	for i in states.size():
		var state: Dictionary = states[i]
		_check(state.weapon == Guns.RIVET and state.gear == actors[i].body.gear() and state.credits == Guns.MAX_CREDITS
				and state.reload_ticks == 245 and state.life == 0xffffffff and state.ack == 0xffffffff, "maximum compact inventory")

func _parts(first: PackedByteArray, second: PackedByteArray) -> void:
	var assembly := Frame.Assembly.new()
	var a := Frame.packets(first)
	var b := Frame.packets(second)
	_check(a.size() == 4 and b.size() == 2, "large state split bounds")
	if failed:
		return
	for part in a + b:
		_check(part.size() <= Frame.PACKET_LIMIT, "oversize datagram")
	_check(assembly.accept(a[3], 0).is_empty() and assembly.accept(a[2], 0).is_empty()
			and assembly.accept(a[0], 0).is_empty(), "partial frame")
	_check(assembly.accept(a[0], 0).is_empty(), "duplicate part")
	_check(assembly.accept(a[1], 0) == first, "reordered full state")
	assembly = Frame.Assembly.new()
	_check(assembly.accept(a[0], 0).is_empty() and assembly.accept(b[1], 0).is_empty(), "loss across ticks")
	_check(assembly.accept(a[1], 0).is_empty(), "late old part")
	_check(assembly.accept(b[0], 0) == second, "next independent update")
	_check(assembly.accept(b[1], second.decode_u32(1)).is_empty(), "expired part")
	assembly = Frame.Assembly.new()
	for i in a[0].size():
		_check(assembly.accept(a[0].slice(0, i), 0).is_empty(), "truncated part")
	var bad: PackedByteArray = a[0].duplicate()
	bad[7] = 255
	_check(assembly.accept(bad, 0).is_empty(), "bad part number")
	bad = a[0].duplicate()
	bad.encode_u16(5, 65535)
	_check(assembly.accept(bad, 0).is_empty(), "oversized assembly")
	bad = a[0].duplicate()
	bad[Frame.PART_HEADER] = Wire.Kind.PART
	_check(assembly.accept(bad, 0).is_empty() and assembly.accept(a[1], 0).is_empty()
			and assembly.accept(a[2], 0).is_empty() and assembly.accept(a[3], 0).is_empty(), "nested fragment")
	var duel := Wire.welcome(1)
	_check(Frame.packets(duel) == [duel], "small packet unchanged")

func _inputs() -> void:
	var f := host._create_fighter(37)
	var body := f.body
	var writer := InputWindow.new()
	var reader := InputWindow.new()
	var cmd := Command.new()
	var packet: PackedByteArray
	host.tick = 90
	for n in range(1, 10):
		cmd.move = Vector2(-1, 1).normalized() if n < 7 else Vector2.RIGHT
		cmd.sprint = true
		cmd.shoot = n == 4
		cmd.jump = n == 5
		cmd.reload = n == 6
		body.weapon = 4 if n > 6 else 1
		body.yaw = 0.14 * n if n < 7 else -PI
		body.pitch = 1.49
		_check(writer.push(cmd, body, 50 + n), "active input must leave immediately")
		packet = writer.encode(f.life, n)
		if n <= 3:
			host._inputs(f, packet)
	# All intermediate packets after #3 were lost, including both tap edges.
	_check(reader.unpack(packet, 90) == InputWindow.WINDOW, "history length")
	_check(reader.seen_tick(0) == 54 and reader.seen_tick(5) == 59, "view timing")
	_check(reader.command(0).shoot and reader.command(1).jump and not reader.command(2).jump, "recovered taps")
	_check(reader.command(2).reload and not reader.command(3).reload and reader.command(5).switch_to == 4 and reader.command(5).move == Vector2.RIGHT, "late weapon and axes")
	_check(reader.command(0).move.distance_to(Vector2(-1, 1).normalized()) < 0.00003, "stick precision")
	_check(absf(reader.command(5).look.x + PI) < 0.00005, "absolute yaw")
	f.queue.clear()
	for length in packet.size():
		var part := packet.slice(0, length)
		_check(reader.unpack(part, 90) == 0, "truncated batch %d" % length)
		host._inputs(f, part)
	_check(f.received == 3 and f.queue.is_empty(), "atomic rejection")
	var bad := packet.duplicate()
	bad[InputWindow.HEADER] |= InputWindow.SAME_VIEW
	_check(reader.unpack(bad, 90) == 0, "missing reference for view")
	bad = packet.duplicate()
	bad[InputWindow.HEADER + 1] = 128
	_check(reader.unpack(bad, 90) == 0, "invalid buttons")
	bad = packet.duplicate()
	bad.encode_s16(InputWindow.HEADER + 2, 32767)
	bad.encode_s16(InputWindow.HEADER + 4, 32767)
	_check(reader.unpack(bad, 90) == 0, "overspeed axes")
	bad = packet.duplicate()
	bad.encode_s16(InputWindow.HEADER + 8, 32767)
	_check(reader.unpack(bad, 90) == 0 and reader.unpack(packet, 58) == 0, "invalid pitch or future tick")
	bad = packet.duplicate()
	bad.append(0)
	_check(reader.unpack(bad, 90) == 0, "trailing command")
	host._inputs(f, packet)
	host._inputs(f, packet)
	_check(f.received == 9 and f.queue.size() == 6 and f.queue.front().seq == 4, "deduplication")
	_check(f.queue[0].cmd.shoot and f.queue[1].cmd.jump, "authoritative input order")
	_check(reader.unpack(writer.encode(f.life, 9, 8), 90) == 1, "skip confirmed history")
	host._spawn(f)
	host._inputs(f, packet)
	_check(f.received == 0 and f.queue.is_empty(), "old life can't move or shoot")
	writer.clear()
	writer.push(Command.new(), body, 86)
	_check(reader.unpack(writer.encode(f.life, 1), 90) == 1 and not reader.command(0).shoot, "fresh history")
	_weapons(f)
	_extended(f)

func _extended(f: Server.Fighter) -> void:
	var scores: Array[int] = [3, 5]
	f.body.reset_inventory(true)
	f.body.hp = Wire.MAX_HP
	f.body.armor = 49
	f.body.credits = 441
	f.body.spin = 29
	var copy := Wire.Runner.new()
	for id in range(1, Guns.WEAPON_COUNT + 1):
		var cap := Guns.capacity(id)
		if id != Guns.BLADE:
			f.body.magazines[id - 1] = cap / 2
		f.body.weapon = id
		var compact := Frame.encode(9, [f], scores)
		var full := Wire.state(9, [f], scores)
		for state: Dictionary in Frame.players(compact, true) + Wire.players(full, true):
			copy.restore_gear(state)
			_check(copy.magazines == f.body.magazines and copy.owned_mask == Guns.ALL_WEAPONS
					and state.ammo == copy.ammo() and state.hp == Wire.MAX_HP, "extended inventory round trip")
		_check(Frame.players(compact, true).size() == 1 and Wire.players(full, true).size() == 1, "extended roster")
		_check(Frame.players(compact.slice(0, -1), true).is_empty(), "truncated extension")
		full[5 + 60] = 16
		_check(Wire.players(full, true).is_empty(), "high HP padding")
		full[5 + 60] = 2
		full[5 + 68] = 128
		_check(Wire.players(full, true).is_empty(), "high inventory padding")
	copy.free()
	f.body.hp = 100

func _weapons(f: Server.Fighter) -> void:
	var body := f.body
	body.reset_inventory(true)
	body.armor = Guns.MAX_SHIELD
	body.credits = Guns.MAX_CREDITS
	body.cooldown = 43
	body.spin = Guns.RAMP_MAX
	var writer := InputWindow.new()
	var reader := InputWindow.new()
	var cmd := Command.new()
	cmd.aim = true
	cmd.reload = true
	cmd.shoot = true
	for weapon in range(1, Guns.WEAPON_COUNT + 1):
		body.weapon = weapon
		body.owned_mask = 63 if weapon <= 6 else Guns.ALL_WEAPONS
		body.reload_ticks = Guns.reload_duration(weapon)
		var raw := Wire.input_frame(cmd, body, 10, true)
		var decoded := Wire.decode_input(raw, 0, true)
		_check(decoded and decoded.switch_to == weapon and decoded.aim and decoded.shoot and decoded.reload,
				"full input weapon %d" % weapon)
		_check(writer.push(cmd, body, 10, true), "weapon batch")
		var full := Wire.state(10, [f])
		var packed := Frame.encode(10, [f], [])
		var states := Wire.players(full) + Frame.players(packed)
		_check(states.size() == 2, "both inventory layouts")
		for state: Dictionary in states:
			_check(state.weapon == weapon and state.gear == body.gear() and state.credits == Guns.MAX_CREDITS
					and state.reload_ticks == body.reload_ticks, "snapshot weapon %d" % weapon)
		if weapon == Guns.RIVET:
			_check(body.ammo() == 100 and body.reload_ticks == 245, "RIVET capacity and reload time")
			# Pin the bytes independently of either reader. All guns loaded,
			# cooldown 43, every unlock, shield 50, spin 36 and max credits.
			var fixture := PackedByteArray([0xde, 0x7b, 0xef, 0xc9, 0xeb, 0x2f, 0x93, 0xff, 0xff, 0x3f])
			var gear_at := Frame.HEADER + Frame.BASE + 4
			_check(full.slice(55, 65) == fixture and packed.slice(gear_at, gear_at + 10) == fixture, "revision 23 byte layout")
			_corrupt_gear(full, false)
			_corrupt_gear(packed, true)
			raw[0] |= 48
			raw[21] = 3
			_check(not Wire.decode_input(raw, 0, true), "shield is not a weapon")
		var step := writer.encode(f.life, weapon, weapon - 1)
		_check(reader.unpack(step, 10, true) == 1 and reader.command(0).switch_to == weapon, "full weapon mask")
	writer.clear()
	for id in range(1, 7):
		body.weapon = id
		writer.push(cmd, body, 10, true)
	var batch := writer.encode(f.life, 6)
	_check(reader.unpack(batch, 10, true) == 6, "six different choices in one window")
	for i in 6:
		var choice := reader.command(i)
		_check(choice.switch_to == i+1 and choice.aim and choice.reload and choice.shoot, "compact input weapon %d" % (i+1))
	writer.clear()
	for id in [2, 6, 2, 6, 2, 6]:
		body.weapon = id
		writer.push(cmd, body, 10, true)
	batch = writer.encode(f.life, 6)
	_check(batch.size() == InputWindow.HEADER + InputWindow.STRIDE + 5 and reader.unpack(batch, 10, true) == 6,
			"SCATTER and RIVET share the low weapon bits")
	for i in 6:
		_check(reader.command(i).switch_to == (6 if i & 1 else 2), "extension lost on repeated movement")
	batch[InputWindow.HEADER + 1] |= 48
	batch[13] |= 128
	batch.insert(InputWindow.HEADER, 63)
	_check(reader.unpack(batch, 10, true) == 0, "invalid extended weapon on repeated movement")

func _corrupt_gear(data: PackedByteArray, compact: bool) -> void:
	var base := Frame.HEADER + Frame.BASE + 4 if compact else 5 + 50
	var timer := base + Wire.GEAR_BYTES if compact else base - 1
	# Individual out-of-range fields, including each reserved wallet bit.
	for field in [[base, data[base] | 31], [base + 3, (101 << 1) | (data[base + 3] & 1)],
			[base + 4, data[base + 4] | 63], [base + 5, data[base + 5] & 0xf7],
			[base + 5, data[base + 5] & 0xfb], [base + 5, data[base + 5] | 0xf0],
			[base + 6, (37 << 2) | (data[base + 6] & 3)], [base + 9, 64], [base + 9, 128], [timer, 246]]:
		var bad := data.duplicate()
		bad[field[0]] = field[1]
		_check((Frame.players(bad) if compact else Wire.players(bad)).is_empty(), "invalid gear at %d" % field[0])

func _events() -> void:
	var record := Wire.frag(471, 59, 0, Wire.Ballistics.PIKE, 1)
	var fall := Wire.frag(551, 0, -1, 0, 0)
	_check(Wire.valid_frag(record, 60) and not Wire.valid_frag(record, 2) and Wire.valid_frag(fall, 2), "frag limits")
	for cause in [Guns.HAMMER, preload("res://logic/ordnance.gd").FIRE, preload("res://logic/ordnance.gd").FRAG]:
		_check(Wire.valid_frag(Wire.frag(100, 0, -1, cause, 0), 2), "self blast cause")
	for bad_record in [Wire.frag(100, 0, -1, 1, 0), Wire.frag(100, 0, 1, 0, 0),
			Wire.frag(100, 0, 1, 5, 3), Wire.frag(100, 0, 60, 5, 0), record.slice(0, 8)]:
		_check(not Wire.valid_frag(bad_record, 60), "invalid elimination")
	var shot := Wire.shot(Wire.TEAM_SLOTS - 1, Vector3.ZERO, PackedVector3Array([Vector3.FORWARD]), Guns.RIVET)
	_check(Wire.endpoints(shot) == PackedVector3Array([Vector3.FORWARD]), "RIVET endpoint")
	var friendly := Wire.hurt(0, 1, 22, Vector3.ZERO, 1, true, Wire.SHIELD_BROKEN, true)
	_check(Wire.valid_hurt(22, friendly[16]) and friendly[16] & Wire.FRIENDLY_HIT and ((friendly[16] >> 3) & 3) == Wire.SHIELD_BROKEN, "friendly shield hit")
	_check(not Wire.valid_hurt(22, friendly[16] | 64) and not Wire.valid_hurt(22, friendly[16] | (3 << 3)), "unknown damage flags")
	var hurt := Wire.hurt(0, Wire.TEAM_SLOTS - 1, 22, Vector3.ZERO)
	var group := PackedByteArray([Wire.Kind.EVENTS, shot.size()])
	group.append_array(shot)
	group.append(hurt.size())
	group.append_array(hurt)
	_check(Wire.events(group) == [shot, hurt], "ordered events from last team slot")
	var batch := group.duplicate()
	batch.append(record.size())
	batch.append_array(record)
	_check(Wire.events(batch) == [shot, hurt, record], "lethal impact precedes notification")
	batch[-1] = 4
	_check(Wire.events(batch).is_empty(), "invalid frag cannot leak a partial group")
	_check(Wire.events(group.slice(0, group.size() - 1)).is_empty(), "partial event group")
	var bad := group.duplicate()
	bad[2] = Wire.Kind.EVENTS
	_check(Wire.events(bad).is_empty(), "no nested events")
	bad = group.duplicate()
	bad[1] = 0
	_check(Wire.events(bad).is_empty(), "empty event")
	bad = group.duplicate()
	bad[4] = 2
	_check(Wire.events(bad).is_empty(), "truncated scatter")

func _meter() -> void:
	var meter := Meter.new()
	meter.snapshot(4, 2000)
	meter.incoming = 3500
	meter.outgoing = 1000
	meter.correction(Vector3(0, 0.08, 0))
	meter.correction(Vector3(0.01, 0, 0))
	for i in range(1, 36):
		if i != 12:
			meter.snapshot(4 + i * 2, 2000 + roundi(i * 200.0 / 7.0))
	var stats := meter.read(33)
	_check(stats.rtt_ms == 33 and stats.jitter_ms < 1 and absf(stats.correction_cm - 8) < 0.001, "peak correction and jitter")
	_check(stats.down_bps == 3500 and stats.up_bps == 1000 and absf(stats.loss_pct - 100.0 / 36) < 0.001, "rates and gaps")
	meter.snapshot(76, 2029 + 1000)
	meter.snapshot(146, 4029)
	_check(meter.read(0).correction_cm == 0 and meter.incoming == 0, "measurement reset")

func _payments() -> void:
	var link := preload("res://logic/arena_link.gd").new()
	root.add_child(link)
	var got: Array[Vector2i] = []
	link.income.connect(func(reason, amount): got.append(Vector2i(reason, amount)))
	var packet := Wire.income(Guns.Income.KILL, 150)
	link._receive(packet)
	_check(got.is_empty(), "no income notification before admission")
	link._slot = 0
	for data in [packet.slice(0, 2), packet + PackedByteArray([0]), Wire.income(255, 75),
			Wire.income(Guns.Income.ASSIST, 76), Wire.income(Guns.Income.RESPAWN, 151),
			Wire.income(Guns.Income.KILL, 0), Wire.income(Guns.Income.KILL, 151)]:
		link._receive(data)
	_check(got.is_empty(), "invalid income notifications rejected")
	link._receive(packet)
	link._receive(Wire.income(Guns.Income.ASSIST, 75))
	link._receive(Wire.income(Guns.Income.RESPAWN, 112))
	_check(got == [Vector2i(Guns.Income.KILL, 150), Vector2i(Guns.Income.ASSIST, 75),
		Vector2i(Guns.Income.RESPAWN, 112)], "private income notifications")
	link.queue_free()

func _run() -> void:
	_check(Engine.physics_ticks_per_second == Wire.HZ, "engine and protocol clock must agree")
	_check(Wire.hello()[5] == Wire.REVISION and Wire.hello(1)[5] == Wire.REVISION and Wire.options()[5] == Wire.REVISION, "negotiated revision")
	_frames()
	_events()
	_payments()
	_inputs()
	_meter()
	if not failed:
		print("PASS: revision ", Wire.REVISION, ", expanded kits, 60 inventories, bounded fragments, input recovery, malformed packets and ACKs")
	quit(1 if failed else 0)
