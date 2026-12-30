extends "res://tests/party_client.gd"
## A desktop client and a touch client play a full duel and three rematches.
## Only client-visible snapshots, input and public room actions drive play.
const Wire = Run.ArenaLink.Wire
const Quick = preload("res://tests/full_rooms.gd").Player
const Bases = preload("res://logic/team_spawns.gd")
const Pilot = preload("res://logic/arena_bot.gd")
const DT := 1.0 / Wire.HZ
const HZ := int(Wire.HZ)

class Seat:
	var view: Run
	var peer: int
	var member: int
	var path := PackedVector2Array()
	var life := -1
	var aim := 0
	var delay := 0
	var checkpoint := Vector2.INF
	var blocked := 0
	var presses := 0
	var shot := 0
	var income := []
	var receipts := []
	var crossed := false

	func _init(client: Run) -> void:
		view = client
		peer = view.arena._peer.get_unique_id()
		member = view.arena._member
		view.arena.volley.connect(func(slot, _start, _ends, gun, _parity):
			if gun != 1:
				crossed = true
			if slot == view.local_slot:
				shot += 1)
		view.arena.income.connect(func(reason, amount): income.append([reason, amount]))
		view.arena.receipt.connect(func(item, allowed): receipts.append([item, allowed]))

	func begin(active: bool) -> void:
		view.set_physics_process(not active)
		if active:
			life = -1
			shot = 0
			presses = 0
			income.clear()

	func _route() -> void:
		life = view.life
		checkpoint = Vector2.INF
		aim = 0
		blocked = 0
		path.clear()
		if view.layout.arena == Run.Layout.LONG:
			var best := INF
			var spawn := 0
			for i in view.layout.team_spawn_count():
				var d := view.runner.position.distance_squared_to(view.layout.feet(i))
				if d < best:
					best = d
					spawn = i
			for p: Vector2 in view.layout.route(spawn, 0):
				path.append(Vector2(p.x, -p.y) / Run.Layout.UNITS)
		else:
			# Full. Follow the same surveyed approach as the local bot to Mid.
			var route: Array = Pilot.LANES[7].slice(0, 11)
			if view.local_team == 0:
				route = Pilot.LANES[0].slice(1, 6) + Pilot.LANES[1].slice(1) + route.slice(1)
			else:
				route.reverse()
			for p: Array in route:
				path.append(Vector2(p[0], -p[1]) / Run.Layout.UNITS)

	func _advance(cmd: Run.Command) -> void:
		var body := view.runner
		var here := Vector2(body.position.x, body.position.z)
		while not path.is_empty() and path[0].distance_to(here) < 0.24:
			path.remove_at(0)
		if path.is_empty():
			var line := [Vector2(33.7, -28), Vector2(33.7, -52.875)]
			if view.layout.arena == Run.Layout.FULL:
				line = [Vector2(-10, -10), Vector2(-10, -53.875)]
			path.append(line[0] if here.distance_to(line[0]) >= here.distance_to(line[1]) else line[1])
		var d := path[0] - here
		cmd.look.x = clampf(wrapf(d.angle() - body.yaw, -PI, PI), -0.13, 0.13)
		cmd.look.y = clampf(-body.pitch, -0.08, 0.08)
		cmd.move = d.rotated(-body.yaw - cmd.look.x).limit_length()
		cmd.sprint = d.length() > 1.0
		if here.distance_to(checkpoint) > 0.4:
			checkpoint = here
			blocked = 0
		blocked += 1
		if blocked > 27:
			cmd.sprint = false
			cmd.move = Vector2(-0.3, 1.0 if view.local_team else -1.0)
			if blocked >= 42:
				blocked = 0

	func _target() -> Vector3:
		for other: Dictionary in view.peers:
			if other.slot == view.local_slot or other.hp <= 0:
				continue
			var eye := view.runner.eye()
			var target: Vector3 = other.position + Vector3.UP * 1.55
			if eye.distance_to(target) < 38 and view.sight(eye, target):
				return target
		return Vector3.INF

	func _trigger() -> void:
		var event: InputEvent = InputEventScreenTouch.new() if view.mobile else InputEventMouseButton.new()
		if view.mobile:
			event.index = 2
			event.position = view.touch.fire
		else:
			event.button_index = MOUSE_BUTTON_LEFT
			event.position = view.get_viewport().get_visible_rect().get_center()
		event.pressed = true
		view._input(event)
		event.pressed = false
		view._input(event)
		presses += 1

	func step() -> void:
		if not view.online or view.mode != Run.Mode.PLAY:
			return
		var body := view.runner
		if body.hp <= 0:
			view.step(Run.Command.new(), DT)
			return
		if life != view.life:
			_route()
		var target := _target()
		if target.is_finite():
			aim += 1
			if aim >= delay and body.can_fire():
				_trigger()
		else:
			aim = 0
		var cmd := view.take_command()
		cmd.reload = body.ammo() == 0 and body.reload_ticks == 0
		if target.is_finite():
			var d := target - body.eye()
			var flat := Vector2(d.x, d.z)
			var look := Vector2(flat.angle(), atan2(d.y, flat.length())) - body.ballistics.aim()
			cmd.look = Vector2(clampf(wrapf(look.x - body.yaw, -PI, PI), -0.14, 0.14),
					clampf(look.y - body.pitch, -0.1, 0.1))
		else:
			_advance(cmd)
		view.step(cmd, DT)

var seats: Array[Seat] = []
var frags := [0, 0]
var previous := -1
var quick: Array[Quick] = []
var shots := 0

# The same endpoint keeps a second, independent Full duel live across the
# Long rematches. Quick players shoot DART upwards, friends use PULSE.
func _quick_play() -> void:
	for player in quick:
		if not player.generation:
			continue
		var body := player.body
		var cmd := Run.Command.new()
		cmd.move.y = sin(server.tick * 0.1)
		cmd.look.y = 1.32 - body.pitch
		cmd.shoot = server.tick % HZ == 0
		cmd.reload = body.ammo() == 0 and body.reload_ticks == 0
		body.run_tick(cmd, DT, server._sound)
		player.submit(cmd, body)
		if cmd.shoot and body.can_fire():
			body.kick_weapon()

func _parallel() -> void:
	server._rng.seed = 150107
	server.outgoing.connect(func(data, _reliable):
		if data[0] == Wire.Kind.SHOT:
			shots += 1)
	for i in 2:
		var player := Quick.new()
		_space().add_child(player)
		quick.append(player)
		_check(player.join_server(HOST, PORT) == OK, "concurrent Full client")
	physics_frame.connect(_quick_play)
	await _wait(30)
	_check(server.fighters.size() == 2, "quick duel full")

func _finish_quick() -> void:
	physics_frame.disconnect(_quick_play)
	await _wait()
	for player in quick:
		_check(player.reason.is_empty() and player.shots == shots and shots > 10, "isolated Full shots")
		_check(player.room_state.is_empty() and player.generation > 0, "isolated Full roster")
		player.leave()
	await _wait()
	_check(server.fighters.is_empty(), "quick duel cleanup")
	print("ENET parallel Full volleys=", shots)

func _event(data: PackedByteArray, _reliable: bool) -> void:
	if data[0] == Wire.Kind.FRAG:
		var killer := data[6] - 1
		_check(killer >= 0 and Wire.side(killer) != Wire.side(data[5]), "valid opposing kill")
		frags[Wire.side(killer)] += 1

func _controls(view: Run, mobile: bool) -> void:
	view.mobile = mobile
	view.touch.visible = mobile
	view.action.mobile = mobile
	view.armory._mobile = mobile
	view.options.bind(view)
	if mobile:
		view.touch.layout_controls()

func _check_rules(spec: Dictionary, phase: int, number: int) -> void:
	for seat in seats:
		var link := seat.view.arena
		var state := link.room_state
		_check(not seat.crossed, "no DART from parallel duel")
		_check(link._peer != null and link._peer.get_unique_id() == seat.peer and link._member == seat.member, "same connection")
		_check(state.phase == phase and state.round_id == number and state.rules == spec and state.host == seats[0].member, "same terms")

func _launch(number: int, spec: Dictionary, rematch: bool) -> void:
	frags.fill(0)
	if rematch:
		await _board(b, "again")
		await _board(a, "again")
	else:
		await _lobby(b, "primary")
		await _lobby(a, "primary")
	_check_rules(spec, Rules.COUNTDOWN, number)
	await _wait(225)
	_check_rules(spec, Rules.LIVE, number)
	_check(a.local_team != b.local_team and (not rematch or previous == b.local_team), "opposite bases on rematch")
	previous = a.local_team
	for s in seats:
		var view := s.view
		var body := view.runner
		_check(view.online and view.peers.size() == 2 and body.hp == 100 and not body.armor, "ready to play")
		_check(view.team_scores == [0, 0] and view.kills == 0 and view.deaths == 0 and not body.reload_ticks, "fresh scores and timers")
		if Rules.scenario(spec) == Rules.LONG_DUEL:
			_check(view.layout.arena == Run.Layout.LONG and not view.shop_enabled(), "Long with no shop")
			_check(body.weapon == 1 and body.ammo() == 30 and body.has_weapon(Run.Ballistics.PISTOL) and not body.credits, "fresh PULSE")
		# An earlier reaction follows the player through a pair, then swaps.
		s.delay = 15 + 5 * (((number - 1) / 2 + s.member) % 2)

func _play(full := false) -> void:
	for s in seats:
		s.begin(true)
	var room := server.party
	var before := shots
	for frame in 306 * HZ:
		if room.phase != Rules.LIVE or failed or (full and frags[0] + frags[1] > 0):
			break
		for s in seats:
			s.step()
		await physics_frame
	_check(shots > before and server.fighters.size() == 2, "Full is still firing")
	for s in seats:
		s.begin(false)
	await _wait()

func _results(number: int, spec: Dictionary) -> void:
	_check_rules(spec, Rules.RESULTS, number)
	var actual := server.party.state()
	var winner := int(frags[1] > frags[0])
	_check(maxi(frags[0], frags[1]) == 10 and actual.winner == winner, "ten genuine kills")
	for s in seats:
		var client := s.view
		var state := client.arena.room_state
		var board := client.party.board
		_check(board.is_visible_in_tree() and state.reason == Rules.LIMIT, "result screen")
		_check(board._title() == ("Победили красные" if winner == 0 else "Победили жёлтые"), "winner label")
		_check([board._state.red, board._state.yellow] == frags, "result board score")
		_check([state.red, state.yellow] == frags and state.winner == winner, "score and winner from server events")
		_check(s.shot > 0 and s.presses > 0 and s.income.is_empty(), "shots, no currency")
		for row: Dictionary in state.players:
			var side := Wire.side(row.slot)
			_check(row.kills == frags[side] and row.deaths == frags[1 - side], "personal result")
	print("ENET Long ", number, " desktop side=", previous, " score=", frags, " winner=", winner)

func _spend() -> void:
	for s in seats:
		var view := s.view
		_check(view.layout.arena == Run.Layout.FULL and view.shop_enabled()
				and view.runner.collision_mask == Run.Layout.mask(Run.Layout.FULL), "Full restored")
		var spot := server.party.fighters[s.peer].last_spawn
		_check(view.runner.position.distance_to(Bases.feet(view.local_team, spot)) < 0.15, "Full team spawn")
		_check(view.runner.credits == 150 and view.runner.weapon == Run.Ballistics.PISTOL
				and not view.runner.has_weapon(1), "Full starting wallet and DART")
		if view.mobile:
			_tap(view, view.touch.armory)
		else:
			_key(view, KEY_B)
		var menu := view.armory
		_check(view.mode == Run.Mode.ARMORY and menu.visible and not menu.free_prices, "paid armory")
		var button := menu.weapon_button(1)
		_tap(view, Rect2(menu._origin + button.position * menu._scale, button.size * menu._scale))
	await _wait(24)
	for s in seats:
		var view := s.view
		_check(view.mode == Run.Mode.PLAY and view.runner.credits == 0 and view.runner.weapon == 1, "PULSE spent last coins")
		_check(view.arena.buy_weapon(Run.Ballistics.LIGHT_SHIELD), "request unaffordable shield")
	await _wait()
	for s in seats:
		var wallet := server.party.fighters[s.peer].body
		_check(not wallet.credits and not wallet.armor and wallet.weapon == 1, "server refused overdraft")
		_check(s.receipts == [[1, true], [Run.Ballistics.LIGHT_SHIELD, false]], "purchase receipts")

func _full(number: int) -> void:
	await _card(a, Rules.CLASSIC)
	await _lobby(a, "bots")
	await _lobby(a, "cash")
	for i in Rules.TEAM_SIZES.size():
		if a.arena.room_state.rules.size == 1:
			break
		await _lobby(a, "size")
	var classic := Rules.defaults()
	classic.size = 1
	classic.bots = false
	classic.cash = 150
	await _launch(number, classic, false)
	await _spend()
	if failed:
		return
	await _play(true)
	_check(frags[0] + frags[1] == 1, "first Full kill")
	if failed:
		return
	await _wait(190)
	for s in seats:
		var view := s.view
		var won: bool = frags[view.local_team] == 1
		var reason := Run.Ballistics.Income.KILL if won else Run.Ballistics.Income.RESPAWN
		_check(view.team_scores == frags and s.income == [[reason, 150]], "one payout, no coins per hit")
		_check(view.runner.hp > 0 and view.runner.credits == 150 and view.runner.has_weapon(1) == won, "Full reward and loadout")
		if not won:
			_check(view.runner.weapon == Run.Ballistics.PISTOL, "loser back on DART")
	print("ENET Full ", frags, " income=", seats[0].income, " / ", seats[1].income)
	a.leave_match()
	await _wait()
	_check(b.party.board.is_visible_in_tree() and b.arena.room_state.reason == Rules.LEFT
			and b.arena.room_state.host == seats[1].member, "host left")
	await _board(b, "lobby")
	b.leave_match()
	await _wait()
	_check(server.party.members.is_empty(), "room empty")

func _run() -> void:
	PORT = 32990 + 2 * (OS.get_process_id() % 5)
	DISCOVERY = PORT + 1
	var space := _space()
	space.add_child(server)
	space.add_child(finder)
	_check(server.listen(HOST, PORT) == OK and finder.advertise(PORT, HOST, DISCOVERY) == OK, "loopback bind")
	if failed:
		return
	await _parallel()
	server.party._rng.seed = 150107
	server.party.outgoing.connect(_event)
	a = _client(true)
	b = _client()
	_controls(a, false)
	_controls(b, true)
	await _wait(5)
	await _enter(a, "Маяк")
	await _card(a, Rules.LONG_DUEL)
	await _enter(b, "Ветер")
	seats.assign([Seat.new(a), Seat.new(b)])
	var spec := Rules.preset(Rules.LONG_DUEL)
	for i in 4:
		await _launch(i + 1, spec, i > 0)
		await _play()
		if failed:
			return
		_results(i + 1, spec)
		if failed:
			return
	await _board(a, "lobby")
	await _full(5)
	await _finish_quick()
	if not failed:
		print("PASS ENet Long desktop + touch, three rematches, concurrent Full, shop, payouts and host exit")
	quit(int(failed))
