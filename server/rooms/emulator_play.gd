extends "res://server/rooms/meetings.gd"
## The PC half of the manual Android emulator walkthrough. Only the PC
## seat is automated. The APK joins through the ordinary Internet screen.
const EMULATOR_GATEWAY := "10.0.2.2"
const PULSE: int = Seat.Wire.Ballistics.Items.PULSE.id
# The other participant sometimes stands behind a spawn screen while
# operating the store. Sweep both approaches, respecting line of sight.
class Patrol extends Seat:
	var pass_index := 0

	func _route() -> void:
		super._route()
		pass_index = 0

	func _advance(cmd: Command) -> void:
		var here := Vector2(last.position.x, last.position.z)
		if _path.size() == 1 and _path[0].distance_to(here) < 0.30:
			var north := _path[0].y < -40.0
			var index := (4 if north else 0) + (2 if (pass_index / 2) % 2 else 0)
			pass_index += 1
			var route: Array = Layout.DATA[Layout.LONG].EXITS[index]
			var way := PackedVector2Array()
			for point: Vector2 in route:
				way.append(Vector2(point.x, -point.y) / Layout.UNITS)
			way.reverse()
			_path.append_array(way)
			var base := layout.feet(index)
			_path.append(way[-1].lerp(Vector2(base.x, base.z), 0.68))
			way.reverse()
			_path.append_array(way)
			for point: Vector2 in layout.route(index, 0).slice(route.size()):
				_path.append(Vector2(point.x, -point.y) / Layout.UNITS)
		super._advance(cmd)

var last_slot := -1
var guest_id := -1
var changed_life := 0
var guest_buy := false
var guest_ack := false

func _allocated(code: String, host: String, port: int, proof: PackedByteArray) -> void:
	# The broker advertises the emulator's alias for the host loopback.
	_check(host == EMULATOR_GATEWAY, "start the test broker with --advertise " + EMULATOR_GATEWAY)
	if not failed:
		super._allocated(code, HOST, port, proof)

func _observe(states: Array) -> void:
	var host := seats[0]
	if host.frames % 525 == 0:
		print("AVD_DUEL progress ", host.room_state.round_id, " ", host.team_scores,
				" shots=", host.shots, " hits=", host.hits)
	for record in states:
		if record.slot == host._slot:
			continue
		guest_ack = guest_ack or record.ack > 0
		if not changed_life:
			changed_life = record.life
		if host.room_state.round_id == 1 and record.life == changed_life and not guest_buy \
				and record.credits == 0 and record.weapon == PULSE:
			guest_buy = true
			print("AVD_DUEL companion bought PULSE with last credits")

func _play(host: Seat, index: int) -> void:
	var rules := Rules.preset(Rules.LONG_DUEL)
	if index == 1:
		rules = Rules.defaults()
		rules.merge({"size": 1, "arena": Seat.Layout.LONG, "bots": false, "cash": 150, "limit": 10}, true)
	if index == 2:
		await create_timer(10.0).timeout
		_check(host.room_action("lobby"), "back to lobby")
		await _until(func(): return host.phase() == Rules.LOBBY, "return from shopping match")
	if index <= 2:
		_check(Rules.valid(rules) and host.room_action("config", rules), "configure")
		await _until(func(): return host.room_state.rules == rules, "shared rules")
		layout.configure(Rules.arena(rules), false)
	host.reset_match()
	guest_ack = false
	changed_life = 0
	print("AVD_DUEL waiting for guest ", index, " of 5")
	await _until(func():
		return host.room_state.players.size() == 2 and host.room_state.can_start, "guest ready", 480)
	if failed:
		return
	for row in host.room_state.players:
		if row.id != host._member:
			if guest_id < 0:
				guest_id = row.id
			_check(row.id == guest_id, "guest identity")
	_check(host.room_action("again" if index > 2 else "start"), "start round")
	await _until(func(): return host.phase() == Rules.LIVE and host.frames >= 7, "first frame")
	if failed:
		return
	_check(host.room_state.red == 0 and host.room_state.yellow == 0 and host.room_state.round_id == index, "reset")
	_check(index <= 2 or abs(last_slot - host._slot) == Seat.Wire.TEAM_SIZE, "teams exchange bases")
	last_slot = host._slot
	print("AVD_DUEL start ", index, " host slot ", last_slot)
	if index == 1:
		_check(host.last.credits == 150 and host.buy_weapon(PULSE), "last credits")
		await _until(func(): return host.last.credits == 0 and host.body.has_weapon(PULSE), "purchase reflected")
		var equip := Seat.Command.new()
		equip.switch_to = PULSE
		host.body.select(PULSE, null)
		host.submit(equip, host.body)
		await _until(func(): return host.last.weapon == PULSE, "equip PULSE")
		# Send neutral input while the second player uses the real shop.
		var until := Time.get_ticks_msec() + 120000
		while not guest_buy and Time.get_ticks_msec() < until and host.phase() == Rules.LIVE:
			host.submit(Seat.Command.new(), host.body)
			await physics_frame
		_check(guest_buy, "guest bought PULSE before first death")
	if failed:
		return
	host.playing = true
	await _until(func(): return host.phase() == Rules.RESULTS, "score limit", 220)
	host.playing = false
	if failed:
		return
	var s := host.room_state
	_check(s.reason == Rules.LIMIT and maxi(s.red, s.yellow) == s.rules.limit, "limit")
	_check(s.winner == int(s.yellow > s.red), "winner")
	_check(host.shots > 0 and host.hits > 0 and host.acknowledged and guest_ack, "combat and input ACKs")
	_check(s.players.size() == 2, "no replacements")
	for row in s.players:
		_check(not row.left and not row.away and row.id in [host._member, guest_id], "two humans")
	print("AVD_DUEL result ", index, " red=", s.red, " yellow=", s.yellow,
			" winner=", s.winner, " frames=", host.frames, " hits=", host.hits)

func _run() -> void:
	_check(scenario == "duel" and bridge.is_empty(), "use local test mode")
	await _add(Patrol.new())
	if failed:
		return
	var host := _host()
	host.snapshot.connect(_observe)
	# The invitation stays in the local operator's console.
	print("AVD_DUEL invitation ", invitation)
	for index in range(1, 6):
		await _play(host, index)
		if failed:
			return
	print("PASS AVD_DUEL shopping + Long + three rematches, ", checks, " checks")
	await create_timer(12.0).timeout
	host.leave()
	await process_frame
	quit()
