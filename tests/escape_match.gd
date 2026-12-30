extends "res://tests/short_modes.gd"
## Exercise the same preset, server simulation and room packets used by
## friends. No socket is created and all positions come from normal spawns.
const Escape = preload("res://logic/escape_match.gd")
const Plan = Escape.Plan
const HZ := Escape.HZ
var captures := 0
var drops := 0
var deliveries := 0
var site_mask := 0
var largest := 0

func _contract() -> void:
	var rules := Rules.preset(Rules.ESCAPE)
	check(Rules.ESCAPE == 36 and Rules.presets().has(Rules.ESCAPE), "preset")
	check(Rules.valid(rules) and Rules.capacity(rules) == 4 and rules.bots, "pairs")
	check(Rules.arena(rules) == Escape.Layout.FACTORY and rules.minutes == 5 and rules.limit == 1, "map and time")
	check(Rules.fixed_weapon(rules) == 1 and not Rules.shop_enabled(rules), "equal kits")
	for key in ["size", "arena", "limit", "bots", "minutes"]:
		var invalid := rules.duplicate()
		invalid[key] = false if key == "bots" else 3
		check(not Rules.valid(invalid), "fixed " + key)
	for count in range(1,5):
		begin(rules, count)
		check(room.variant is Escape and room.fighters.size() == 4 and not room.score_on_kill, "launched")
		var humans := 0
		for f in room.fighters.values():
			humans += int(not f.bot)
			check(f.body.weapon == 1, "rifle")
		check(humans == count, "fills open seats only")
		var data := Packet.packets(room.state())
		check(data.size() == 1 and Packet.state(data[0], 1).rules == rules, "wire card")

func _game(count: int) -> void:
	begin(Rules.preset(Rules.ESCAPE), count)
	var mode: Escape = room.variant
	var stage := -1
	var sites := 0
	var was_captured := false
	for i in 300 * HZ:
		room.tick += 1
		room.step(DT)
		if room.phase == Rules.RESULTS:
			break
		if stage != mode.status.stage:
			stage = mode.status.stage
			if stage == Plan.TRANSIT and not was_captured:
				captures += 1
				was_captured = true
			if stage == Plan.DROPPED:
				drops += 1
				was_captured = false
			if Plan.site(stage) >= 0:
				sites |= 1 << Plan.site(stage)
			for side in 2:
				var s := room.state()
				s.objective = mode.for_side(side)
				var data := Packet.packets(s)
				check(data.size() == 1, "one state")
				if data.is_empty():
					continue
				largest = maxi(largest, data[0].size())
				var packet := Packet.state(data[0], 1)
				check(packet.objective.carrier == (mode.slot if mode.team == side else -1), "private slot")
				check(packet.objective.marks[0] == (mode.cargo if mode.team == side else mode.status.marks[0]), "private mark")
		if i % (30 * HZ) == 0 and "--trace" in OS.get_cmdline_user_args():
			for f in room.fighters.values():
				if f.bot:
					var order := room._brains[f.slot].task
					print("BOT ", f.slot, " at ", f.body.position, " target ", order.point, " role ", order.role)
	check(room.phase == Rules.RESULTS and room.tick - room.start_tick <= 300*HZ, "bounded")
	if mode.done:
		check(mode.winner in [0,1] and room.scores[mode.winner] == 1, "victory")
		deliveries += 1
	site_mask |= sites
	print("ESCAPE humans=",count," t=",room.tick-room.start_tick," stage=",mode.status.stage," sites=",sites,
			" winner=",mode.winner," pickups=",captures," drops=",drops)

func _run() -> void:
	room._rng.seed = 16013
	for i in room._brains.size():
		room._brains[i]._pilot._rng.seed = 15000 + i
	_contract()
	_game(1)
	_game(2)
	_game(3)
	check(captures >= 3 and deliveries >= 2 and site_mask > 0, "AI plays the objective")
	if not failed:
		print("PASS escape match checks=",checks," wins=",deliveries," sites=",site_mask," largest_frame=",largest)
	quit(int(failed))
