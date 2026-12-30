extends "res://tests/charge_match.gd"
## Run the same objective and privacy assertions on either two-site card.
const Trade = preload("res://logic/weapon_trade.gd")
var card := Rules.CHARGE
var size := 3
var arena := Room.Layout.FULL
var routes := 0

func _initialize() -> void:
	if arena == Room.Layout.FULL:
		var map := StaticBody3D.new()
		var hull := CollisionShape3D.new()
		hull.shape = Room.MAP_SHAPE
		map.add_child(hull)
		root.add_child(map)
	super._initialize()

func _bases() -> void:
	var places: Array[Vector3] = []
	for f: Room.Fighter in room.fighters.values():
		var p := f.body.position
		_check(Trade.in_base(room.layout, mode.base_team(f), p), "outside team base")
		for other in places:
			_check(p.distance_to(other) >= 1.4, "overlapping starts")
		places.append(p)
		var neighbors := 0
		for other: Room.Fighter in room.fighters.values():
			if other != f and other.team == f.team and Trade._possible(room, f, other):
				neighbors += 1
		_check(neighbors > 0, "isolated seat cannot exchange a weapon")

func _sides() -> void:
	_start(card)
	_check(room.rules.size == size and room.layout.arena == arena and mode.dual, "wrong scenario")
	var sites := mode.sites
	var goals := Room.Layout.objectives(arena)
	_check(sites[0] == goals.a and sites[1] == goals.b and sites[0].distance_to(sites[1]) > 15.0,
			"distinct surveyed sites")
	var starts := {}
	for f: Room.Fighter in room.fighters.values():
		starts[f.slot] = f.body.position
	var score := [0, 0]
	for i in 4:
		_bases()
		if i == 3:
			for f: Room.Fighter in room.fighters.values():
				var other: int = (1 - f.team) * Wire.TEAM_SIZE + f.slot % Wire.TEAM_SIZE
				_check(f.body.position.distance_to(starts[other]) < 0.02 and mode.base_team(f) != f.team,
						"bases not exchanged")
		var slot: int = (0 if i < 3 else Wire.TEAM_SIZE) + (i % 3)
		var first: Room.Fighter = mode.by_slot(mode.status.carrier)
		_check(first.slot == slot and first.team == mode.attack, "carrier rotation")
		var guard: Room.Fighter = mode.by_slot((1 - mode.attack) * Wire.TEAM_SIZE)
		var a := i % 2
		var b := 1 - a
		_open()
		_place(first, sites[b])
		mode.press(first, true)
		_step(83)
		_check(mode.site == b and mode.status.progress == 83 and mode._destination() == sites[b], "site lock")
		_state()
		_place(first, sites[a])
		_step()
		_check(mode.site == -1 and mode.status.progress == 0 and not mode.interacting(first), "changed site mid-hold")
		mode.press(first, false)
		_step(4)
		_check(mode._destination() == sites[a], "bot escort ignored human leader")
		if i == 0:
			_until(Charge.PLANT)
		_plant(first, a)
		_check(mode.summary().marks[2] == sites[a] and mode.summary().title.ends_with("B" if a else "A"),
				"public marker and title disagree")
		_place(guard, sites[b])
		mode.press(guard, true)
		_step(70)
		_check(not mode.status.progress and mode.status.star < 0, "remote defuse")
		mode.press(guard, false)
		if i in [0, 1, 3]:
			_place(guard, sites[a])
			mode.press(guard, true)
			_step(Charge.DISARM)
			actions += 1
			_check("обезврежен" in mode.status.reason and mode.status.points[guard.slot] > 0, "disarm")
			score[guard.team] += 1
		else:
			_until()
			_check("взорвался" in mode.status.reason, "remaining fuse")
			score[first.team] += 1
		_check(mode.status.stage == Phase.RESULT and room.scores == score, "side score")
		_state()
		_until()

func _tactics() -> void:
	# Leave one human seat alone and let real bots cover three different
	# carriers, a dropped charge and the change of sides. Hide combatants
	# to test navigation separately from the live-fire match below.
	for slot in Wire.TEAM_SLOTS:
		room._brains[slot]._pilot._rng.seed = 311 + 227 * slot
	_start(card, true)
	room.set_smoke_test(func(_a: Vector3, _b: Vector3) -> bool: return true)
	var rounds := 4 if extended else 2
	for i in rounds:
		var intended := i % 2
		_open()
		if i == 0:
			room._die(room.fighters[100], null)
		var defenders := [0, 0]
		for f: Room.Fighter in room.fighters.values():
			if f.team == mode.attack or not f.bot:
				continue
			var goal := room._brains[f.slot].task.point
			for n in 2:
				defenders[n] += int(goal.distance_to(mode.sites[n]) < 8.0)
		_check(defenders.min() > 0, "defence did not split")
		var picked := false
		var planted := -1
		var removed := false
		for tick in Charge.BATTLE + Charge.BURN:
			_step()
			if mode.status.carrier >= 0:
				picked = picked or mode.by_slot(mode.status.carrier).bot
			if mode.status.stage == Phase.ARMED:
				planted = mode.site
			if mode.status.stage == Phase.DEFUSE:
				removed = mode.by_slot(mode.status.star).bot
			if mode.status.stage == Phase.RESULT:
				break
		_check(picked and planted == intended and removed and "обезврежен" in mode.status.reason, "bot objective")
		if picked and planted == intended and removed and "обезврежен" in mode.status.reason:
			routes += 1
		_state()
		print("PLANT card=", card, " half=", mode.attack, " expected=", intended, " site=", planted,
				" bot_pickup=", picked, " removal=", removed, " result=", mode.status.reason)
		_until()

func _escort() -> void:
	_clear()
	room.rules = Rules.preset(card)
	room._launch()
	mode = room.variant
	room.set_smoke_test(func(_a: Vector3, _b: Vector3) -> bool: return true)
	var origin: Vector3 = mode.by_slot(0).body.position
	_until()
	var escort := -1
	for tick in (14 if arena == Room.Layout.FULL else 5) * Charge.HZ:
		_step()
		if tick % 35 == 0 and mode.status.stage == Phase.FIGHT:
			for i in size:
				if room._brains[i].task.role == &"escort":
					if escort < 0:
						escort = i
					_check(i == escort, "escort assignment oscillated")
	_check(escort >= 0, "no escort")
	var minimum := 36.0 if arena == Room.Layout.FULL else 12.0
	for i in size:
		var f: Room.Fighter = mode.by_slot(i)
		_check(f and f.body.position.distance_to(origin) > minimum, "stuck near attacking base")

func _physics_process(_dt: float) -> bool:
	if room.get_physics_process_delta_time() <= 0.0:
		return false
	scene += 1
	match scene:
		1: _sides()
		2: _tactics()
		3: _escort()
		4:
			var first_won := 0
			for i in (10 if extended else 1):
				first_won += _battle(card, i)
			if extended:
				print("OPENERS ", first_won, "/10")
		_:
			if not failures:
				print("PASS CHARGE SITES size=", size, " checks=", checks, " states=", states,
						" actions=", actions, " bot_routes=", routes, " shots=", shots)
			quit(1 if failures else 0)
	return false
