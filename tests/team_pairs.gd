extends SceneTree
## Partner lifecycle and expert behaviour with normal runner commands.
## The second stage runs all thirty pairs against live opponents on Full.
const Match = preload("res://logic/team_match.gd")
const Brain = Match.Brain
const Wire = Match.Wire
const DT := 1.0 / Wire.HZ
var room := Match.new()
var floor_body := StaticBody3D.new()
var lead: Match.Fighter
var second: Match.Fighter
var foe: Match.Fighter
var started := false
var checks := 0
var failures := 0
var watches := 0
var retreats := 0
var smoke := false

func _initialize() -> void:
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(80, 1, 80)
	floor_body.position.y = -0.5
	floor_body.add_child(shape)
	root.add_child(floor_body)
	root.add_child(room)

func _obscured(_a: Vector3, _b: Vector3) -> bool:
	return smoke

func _check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		if failures <= 12:
			printerr("FAIL team pairs ",why)

func _form() -> void:
	room._start_life(lead, 0, Vector3(2, 0.005, 0), PI / 2)
	room._start_life(second, 1, Vector3(0, 0.005, 0), 0.0)
	room._start_life(foe, 0, Vector3(-15, 0.005, -15), PI)
	for f: Match.Fighter in [lead, second, foe]:
		f.body.run_tick(Match.Command.new(), DT, room._sound)
	room._refresh_contacts()
	var first := room._brains[0]
	var rear := room._brains[1]
	_check(first.pair.partner == second.body and rear.pair.partner == lead.body, "asymmetric pair")
	_check(first._lane == rear._lane and first._stagger < rear._stagger and rear.pair.following,
			"approaches or order")
	rear._scan = 0

func _corridor() -> void:
	_form()
	var brain := room._brains[1]
	lead.body.magazines[lead.body.weapon - 1] = 0
	lead.body.tick_reload(false)
	for i in 35:
		_check(not room._move(second, DT), "fired on shared bearing")
		lead.body.tick_reload(false)
	_check(brain.pair.hold > 0.0 and absf(second.body.yaw - atan2(14, 2)) < 0.08,
			"did not cover reloading teammate")
	_check(second.body.position.length() < 0.1 and not brain._focus, "abandoned post or inherited enemy")
	smoke = true
	for i in 32:
		room._move(second, DT)
	_check(brain.pair.hold == 0.0, "renewed support through smoke")
	smoke = false
	_form()
	var graph := AStar3D.new()
	for i in 4:
		graph.add_point(i, [Vector3.LEFT * 4, Vector3.ZERO, Vector3.RIGHT * 4, Vector3.BACK * 4][i])
	for i: int in [0, 2, 3]:
		graph.connect_points(1, i)
	brain._pilot._lanes = graph
	brain._pilot._path = PackedInt64Array([0, 1, 2])
	brain._pilot._leg = 1
	var cmd := Match.Command.new()
	cmd.sprint = true
	brain.pair.move(brain, second.body, cmd, DT, true)
	_check(brain.pair.watch == Vector3.BACK * 4 and brain.pair.hold > 0.0 and not cmd.sprint,
			"ignored junction flank")
	for i in 90:
		brain.pair.move(brain, second.body, cmd, DT, true)
	_check(brain.pair.hold == 0.0, "permanent junction stop")
	room.bot_order(1, Vector3.RIGHT * 4, 80, 3.0, &"carry")
	lead.body.reload_ticks = 40
	brain.pair.move(brain, second.body, cmd, DT, true)
	_check(brain.pair.hold == 0.0, "abandoned delivery")

func _loss() -> void:
	_form()
	var brain := room._brains[1]
	room._die(lead, foe)
	_check(not brain.pair.partner and brain.pair.retreat > 0.0 and brain.pair.watch == lead.body.position,
			"lost partner not seen or hidden attacker leaked")
	_check(brain.pair.fallback.x < -2.0 and brain.pair.fallback.z == 0.0, "wrong retreat")
	for i in 45:
		room._move(second, DT)
	_check(second.body.position.x < -2.2 and absf(second.body.yaw) < 0.10 and not brain._focus,
			"failed to retreat facing passage")
	for i in 45:
		room._move(second, DT)
	_check(brain.pair.retreat <= 0.0, "permanent retreat")
	var original := room._brains[0]._lane.duplicate()
	_form()
	_check(original == room._brains[0]._lane, "split on first death")
	room._die(lead, foe)
	room._start_life(lead, 0, Vector3(2, 0.005, 0), 0.0)
	_check(original != room._brains[0]._lane, "repeated same approach after two deaths")

func _turnover() -> void:
	lead.deaths = 0
	_form()
	var brain := room._brains[1]
	lead.team = 1
	room.bot_team_changed(lead)
	room._refresh_contacts()
	_check(not brain.pair.partner and not brain.pair.retreat and not room._brains[0].pair.partner,
			"partner across sides")
	lead.team = 0
	room.bot_team_changed(lead)
	room._refresh_contacts()
	_check(brain.pair.partner == lead.body, "missed returning ally")
	room._replace(lead, 111)
	room._refresh_contacts()
	_check(brain.pair.partner == lead.body and not lead.bot and not brain.pair.retreat,
			"replacement mistaken for death")
	room._detach_fighter(lead)
	lead.body.free()
	room._refresh_contacts()
	_check(not brain.pair.partner and not brain.pair.retreat, "retained disconnected player")
	for f: Match.Fighter in room.fighters.values():
		room._detach_fighter(f)
		f.body.free()
	_check(room.configure_bots(Brain.Skill.STANDARD), "normal skill")
	var normal := room._create_fighter(-1, 0)
	_check(not room._brains[0].pair, "normal bot kept partner")
	room._detach_fighter(normal)
	normal.body.free()

func _battle() -> void:
	_check(room.configure_bots(Brain.Skill.EXPERT), "expert skill")
	room._rng.seed = 1298
	for slot in Wire.TEAM_SLOTS:
		room._create_fighter(-1 - slot, slot)
		room._brains[slot]._pilot._rng.seed = 580 + slot
	room._refresh_contacts()
	for slot in Wire.TEAM_SLOTS:
		var mate := room.fighters[-1 - (slot ^ 1)]
		var brain := room._brains[slot]
		_check(brain.pair.partner == mate.body and Wire.side(slot) == mate.team, "invalid Full pair")
		_check(brain._lane == room._brains[mate.slot]._lane, "unequal opening lanes")
	var duration := 3150 if "--all" in OS.get_cmdline_user_args() else 1400
	for i in duration:
		room.tick += 1
		room._advance(DT)
		if i % 10 == 0:
			for f: Match.Fighter in room.fighters.values():
				if f.body.hp <= 0:
					continue
				var pair := room._brains[f.slot].pair
				watches += int(pair.hold > 0)
				retreats += int(pair.retreat > 0)
				if pair.partner:
					_check(pair.partner.hp > 0, "kept dead buddy")
	var kills := 0
	var deaths := 0
	for f: Match.Fighter in room.fighters.values():
		kills += f.kills
		deaths += f.deaths
	_check(kills == deaths and kills == room.scores[0] + room.scores[1] and room.scores.min() > 0, "Full score")
	_check(watches > 0 and retreats > 0, "no assistance in Full match")

func _physics_process(_dt: float) -> bool:
	if room.get_physics_process_delta_time() <= 0.0:
		return false
	if not started:
		started = true
		room.configure_bots(Brain.Skill.EXPERT)
		room.set_smoke_test(_obscured)
		lead = room._create_fighter(-1, 0)
		second = room._create_fighter(-2, 1)
		foe = room._create_fighter(100, Wire.TEAM_SIZE)
		_corridor()
		_loss()
		_turnover()
		room.set_smoke_test(Callable())
		room.scores.fill(0)
		floor_body.free()
		var map := StaticBody3D.new()
		var hull := CollisionShape3D.new()
		hull.shape = Match.MAP_SHAPE
		map.add_child(hull)
		root.add_child(map)
		return false
	_battle()
	if not failures:
		print("PASS TEAM PAIRS checks=", checks, " watches=", watches, " retreats=", retreats, " score=", room.scores)
	quit(1 if failures else 0)
	return false
