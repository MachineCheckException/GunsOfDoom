extends SceneTree
## Deterministic room transitions, loadout and wire checks. Unscripted combat
## has a separate harness in royale_battle.gd.
const Room = preload("res://logic/party_match.gd")
const Rules = Room.Rules
const Packet = preload("res://logic/party_wire.gd")
const Frame = preload("res://logic/net_frame.gd")
const Mode = preload("res://logic/royale_match.gd")
const Zone = Mode.Zone
const Gear = Room.FloorGear
const DT := 1.0 / Room.Wire.HZ
var room := Room.new()
var mode: Mode
var step := 0
var checks := 0
var states := 0
var failures := 0
var largest := 0

func _initialize() -> void:
	var world := StaticBody3D.new()
	var hull := CollisionShape3D.new()
	hull.shape = Room.MAP_SHAPE
	world.add_child(hull)
	root.add_child(world)
	root.add_child(room)

func _check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		if failures < 10:
			printerr("FAIL ROYALE step=", step, " tick=", room.tick, " ", why)
		failures += 1

func _advance(count := 1) -> void:
	for i in count:
		room.tick += 1
		room.step(DT)

func _state() -> Dictionary:
	var parts := Packet.packets(room.state())
	_check(parts.size() == 1, "fragmentation")
	largest = maxi(largest, parts[0].size())
	var shown := Packet.state(parts[0], room.host)
	_check(not shown.is_empty() and shown.get("rules") == room.rules, "packet")
	if shown.is_empty():
		return {}
	_check(shown.objective.out == mode.status.out and shown.objective.points == mode.status.points,
			"survivor mask or result points")
	_check(shown.objective.marks == mode.status.marks, "ring marks")
	if room.phase == Rules.LIVE:
		var team := room.fighters.values()
		var raw := Room.Wire.state(room.tick, team, room.scores)
		var compact := Frame.encode(room.tick, team, room.scores)
		_check(Room.Wire.players(raw, true).size() == team.size(), "invalid motion states")
		_check(Frame.players(compact, true).size() == team.size(), "invalid compact states")
		_check(Room.FloorGear.unpack(room.ground.packet(room.tick)).get("items", {}).size() == room.ground.items.size(),
				"floor packet")
		var sample := Zone.new()
		_check(sample.sample(shown.objective, shown.tick) and sample.center.is_equal_approx(mode.zone.center)
				and sample.radius == mode.zone.radius, "wrong ring on reconnect")
	states += 1
	return shown

func _start(count := 6, humans := 6, seed_value := 709) -> void:
	for peer in room.members.keys():
		room.depart(peer)
	room._rng.seed = seed_value
	var rules := Rules.preset(Rules.ROYALE)
	rules.size = count
	_check(Rules.valid(rules) and Rules.capacity(rules) == count and Rules.minimum(rules) == 1, "seats")
	_check(Rules.arena(rules) == Room.Layout.FULL and not Rules.shop_enabled(rules), "full map and no store")
	_check(Rules.single_primary(rules) and room.admit(100, "Первый") == 1, "join host")
	_check(room.act(100, "config", rules).is_empty(), "config")
	for i in range(1, humans):
		_check(room.admit(100 + i, "Игрок%d" % i) == i + 1, "join")
		_check(room.act(100 + i, "ready", {"ready": true}).is_empty(), "ready")
	if count == humans:
		_check(room.admit(140, "Лишний") == 0, "overflow")
	_check(room.act(100, "start", {}).is_empty(), "start")
	_advance(Room.COUNTDOWN_TICKS)
	mode = room.variant
	_check(room.phase == Rules.LIVE and room.fighters.size() == count and not room.devices, "live count")
	_check(room.ground.enabled and room.ground.items.size() == Zone.LANDINGS.size(), "supply count")
	var seen := {}
	for f in room.fighters.values():
		_check(not seen.has(f.last_spawn), "reused spawn")
		seen[f.last_spawn] = true
		_check(f.team == -1 and f.bot == (f.slot >= humans), "controller")
		_check(f.body.weapon == 5 and f.body.single_primary and f.body.has_weapon(7), "starting gear")
		if not f.bot:
			var box: Vector3 = Zone.LANDINGS[f.last_spawn][1] + Vector3.UP * .13
			var forward := Vector3(cos(f.body.yaw), 0, sin(f.body.yaw)) * cos(f.body.pitch)
			forward.y = sin(f.body.pitch)
			_check(forward.angle_to(box - f.body.eye()) < deg_to_rad(22.0), "starting weapon in frame")
		_check(f.body.credits == 0 and not room.buy(f, Room.Wire.buy(f.life, 1, 0)), "no purchase")
	var view := _state()
	_check(view.players.size() == count and view.red == count and view.seconds == 120, "visible count")
	_check(view.objective.stage == 1 and not view.objective.out, "initial stage")

func _rules() -> void:
	for count in range(1, 16):
		var rules := Rules.preset(Rules.ROYALE)
		rules.size = count
		_check(Rules.valid(rules) == (count >= 6 and count <= 12), "configured count %d" % count)
		rules.bots = false
		_check(not Rules.valid(rules), "missing bots")
	for field in ["arena", "cash", "devices", "limit", "minutes"]:
		var changed := Rules.preset(Rules.ROYALE)
		changed[field] = 1
		_check(not Rules.valid(changed), "invalid change " + field)
	for count in range(6, 13):
		_start(count, 1 if count % 2 else count)
		_check(not room.act(100, "config", Rules.defaults()).is_empty(), "mid-round reconfiguration")

func _pickup() -> void:
	_start()
	var player: Room.Fighter = room.fighters[100]
	var opponent: Room.Fighter = room.fighters[101]
	var serial := mode._first[player.slot]
	var loot: Dictionary = room.ground.items[serial]
	var order := Gear.request(player.life, serial, 0)
	_check(not room.ground.take(player, order, room.tick, room._space), "remote pickup")
	player.body.position = loot.at - Vector3.UP * .13
	_check(room.ground.take(player, order, room.tick, room._space), "pickup")
	_check(not room.ground.take(player, order, room.tick, room._space), "repeat pickup")
	player.body.magazines[loot.weapon - 1] = 7
	room._apply_hit(opponent, player, 200, 0, opponent.body.eye())
	_advance()
	var view := _state()
	_check(player.eliminated and view.objective.out == 1 and view.red == 5 and opponent.kills == 1, "one life")
	var dropped: Dictionary = room.ground.items.values()[-1]
	_check(dropped.weapon == loot.weapon and dropped.rounds == 7, "lost weapon or rounds")
	_check(not room.ground.take(player, Gear.request(player.life, dropped.id, 0), room.tick, room._space), "dead pickup")
	_advance(4 * Zone.HZ)
	_check(player.body.hp == 0 and player.deaths == 1 and not player.respawn, "automatic respawn")
	for peer in [102, 103, 104, 105]:
		room._die(room.fighters[peer], null)
		_advance()
	view = _state()
	_check(view.phase == Rules.RESULTS and view.winner == 1 and view.objective.points[0] == 1
			and view.objective.points[1] == 6 and view.objective.points[5] == 5, "finish and positions")
	_check(room.ground.items.is_empty() and room.fighters.is_empty(), "clean up")
	for peer in [101, 102, 103, 104, 105, 100]:
		_check(room.act(peer, "again", {}).is_empty(), "rematch vote")
	_advance(Room.COUNTDOWN_TICKS)
	mode = room.variant
	view = _state()
	_check(view.red == 6 and not view.objective.out and view.objective.stage == 1, "rematch")
	_check(not room.ground.items.has(serial) and room.fighters[100].body.hp == 100, "new supplies")

func _storm() -> void:
	_start()
	var begin := room.start_tick
	for i in 3:
		var end := Zone.deadline(begin, i)
		var closing: int = end - Zone.MOVE[i] * Zone.HZ
		var point: Vector3 = Zone.ROUTES[mode._route][i]
		for f in room.fighters.values():
			f.body.position = point
			f.body.velocity = Vector3.ZERO
		room.tick = closing - 1
		_advance()
		_check(_state().objective.stage == i + 1 and mode.zone.closing, "closing")
		_check(not room.ground.items.is_empty(), "missing relief supply")
		var edge := point
		for landing: Array in Zone.LANDINGS:
			if point.distance_to(landing[0]) > point.distance_to(edge):
				edge = landing[0]
		room.fighters[100].body.position = edge
		room.tick = end - Zone.HZ - 1
		_advance()
		_check(room.fighters[100].body.hp == 100 - Zone.DAMAGE[i] and room.fighters[101].body.hp == 100, "storm")
		room.fighters[100].body.hp = 100
		room.fighters[100].body.position = point
		room.fighters[100].body.velocity = Vector3.ZERO
		room.tick = end - 1
		_advance()
		if i < 2:
			_check(_state().objective.stage == i + 2 and not mode.zone.closing, "new target")
	_check(mode.zone.finished and mode.zone.radius == 0, "closure")
	_advance(Zone.HZ * 5)
	var view := _state()
	_check(view.winner == -1 and view.phase == Rules.RESULTS and view.objective.out == 63, "simultaneous losses")
	for row: Dictionary in view.players:
		_check(row.objective == 6 and row.kills == 0, "tie order")

func _departures() -> void:
	_start()
	var first := room.suspend(100, 0)
	var life: int = room.fighters[first].life
	_advance(12)
	_check(room.reclaim(first, 111, 200) and room.fighters[111].life == life, "alive reconnection")
	_check(_state().red == 6, "rejoin count")
	var other := room.suspend(102, 500)
	room._die(room.fighters[other], null)
	_advance()
	_check(room.reclaim(other, 112, 800) and room.fighters[112].eliminated, "dead reconnection")
	room.depart(112)
	_check(_state().red == 5 and room.fighters.size() == 5, "replaced dead player")
	room.depart(101)
	_check(_state().red == 4 and room.fighters.size() == 4, "replaced live player")
	var last := room.suspend(103, 1200)
	_advance(2)
	room.expire_reservations(1200 + Room.RETURN_MS)
	_check(_state().red == 3 and not room.fighters.has(last), "reservation expiry")
	room.depart(104)
	room.depart(105)
	var view := _state()
	_check(view.phase == Rules.RESULTS and view.winner == 0 and view.reason == Rules.LEFT, "walkover")
	_check(room.ground.items.is_empty() and room.fighters.is_empty(), "exit cleanup")

func _physics_process(_dt: float) -> bool:
	if room.get_physics_process_delta_time() <= 0.0:
		return false
	step += 1
	match step:
		1: _rules()
		2: _pickup()
		3: _storm()
		4: _departures()
		_:
			if not failures:
				print("PASS ROYALE MATCH checks=",checks," states=",states," largest=",largest)
			quit(1 if failures else 0)
	return false
