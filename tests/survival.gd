extends SceneTree
## The actual lobby, variant lifecycle, room packets, movement and damage.
## Scripted damage fixes the timing of rescue and wave-boundary checks.
## The live combat case leaves navigation, contacts and fire to the bots.
const Room = preload("res://logic/party_match.gd")
const Rules = Room.Rules
const Wire = Room.Wire
const Guns = Room.Ballistics
const PartyWire = preload("res://logic/party_wire.gd")
const Frame = preload("res://logic/net_frame.gd")
const Survival = preload("res://logic/survival_match.gd")
const DT := 1.0 / Wire.HZ
var room := Room.new()
var mode: Survival
var checks := 0
var failures := 0
var scene := 0
var shots := 0
var removed := 0
var snapshots := 0
var covered := true

func _initialize() -> void:
	root.add_child(room)
	room.outgoing.connect(_listen)

func _opaque(_start: Vector3, _end: Vector3) -> bool:
	return covered

func _listen(data: PackedByteArray, _reliable: bool) -> void:
	if data[0] == Wire.Kind.SHOT and data[1] >= Wire.TEAM_SIZE:
		shots += 1

func _check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		if failures <= 20:
			printerr("FAIL survival ",scene," tick=",room.tick," ",why)

func _step(count := 1) -> void:
	for i in count:
		room.tick += 1
		room.step(DT)

func _state() -> Dictionary:
	var parts := PartyWire.packets(room.state())
	_check(parts.size() == 1, "unexpected fragmentation")
	var shown := PartyWire.state(parts[0], room.host)
	_check(shown.has("objective") and shown.objective.stage == mode.wave, "objective wire")
	if room.phase == Rules.LIVE:
		var team := room.fighters.values()
		var raw := Wire.state(room.tick, team, room.scores)
		var compact := Frame.encode(room.tick, team, room.scores)
		_check(Wire.players(raw, true).size() == team.size(), "invalid player states")
		_check(Frame.players(compact, true).size() == team.size(), "invalid compact states")
		snapshots += 1
	return shown

func _start(count: int) -> void:
	covered = true
	room.set_smoke_test(_opaque)
	for peer in room.members.keys():
		room.depart(peer)
	room._rng.seed = 4311 + count
	_check(room.admit(100, "Гость 1") == 1, "host")
	var rules := Rules.preset(Rules.SURVIVAL)
	_check(Rules.valid(rules) and Rules.capacity(rules) == 5, "invalid mode")
	_check(room.act(100, "config", rules).is_empty(), "mode rejected")
	for i in range(1, count):
		_check(room.admit(100 + i, "Гость %d" % (i + 1)) == i + 1, "teammate rejected")
		_check(room.act(100 + i, "ready", {"ready": true}).is_empty(), "ready")
	if count == 5:
		_check(room.admit(106, "Гость 6") == 0, "sixth player")
	_check(room.act(100, "start", {}).is_empty(), "start")
	_step(Room.COUNTDOWN_TICKS)
	mode = room.variant
	_check(mode != null and room.layout.arena == Room.Layout.LAB, "missing scenario or map")
	_check(room.fighters.size() == count and mode.buying and room._seconds == 15, "preparation")
	for f: Room.Fighter in room.fighters.values():
		_check(f.team == 0 and not f.bot and f.slot < 5 and f.body.single_primary and f.body.credits == 150, "defender kit")
	_check(_state().objective.title == "Закупка", "shopping status")

func _wave() -> void:
	_step(Survival.BUY - 1)
	_check(mode.buying and room.fighters.size() == room.members.size(), "early dispatch")
	_step()
	_check(not mode.buying and mode.quota == 4 + 2 * room.members.size() + mode.wave, "bad quota")
	_check(mode.sent > 0 and room.scores[1] == mode.quota, "no attackers")
	_check(_state().objective.total == mode.quota, "wave counter")

func _hit(source: Room.Fighter, target: Room.Fighter, power := 1000) -> void:
	room._apply_hit(source, target, power, 0, source.body.eye())

func _attacker() -> Room.Fighter:
	for f: Room.Fighter in room.fighters.values():
		if f.bot and f.body.hp > 0:
			return f
	return null

func _medical() -> void:
	_start(3)
	var down := room.fighters[100]
	var helper := room.fighters[101]
	var money := down.body.credits
	_check(room.buy(down, Wire.buy(down.life, 1, 0)), "buy denied in break")
	_check(down.body.credits == money - Guns.price(1), "wrong price")
	down.body.select(1, room._sound)
	_wave()
	_check(not room.buy(helper, Wire.buy(helper.life, 1, 0)), "mid-wave purchase")
	down.body.magazines[0] = 11
	var enemy := _attacker()
	_hit(enemy, down)
	_step()
	var state := _state()
	_check(down.body.hp == 1 and mode.frozen(down) and state.objective.wounded == 1, "first wound")
	_check(not room._is_contact(down) and down.deaths == 0 and not down.eliminated, "target or death while wounded")
	_hit(enemy, down)
	_check(down.body.hp == 1 and down.body.ammo() == 11, "wounded target took damage")
	var at := down.body.position
	var cmd := Room.Command.new()
	cmd.move.x = 1.0
	cmd.shoot = true
	down.queue.append({"cmd":cmd, "seq":1, "seen":room.tick})
	_step()
	_check(down.ack == 1 and down.queue.is_empty() and down.body.position == at and down.body.ammo() == 11,
			"frozen commands were played or deferred")
	helper.body.position = at + Vector3.RIGHT * 3.0
	mode.press(helper, true)
	_step(35)
	_check(mode._aid.is_empty(), "help from afar")
	helper.body.position = at + Vector3.RIGHT
	_step(70)
	_check(mode._aid.has(helper.slot) and mode._aid[helper.slot].held == 70, "missing progress")
	_hit(enemy, helper, 3)
	mode.press(helper, true)
	_step(15)
	_check(mode._aid.is_empty() and not mode.interacting(helper), "damage did not interrupt")
	mode.press(helper, false)
	mode.press(helper, true)
	_step(40)
	mode.press(helper, false)
	_step()
	_check(mode._aid.is_empty(), "release did not reset")
	mode.press(helper, true)
	_step(Survival.HELP - 1)
	_check(down.body.hp == 1 and mode.frozen(down), "early revival")
	_step()
	state = _state()
	_check(down.body.hp == 40 and down.body.ammo() == 11 and room._is_contact(down), "revived kit")
	_check(state.objective.revives.get(helper.slot, 0) == 1 and state.objective.wounded == 0, "revive statistics")
	_hit(enemy, down)
	_step()
	_check(down.eliminated and down.deaths == 1 and down.body.hp == 0 and mode.status.out == 1, "second wound")
	_step(190)
	_check(down.eliminated and down.body.hp == 0, "mid-wave respawn")
	_hit(enemy, helper)
	_step()
	room.depart(101)
	_step()
	_check(mode._wounds.is_empty() and mode.status.wounded == 0 and room.phase == Rules.LIVE, "departed wound")
	_check(mode.quota == 11, "departure resized active wave")
	var life := down.life
	_clear_wave(room.fighters[102])
	_check(not down.eliminated and down.body.hp == 100 and down.life != life, "dead not restored between waves")
	_check(down.body.credits == money - Guns.price(1) + Survival.BONUS, "break money")
	_check(mode.status.frozen == 0 and mode.status.out == 0 and mode.status.wounded == 0, "stale freeze")
	_wave()
	_check(mode.quota == 10 and room.scores[0] == 1, "next wave size or score")

func _clear_wave(defender: Room.Fighter, audit := false) -> void:
	var quota := mode.quota
	var stage := mode.wave
	var previous := 0
	var seen := 0
	var last := room.tick
	var gates := 0
	var shield := 0
	var heavy := 0
	var start := room.tick
	while room.phase == Rules.LIVE and not mode.buying and room.tick - start < 90 * Wire.HZ:
		if previous != mode.sent:
			_state()
			if audit:
				if previous:
					var delay := 5 if stage == 4 or (stage == 5 and previous == 3) else 3
					_check(room.tick - last == delay * Wire.HZ, "wave %d group interval" % stage)
				last = room.tick
				_check(1 <= mode.sent - previous and mode.sent - previous <= 3, "group size")
			previous = mode.sent
		for f: Room.Fighter in room.fighters.values():
			if not f.bot:
				continue
			if audit:
				var gate := f.last_spawn / 3
				gates |= 1 << gate
				shield += int(f.body.armor > 0)
				heavy += int(f.body.weapon == Guns.RIVET)
				_check(f.team == 1 and f.slot == Wire.TEAM_SIZE + seen, "wrong team or actor recycled")
				_check(room._brains[f.slot].task.role == &"attack", "missing assault order")
				match stage:
					1: _check(f.body.weapon == Guns.PISTOL and is_equal_approx(f.body.movement_scale, 0.72), "slow pistols")
					3: _check((f.body.armor == Guns.MAX_SHIELD) == (seen == 0), "shield carrier")
					4:
						var goal := room._brains[f.slot].task.point
						_check((gate == 1 and goal.z < -8.0) or (gate == 3 and goal.z > 8.0), "squads mixed")
					5:
						_check((f.body.weapon == Guns.RIVET) == (seen == 0), "support gunner")
						if seen < 6:
							_check(gate == (2 if seen < 3 else 0), "opposite reinforcements")
			_hit(defender, f)
			seen += 1
			removed += 1
			_check(f.eliminated and room.scores[1] == quota - seen, "kill/remaining counter")
		_step()
	if audit:
		_check(gates == [1, 3, 10, 10, 5][stage - 1], "wrong gates on wave %d" % stage)
		_check(shield == int(stage in [3, 5]) and heavy == int(stage == 5), "special actor count")
	_check(seen == quota and room.scores[0] == stage and room.scores[1] == 0, "wave end")
	_check(room.fighters.size() == (room.members.size() if stage < 5 else 0), "wave cleanup")

func _solo() -> void:
	_start(1)
	var only := room.fighters[100]
	_wave()
	_hit(_attacker(), only)
	_step()
	_check(mode.frozen(only) and room.phase == Rules.LIVE, "no solo grace")
	mode.press(only, true)
	_step(Survival.HELP - 1)
	_check(only.body.hp == 1, "premature self-help")
	_step()
	_check(only.body.hp == 40 and not mode._solo and mode.status.revives.get(0) == 1, "solo help")
	_clear_wave(only)
	_check(only.body.hp == 100 and not mode._solo, "solo help refunded")
	_wave()
	_hit(_attacker(), only)
	_step()
	var state := _state()
	_check(room.phase == Rules.RESULTS and state.winner == 1 and state.objective.stage == 2, "second solo help")
	_check(state.objective.title == "Поражение" and "2" in state.objective.reason, "lost wave absent")
	_check(room.act(100, "again", {}).is_empty(), "replay")
	_step(Room.COUNTDOWN_TICKS)
	mode = room.variant
	_check(mode._solo and mode.buying and mode.wave == 1 and mode.status.revives.is_empty(), "replay state")

func _expiry() -> void:
	_start(1)
	_wave()
	var f := room.fighters[100]
	_hit(_attacker(), f)
	_step(Survival.BLEED - 1)
	_check(room.phase == Rules.LIVE and mode.status.until == room.tick + 1 and f.body.hp == 1, "early bleed")
	_step()
	var state := _state()
	_check(room.phase == Rules.RESULTS and state.players[0].deaths == 1 and state.winner == 1, "bleed-out")
	_start(2)
	_wave()
	_hit(_attacker(), room.fighters[100])
	_hit(_attacker(), room.fighters[101])
	_step()
	state = _state()
	_check(room.phase == Rules.RESULTS and state.winner == 1, "simultaneous wipe")
	_check(state.objective.wounded == 0 and state.players[0].deaths == 1 and state.players[1].deaths == 1,
			"wounds left on results")

func _rescuers() -> void:
	_start(3)
	_wave()
	var f := room.fighters[100]
	var a := room.fighters[101]
	var b := room.fighters[102]
	a.body.position = f.body.position + Vector3.RIGHT
	b.body.position = f.body.position + Vector3.LEFT
	_hit(_attacker(), f)
	mode.press(a, true)
	_step(75)
	var key := room.suspend(101, 1000)
	_step()
	_check(key < 0 and mode._aid.is_empty(), "disconnected helper kept pressing")
	_check(room.reclaim(key, 123, 1500) and room.fighters[123] == a, "reclaim")
	_step(Survival.BLEED - Survival.HELP - 76)
	mode.press(a, true)
	mode.press(b, true)
	_step(Survival.HELP - 1)
	_check(f.body.hp == 1 and mode._aid.size() == 2, "overlapping aid")
	_step()
	_check(f.body.hp == 40 and mode._aid.is_empty() and mode.status.revives.size() == 1, "final tick aid")
	_check(not mode.interacting(a) and not mode.interacting(b), "stuck help button")

func _campaign() -> void:
	_start(5)
	var defender := room.fighters[100]
	for stage in range(1, 6):
		_wave()
		_check(mode.wave == stage and mode.quota == 14 + stage, "five-player quota")
		_clear_wave(defender, true)
	var state := _state()
	_check(state.phase == Rules.RESULTS and state.winner == 0 and state.players.size() == 5, "win")
	_check(state.red == 5 and state.yellow == 0 and state.players[0].kills == 85, "win summary")
	_check(state.objective.title == "Победа" and not room.ground.enabled, "win metadata")

func _combat() -> void:
	_start(1)
	_wave()
	var previous := shots
	var defender := room.fighters[100]
	var attacker := _attacker()
	var from := attacker.body.position
	covered = false
	for tick in 35 * int(Wire.HZ):
		_step()
		if mode.frozen(defender) or room.phase == Rules.RESULTS:
			break
	_check(attacker.body.position.distance_to(from) > 5.0, "bot did not approach")
	_check(shots > previous and mode.frozen(defender), "real bot shots did not down a defender")
	_check(mode._wounds.size() == 1, "real shot not intercepted")

func _entrances() -> void:
	_start(4)
	for gate in Survival.Lab.WAVES.size():
		room.fighters[100 + gate].body.position = Survival.Lab.WAVES[gate][0]
	_step(Survival.BUY)
	_check(not mode.buying and mode.sent == 0, "spawned on defender")
	_step(2 * int(Wire.HZ))
	_check(mode.sent == 3 and mode._alternate.is_finite(), "blocked entrances halted wave")
	for bot: Room.Fighter in room.fighters.values():
		if not bot.bot:
			continue
		for i in 4:
			_check(bot.body.position.distance_to(room.fighters[100 + i].body.position) > 4.9, "unsafe fallback")
	_check(_state().objective.marks[0] == mode._alternate, "fallback unmarked")
	var first := _attacker()
	var start := first.body.position
	_step(150)
	_check(first.body.position.distance_to(start) > 2.0, "airlock stuck")
	_start(1)
	_wave()
	var actor := _attacker()
	var life := actor.life
	actor.body.hp = 41
	actor.body.magazines[Guns.PISTOL - 1] = 9
	actor.body.position = Vector3(65, 0, 0)
	mode._unstick(actor.slot)
	var at := actor.body.position
	var viewer := room.fighters[100]
	_check(room.layout.contains(at) and not room.layout.exposed(room._space, viewer.body.eye(), at),
			"relocated into sight or out of bounds")
	_check(at.distance_to(viewer.body.position) >= 9.0, "relocated nearby")
	_check(actor.life == life and actor.body.ammo() == 9 and actor.body.hp == 41, "relocation reset gear")
	_check(mode.sent == 1 and mode.defeated == 0 and room.scores[1] == mode.quota
			and viewer.body.credits == 150 and viewer.kills == 0, "relocation credit")

func _partition() -> void:
	_start(2)
	_wave()
	var patient := room.fighters[100]
	var rescuer := room.fighters[101]
	patient.body.position = Vector3(10, 0, -8.3)
	rescuer.body.position = Vector3(10, 0, -9.9)
	_hit(_attacker(), patient)
	mode.press(rescuer, true)
	_step(Survival.HELP + 1)
	_check(mode._aid.is_empty() and patient.body.hp == 1, "aid through a lab wall")
	var reserved := room.suspend(100, 1100)
	_step(10)
	_check(room.reclaim(reserved, 115, 1500) and room.fighters[115] == patient, "wound rejoin")
	_check(_state().objective.wounded == 1 and mode.frozen(patient), "wound lost after reconnect")
	rescuer.body.position = patient.body.position + Vector3.RIGHT
	_step(Survival.HELP)
	_check(patient.body.hp == 40 and room._is_contact(patient), "aid after reconnect")

func _physics_process(_dt: float) -> bool:
	if room.get_physics_process_delta_time() <= 0.0:
		return false
	scene += 1
	match scene:
		1: _medical()
		2: _solo()
		3: _expiry()
		4: _rescuers()
		5: _campaign()
		6: _combat()
		7: _entrances()
		8: _partition()
		_:
			if not failures:
				print("PASS SURVIVAL checks=",checks," states=",snapshots," cleared=",removed," enemy_shots=",shots)
			quit(1 if failures else 0)
	return false
