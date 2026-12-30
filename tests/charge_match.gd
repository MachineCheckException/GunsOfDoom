extends SceneTree
## Authoritative simulation. Use normal lobby commands and 70 Hz room ticks.
## Only idle intervals are skipped in the boundary tests.
const Room = preload("res://logic/party_match.gd")
const Charge = preload("res://logic/charge_match.gd")
const Lobby = preload("res://logic/party_wire.gd")
const Phase = Charge.Phase
const Rules = Room.Rules
const Wire = Room.Wire
const Guns = Room.Ballistics
const DT := 1.0 / Wire.HZ
var room := Room.new()
var mode: Charge
var scene := 0
var checks := 0
var failures := 0
var states := 0
var shots := 0
var actions := 0
var extended := "--all" in OS.get_cmdline_user_args()

func _initialize() -> void:
	root.add_child(room)
	room.outgoing.connect(_listen)

func _listen(data: PackedByteArray, _reliable: bool) -> void:
	shots += int(data[0] == Wire.Kind.SHOT)

func _check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		if failures < 20:
			printerr("FAIL charge ", scene, " tick=", room.tick, " ", why)

func _step(count := 1) -> void:
	for i in count:
		room.tick += 1
		room.step(DT)

func _viewer(side: int) -> int:
	# Reserved seats retain authority, but only connected human seats
	# can decode their copy of an objective update.
	var fallback := 0
	for peer in room.members:
		if peer > 0:
			var player := room.members[peer]
			fallback = player.id
			if Lobby.Wire.side(player.slot) == side:
				return player.id
	return fallback

func _state() -> Dictionary:
	var neutral := room.state()
	var defender := mode.for_side(1 - mode.attack)
	_check(mode.separate_views and defender == neutral.objective and mode.for_side(-1) == defender,
			"neutral or spectator disclosure")
	var safe := Lobby.state(Lobby.packets(neutral)[0], _viewer(1 - mode.attack))
	_check(safe.has("objective") and safe.objective.carrier == -1, "hidden carrier")
	if mode.status.stage < Phase.ARMED:
		_check(safe.objective.marks.size() == 2 and safe.objective.stage != Phase.PLANT
				and not safe.objective.progress and not safe.objective.total, "secret progress or drop")
	else:
		_check(safe.objective.marks == mode.status.marks and safe.objective.progress == mode.status.progress,
				"public plant or defuse lost")
	var allied := room.state()
	allied.objective = mode.for_side(mode.attack)
	var parts := Lobby.packets(allied)
	_check(parts.size() == 1, "fragmented lobby")
	var state := Lobby.state(parts[0], _viewer(mode.attack))
	_check(state.has("objective") and state.objective.stage == mode.status.stage, "missing objective")
	_check(state.objective.marks == mode.status.marks and state.objective.out == mode.status.out,
			"marks or eliminated mask")
	_check(state.objective.progress == mode.status.progress and state.objective.total == mode.status.total,
			"hold timer")
	_check(state.objective.star == mode.status.star and state.objective.carrier == mode.status.carrier,
			"interaction owner")
	_check(state.objective.points == mode.status.points and state.objective.until == mode.status.until,
			"results or clock")
	if room.phase == Rules.LIVE:
		var frame := Wire.state(room.tick, room.fighters.values(), room.scores)
		_check(Wire.players(frame, true).size() == room.rules.size * 2, "fighter snapshot")
	states += 1
	return state

func _clear() -> void:
	for peer in room.members.keys():
		room.depart(peer)
	if room.phase != Rules.LOBBY:
		room._lobby()
	room.set_smoke_test(Callable())

func _rules_for(id: int) -> Dictionary:
	return Rules.preset(id)

func _start(card := Rules.CHARGE_ONE, solo := false) -> void:
	_clear()
	room._rng.seed = 7213
	_check(room.admit(100, "Первый") == 1, "host")
	var rules := _rules_for(card)
	_check(Rules.valid(rules) and Rules.capacity(rules) == 2 * rules.size and rules.bots, "card")
	_check(room.act(100, "config", rules).is_empty(), "configuration")
	if not solo:
		for i in range(1, Rules.capacity(rules)):
			_check(room.admit(100 + i, "Гость %d" % i) == i + 1, "full roster")
			_check(room.act(100 + i, "ready", {"ready": true}).is_empty(), "ready")
		_check(not room.admit(117, "Лишний"), "overflow")
	_check(room.act(100, "start", {}).is_empty(), "launch")
	_step(Room.COUNTDOWN_TICKS)
	mode = room.variant
	_check(mode and room.fighters.size() == 2 * rules.size and room.layout.arena == Rules.arena(rules), "launch")
	_check(mode.status.stage == Phase.BUY and room._seconds == 15 and mode.status.carrier == 0, "opening")
	_check(mode.status.until == room.tick + Charge.BUY and room.scores == [0, 0], "clock")
	for f: Room.Fighter in room.fighters.values():
		_check(mode.frozen(f) and not mode.vulnerable(f), "base not secured")
		if not f.bot:
			_check(f.body.credits == 250 and f.body.single_primary and f.body.weapon == Guns.PISTOL,
					"initial loadout")
	_state()

func _place(f: Room.Fighter, at: Vector3) -> void:
	f.body.position = at
	f.body.velocity = Vector3.ZERO

func _until(remaining := 0) -> void:
	room.tick = mode.status.until - remaining - 1
	_step()

func _open() -> void:
	_until()
	_check(mode.status.stage == Phase.FIGHT and room._seconds == 90 and mode.status.until == room.tick + Charge.BATTLE,
			"battle start")
	_check(not mode.status.frozen and room.ground.enabled, "exits")
	_state()

func _buy() -> void:
	_start()
	var carrier := room.fighters[100]
	var enemy := room.fighters[101]
	var pos := carrier.body.position
	var cmd := Room.Command.new()
	cmd.shoot = true
	cmd.move = Vector2.RIGHT
	carrier.queue.append({"seq": 13, "seen": room.tick, "cmd": cmd})
	_check(room.buy(carrier, Wire.buy(carrier.life, 1, 0)), "rifle")
	_check(room.buy(carrier, Wire.buy(carrier.life, Guns.LIGHT_SHIELD, 0)), "shield")
	room._apply_hit(enemy, carrier, 500, 0, enemy.body.eye())
	mode.press(carrier, true)
	_step(Charge.BUY - 1)
	_check(carrier.body.position == pos and carrier.ack == 13 and carrier.queue.is_empty() and not shots,
			"moved or fired before opening")
	_check(carrier.body.hp == 100 and carrier.body.armor > 0 and carrier.body.credits == 25, "buy safety")
	_check(mode.status.stage == Phase.BUY and room._seconds == 1, "buy length")
	_open()
	_check(not mode.interacting(carrier) and not shots, "held input replayed")
	_check(not room.buy(enemy, Wire.buy(enemy.life, 1, 0)) and not mode.shop(enemy), "late buy")
	_until(1)
	_check(room.scores == [0, 0], "early timeout")
	_step()
	_check(room.scores == [0, 1] and mode.status.stage == Phase.RESULT and room._seconds == 5, "timeout result")
	_check(carrier.body.credits == 200 and enemy.body.credits == 400, "team payout")
	_state()

func _plant(f: Room.Fighter, index := 0) -> void:
	var at := mode.sites[index]
	_place(f, at)
	mode.press(f, true)
	_step(Charge.PLANT - 1)
	_check(mode.status.stage == Phase.PLANT and mode.status.progress == Charge.PLANT - 1,
			"plant duration")
	_state()
	_step()
	_check(mode.status.stage == Phase.ARMED and mode.status.total == 0 and mode.site == index,
			"plant completion")
	_check(mode.status.carrier < 0 and not mode.dropped.is_finite() and mode.status.marks[2] == at,
			"armed charge location")
	_check(room._seconds == 35 and room.tick + Charge.BURN == mode.status.until, "fuse clock")
	_check(mode.status.points[f.slot] > 0, "planter score")
	mode.press(f, false)
	_state()
	actions += 1

func _kill(killer: Room.Fighter, victim: Room.Fighter) -> void:
	room._apply_hit(killer, victim, 500, 0, killer.body.eye())
	_check(victim.eliminated and not victim.respawn and not victim.respawn_bonus and not victim.body.hp,
			"eliminated fighter may return")
	_check(bool(mode.status.out & (1 << victim.slot)), "elimination not public")

func _holds() -> void:
	_start()
	_open()
	var f := room.fighters[100]
	var ally := room.fighters[102]
	var enemy := room.fighters[101]
	var guard := room.fighters[103]
	var a := mode.sites[0]
	var b: Vector3 = Room.Layout.objectives(room.layout.arena).b
	_check(a == mode.sites[1] and a != b, "single site")
	_place(f, b)
	mode.press(f, true)
	_place(ally, a)
	mode.press(ally, true)
	_place(enemy, a)
	mode.press(enemy, true)
	_step(Charge.PLANT)
	_check(mode.status.stage == Phase.FIGHT and mode.status.progress == 0, "B or non-carrier activated")
	mode.press(f, false)
	mode.press(ally, false)
	mode.press(enemy, false)
	_place(f, a)
	mode.remote_press(f, true)
	_step(Charge.HZ - 1)
	_check(mode.status.progress == Charge.HZ - 1, "initial hold")
	_step()
	_check(mode.status.stage == Phase.FIGHT and not mode.interacting(f), "lost release was ignored")
	mode.press(f, false)
	mode.press(f, true)
	_step(70)
	mode.press(f, false)
	_step()
	_check(mode.status.progress == 0 and mode.status.stage == Phase.FIGHT, "release")
	mode.press(f, true)
	_step(35)
	_place(f, b)
	_step()
	_check(not mode.status.progress and not mode.interacting(f), "walked outside")
	_place(f, a)
	_step(10)
	_check(not mode.status.progress, "resumed old action")
	mode.press(f, false)
	_plant(f)
	_place(guard, a)
	mode.press(f, true)
	_step(7)
	_check(mode.status.stage == Phase.ARMED, "attack self-defuse")
	mode.press(guard, true)
	mode.press(enemy, true)
	_step(40)
	_check(mode.status.star == enemy.slot and mode.status.progress == 40, "two simultaneous defenders")
	_state()
	_kill(ally, enemy)
	_check(mode.status.stage == Phase.ARMED and mode.status.star == -1, "dead defender held action")
	_step()
	_check(mode.status.star == guard.slot and mode.status.progress == 1, "progress transferred")
	_place(guard, b)
	_step()
	_check(mode.status.stage == Phase.ARMED and mode.status.progress == 0, "defender left area")
	mode.press(guard, false)
	_kill(guard, f)
	_kill(guard, ally)
	_step(190)
	_check(f.eliminated and ally.eliminated and mode.status.stage == Phase.ARMED, "post-plant wiped attack")
	_until(Charge.DISARM)
	_place(guard, a)
	mode.press(guard, true)
	_step(Charge.DISARM - 1)
	_check(mode.status.progress == Charge.DISARM - 1 and mode.status.until == room.tick + 1,
			"wrong final hold")
	var prior := guard.body.credits
	_step()
	_check(mode.status.stage == Phase.RESULT and room.scores == [0, 1] and "обезврежен" in mode.status.reason,
			"last-tick disarm lost")
	_check(guard.body.credits == prior + 150 and mode.status.points[guard.slot] == 1, "disarm payout")
	actions += 1
	_step(Charge.RESULT - 1)
	_check(guard.body.credits == prior + 150 and room.scores == [0, 1], "repeated payout")
	_state()

func _connection() -> void:
	_start()
	_open()
	var f := room.fighters[100]
	var ally := room.fighters[102]
	var guard := room.fighters[103]
	var a := mode.sites[0]
	_place(f, a)
	mode.press(f, true)
	_step(91)
	var life := f.life
	var lost := room.suspend(100, 1000)
	_check(lost < 0 and mode.status.stage == Phase.FIGHT and mode.status.carrier < 0, "lost carrier")
	_check(mode.dropped.distance_to(a) < 0.02 and mode.status.marks.size() == 3, "missing dropped charge")
	_place(guard, a)
	_step(10)
	_check(mode.status.carrier < 0, "defender or absent carrier stole drop")
	_state()
	_place(ally, a)
	_step()
	_check(mode.status.carrier == ally.slot and not mode.dropped.is_finite(), "teammate pickup")
	_check(room.reclaim(lost, 151, 1100) and room.fighters[151] == f and f.life == life, "return")
	_check(not mode.interacting(f) and mode.status.carrier == ally.slot and mode.status.marks.size() == 2,
			"duplicate after return")
	_plant(ally)
	mode.press(guard, true)
	_step(157)
	lost = room.suspend(103, 1200)
	_check(mode.status.stage == Phase.ARMED and not mode.status.progress, "disconnect action")
	_check(room.reclaim(lost, 152, 1500) and room.fighters[152] == guard, "defender return")
	_step(5)
	_check(mode.status.star == -1 and not mode.interacting(guard), "stuck defuse")
	_until(Charge.DISARM - 1)
	mode.press(guard, true)
	_step(Charge.DISARM - 1)
	_check(room.scores == [1, 0] and "взорвался" in mode.status.reason and mode.status.points[guard.slot] == 0,
			"late defuse")
	_state()

func _fall() -> void:
	_start()
	var f := room.fighters[100]
	var ally := room.fighters[102]
	var enemy := room.fighters[101]
	_open()
	var safe := mode.sites[0]
	_place(f, safe)
	_step(10)
	_place(f, Vector3(26, -9, 0))
	_step()
	_check(f.eliminated and mode.dropped.distance_to(safe) < 0.05, "lost charge outside map")
	_state()
	room.depart(100)
	var replacement: Room.Fighter = mode.by_slot(0)
	_check(replacement.bot and replacement.eliminated and not replacement.body.hp, "extra replacement life")
	_place(ally, safe)
	_step()
	_check(mode.status.carrier == ally.slot, "fallback unreachable")
	_kill(enemy, ally)
	_step()
	_check(mode.status.stage == Phase.RESULT and room.scores == [0, 1], "wipe before planting")
	_until()
	_check(not replacement.eliminated and replacement.body.hp == 100 and replacement.body.single_primary,
			"bot not restored")
	_open()
	var carrier: Room.Fighter = mode.by_slot(mode.status.carrier)
	_check(carrier == ally, "rotation")
	_place(ally, safe)
	mode.press(ally, true)
	_step(80)
	room.depart(102)
	_check(mode.status.stage == Phase.FIGHT and mode.status.carrier < 0 and mode.status.marks.size() == 3,
			"departure with charge")
	_check(mode.by_slot(1).eliminated and mode.by_slot(1).bot, "replacement spawned in battle")
	_state()

func _series() -> void:
	_start()
	var first := room.fighters[100]
	var enemy := room.fighters[101]
	var red := first.body.position
	var yellow := enemy.body.position
	var stale := Wire.buy(first.life, 2, 1)
	var wins := [1, 0, 0, 1, 1, 0, 1]
	var expected := [0, 0]
	for i in wins.size():
		var side: int = wins[i]
		var swapped := i >= 3
		_check(mode.budget.number == i + 1 and mode.attack == int(swapped), "roles")
		_check(first.team == 0 and enemy.team == 1 and first.body.position.distance_to(yellow if swapped else red) < 0.03
				and enemy.body.position.distance_to(red if swapped else yellow) < 0.03, "wrong base")
		_check(mode.status.stage == Phase.BUY and mode.budget.number == i + 1, "between rounds")
		_check(not mode.status.out and not room.ground.enabled and room.ground.items.is_empty(), "old round leaked")
		if i == 0 or i == 3:
			for f: Room.Fighter in room.fighters.values():
				_check(f.body.credits == 250 and not f.body.armor and not f.body.has_weapon(1), "reset inventory")
			_check(room.buy(first, Wire.buy(first.life, 1, 0)), "rifle")
			_check(room.buy(first, Wire.buy(first.life, Guns.LIGHT_SHIELD, 0)), "shield")
			_check(room.buy(enemy, Wire.buy(enemy.life, 1, 0)), "other rifle")
			enemy.body.select(1, room._sound)
			enemy.body.magazines[0] = 9
		elif i == 1:
			_check(not room.buy(first, stale), "stale buy")
			_check(first.body.credits == 200 and not first.body.has_weapon(1) and first.body.armor == 0, "dead loadout")
			_check(enemy.body.has_weapon(1) and enemy.body.ammo() == 9 and enemy.body.weapon == 1, "survivor loadout")
		var loser: Room.Fighter = first if side == 1 else enemy
		var winner: Room.Fighter = enemy if side == 1 else first
		var old := loser.life
		_open()
		if i == 4:
			_plant(mode.by_slot(mode.status.carrier))
		for target: Room.Fighter in room.fighters.values():
			if target.team != side:
				_kill(winner, target)
		_step()
		expected[side] += 1
		_check(room.scores == expected and mode.status.stage == Phase.RESULT, "per-round scoring")
		_check(room._seconds == 5 and not room.ground.enabled and mode.status.frozen, "results freeze")
		_state()
		_until()
		if i != wins.size() - 1:
			_check(room.phase == Rules.LIVE and loser.life != old and loser.body.hp == 100, "next round")
	var final := _state()
	_check(room.phase == Rules.RESULTS and room.scores == [3, 4] and final.winner == 1, "series final")
	for i in range(1, 4):
		_check(room.act(100 + i, "again", {}).is_empty(), "vote")
	_check(room.act(100, "again", {}).is_empty(), "rematch")
	_step(Room.COUNTDOWN_TICKS)
	mode = room.variant
	_check(room.scores == [0, 0] and mode.budget.number == 1 and mode.attack == 0 and not mode.status.out,
			"rematch reset")
	_state()

func _inventory() -> void:
	const Trade = preload("res://logic/weapon_trade.gd")
	const Device = Room.MatchDevices
	const Packet = Device.Packet
	_start()
	var f := room.fighters[100]
	var ally := room.fighters[102]
	var enemy := room.fighters[101]
	# Also validate the inventory hook when a card has no devices yet.
	if not room.devices:
		room.devices = Device.new(room)
		room.devices.choices.assign([Device.Gear.SMOKE, Device.Gear.FRAG])
		for fighter: Room.Fighter in room.fighters.values():
			room.devices.start(fighter)
	var gear := room.devices
	for owner: Room.Fighter in [f, ally, enemy]:
		var req := Packet.request(Packet.BUY, owner.life, gear.slots[owner.slot].serial, Device.Gear.SMOKE)
		_check(gear.accept(owner, req) and owner.body.credits == 200, "frozen device purchase")
	var use := Packet.request(Packet.USE, ally.life, gear.slots[ally.slot].serial, Device.Gear.SMOKE)
	_check(not gear.accept(ally, use) and not gear.flight.active(), "device used in shop")
	_check(room.buy(f, Wire.buy(f.life, 1, 0)), "trade weapon")
	f.body.select(1, room._sound)
	var send := func(_peer, _data): pass
	var offer := Trade.offer(f.life, ally.slot, 1, ally.life, 0)
	_check(room.trade.request(room, f.id, offer, send) and room.trade.pending.size() == 2, "base trade")
	_open()
	_check(room.trade.pending.is_empty() and not room.trade.request(room, f.id, offer, send), "late exchange")
	_check(gear.accept(ally, use) and gear.flight.active(), "smoke deployment")
	_check(not gear.accept(f, Packet.request(Packet.BUY, f.life, gear.slots[f.slot].serial, Device.Gear.FRAG)),
			"late device purchase")
	_kill(f, enemy)
	_kill(f, room.fighters[103])
	_step()
	_check(not gear.flight.active(), "smoke crossed rounds")
	_until()
	_check(gear.slots[f.slot].kind == Device.Gear.SMOKE and not gear.slots[enemy.slot].kind
			and not gear.slots[ally.slot].kind, "inventory carryover")
	_check(not gear.accept(ally, use), "stale throw")
	for i in 2:
		_open()
		_until()
		_until()
	_check(mode.budget.number == 4 and not gear.slots[f.slot].kind, "device survived half time")
	_check(Trade._possible(room, f, ally), "trade failed on swapped base")
	var seat: int = mode.status.carrier
	room.depart(mode.by_slot(seat).id)
	var replacement: Room.Fighter = mode.by_slot(seat)
	_check(replacement.bot and mode.frozen(replacement) and replacement.body.in_slot(Guns.Slot.PRIMARY),
			"opening replacement")
	_step()
	_check(mode.status.carrier == replacement.slot and not mode.dropped.is_finite(), "charge lost in buy")
	_state()

func _bots(card := Rules.CHARGE_ONE) -> void:
	for slot in Wire.TEAM_SLOTS:
		room._brains[slot]._pilot._rng.seed = 188 + 391 * slot
	_start(card, true)
	room.set_smoke_test(func(_a: Vector3, _b: Vector3) -> bool: return true)
	var first: Room.Fighter = mode.by_slot(mode.status.carrier)
	_check(not first.bot and room.fighters.size() == room.rules.size * 2, "mixed room")
	var charge := first.slot
	_open()
	room._die(first, null)
	var pickup := false
	var armed := false
	var disarmed := false
	for i in Charge.BATTLE + Charge.BURN:
		_step()
		pickup = pickup or (mode.status.carrier >= 0 and mode.status.carrier != charge)
		armed = armed or mode.status.stage == Phase.ARMED
		disarmed = disarmed or mode.status.stage == Phase.DEFUSE
		if mode.status.stage == Phase.RESULT:
			break
	_check(pickup and armed and disarmed and "обезврежен" in mode.status.reason, "bots failed objective")
	_state()
	print("DRILL card=", card, " pickup=", pickup, " armed=", armed, " defusing=", disarmed,
			" result=", mode.status.reason)

func _battle(card: int, trial: int) -> int:
	_clear()
	room.tick = 0
	room.start_tick = 0
	room.rules = _rules_for(card)
	room._rng.seed = 8820 + trial
	# Repeat a series with the same player seeds on opposite sides.
	var reverse := "--swap" in OS.get_cmdline_user_args()
	for slot in Wire.TEAM_SLOTS:
		var player := (slot + Wire.TEAM_SIZE) % Wire.TEAM_SLOTS if reverse else slot
		room._brains[slot]._pilot._rng.seed = 121 + 391 * player + trial * 97
	room._launch()
	mode = room.variant
	var before := shots
	var first := -1
	var plants := 0
	var disarms := 0
	var causes: Array[String] = []
	var previous := Phase.BUY
	var end := room.tick + 7 * (Charge.BUY + Charge.BATTLE + Charge.BURN + Charge.RESULT) + 1
	while room.phase == Rules.LIVE and room.tick < end:
		_step()
		var now: int = mode.status.stage
		if now == previous:
			continue
		if now == Phase.ARMED and previous == Phase.PLANT:
			plants += 1
		if now == Phase.RESULT:
			causes.append(mode.status.reason)
			disarms += int("обезврежен" in mode.status.reason)
			if first < 0:
				first = room.scores.find(1)
			if not extended:
				break
		previous = now
	_check(shots - before > 4 and first >= 0, "no live firefight")
	if extended:
		_check(room.phase == Rules.RESULTS and room._winner in [0, 1] and room.scores.max() == 4, "unresolved match")
		_check(causes.size() == room.scores[0] + room.scores[1] and mode.attack == 1, "round count")
	print("SERIES card=", card, " trial=", trial, " swap=", reverse, " first=", first, " winner=", room._winner, " score=", room.scores,
			" shots=", shots - before, " plants=", plants, " defuses=", disarms, " outcomes=", causes)
	return int(first == room._winner)

func _physics_process(_dt: float) -> bool:
	if room.get_physics_process_delta_time() <= 0.0:
		return false
	scene += 1
	match scene:
		1: _buy()
		2: _holds()
		3: _connection()
		4: _fall()
		5: _series()
		6: _inventory()
		7: _bots()
		8:
			var first_won := 0
			for i in (10 if extended else 1):
				first_won += _battle(Rules.CHARGE_ONE, i)
			if extended:
				print("OPENERS ", first_won, "/10")
		_:
			if not failures:
				print("PASS CHARGE MATCH checks=", checks, " states=", states, " actions=", actions, " shots=", shots)
			quit(1 if failures else 0)
	return false
