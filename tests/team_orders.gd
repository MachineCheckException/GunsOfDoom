extends SceneTree
## No synthetic targeting or combat shortcuts. Use the same movement, shot,
## rewind and damage functions as an ordinary human-controlled Runner.
const Room = preload("res://logic/party_match.gd")
const Board = Room.Layout
const Guns = Room.Ballistics
const DT := 1.0 / Room.Wire.HZ
var room := Room.new()
var bot: Room.Fighter
var second: Room.Fighter
var third: Room.Fighter
var rival: Room.Fighter
var errors := 0
var checks := 0
var shots := 0
var covered := false
var entered := false

func _initialize() -> void:
	root.add_child(room)

func _check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		errors += 1
		if errors <= 18:
			printerr("FAIL team orders ", why)

func _smoke(_a: Vector3, _b: Vector3) -> bool:
	return covered

func _tick(f: Room.Fighter) -> Room.Command:
	room.tick += 1
	for member: Room.Fighter in room.fighters.values():
		member.history.record(room.tick, member.body.position, member.body.crouched)
	if room._move(f, DT):
		shots += 1
		room._fire(f, room.fighters.values())
	return room._commands[f.slot]

func _place(f: Room.Fighter, at: Vector3, yaw := 0.0) -> void:
	room._start_life(f, f.last_spawn, at, yaw)
	room._brains[f.slot]._pilot._rng.seed = 702 + f.slot
	f.body.run_tick(Room.Command.new(), DT, room._sound)

func _priority() -> void:
	_place(bot, Vector3.ZERO)
	_place(second, Vector3(-2, 0, 0))
	_place(third, Vector3(-5, 0, 0))
	_place(rival, Vector3(9, 0, 0))
	var point := Vector3.RIGHT
	# The factory now has a marked board across this sight line with a support at z=-3.29.
	# Keep the visible target in front of it and test the blind side too.
	var watch := Vector3.FORWARD * 2.8
	_check(not room.bot_order(-1, point) and not room.bot_order(60, point), "invalid slot")
	_check(not room.bot_order(rival.slot, point), "issued orders to a person")
	_check(not room.bot_order(0, Vector3.INF) and not room.bot_order(0, point, 0, NAN), "invalid point or TTL")
	_check(not room.bot_order(0, point, 0, 0.5, &"unknown"), "unknown role")
	_check(room.bot_order(0, Vector3.ZERO, 90, 2.0, &"use", watch), "refused use")
	_check(not room.bot_order(0, point, 89), "low priority overrode use")
	_check(room.bot_at_goal(0), "failed use arrival")
	_check(room.bot_mark(0, point, 0.5, 1) == 1, "wrong responder count")
	_check(room._brains[1].task.role == &"mark" and room._brains[2].task.role == &"", "wrong responder")
	_check(room.bot_mark(1, point) == 0 and room.bot_mark(-1, point) == 0, "marker crossed teams")
	_check(room.bot_mark(0, point * 2.0, 0.5, 1) == 1 and room._brains[1].task.point == point * 2.0,
			"marker did not refresh")
	covered = true
	for i in 45:
		var cmd := _tick(bot)
		_check(not cmd.shoot and not cmd.interact and not room.bot_has_contact(0), "blind fire or interaction")
		_tick(second)
	_check(room._brains[1].task.time <= 0.0 and room._brains[1].task.priority == -1, "marker did not expire")
	_check(absf(bot.body.yaw + PI * 0.5) < 0.07 and room.bot_at_goal(0), "did not watch flank")
	rival.body.position = Vector3.FORWARD * 5.0
	covered = false
	for i in 20:
		_tick(bot)
	_check(not room.bot_has_contact(0), "saw through the bullet-permeable board")
	rival.body.position = watch
	for i in 20:
		_tick(bot)
	_check(room.bot_has_contact(0), "did not see threat at switch")
	covered = true
	_tick(bot)
	_check(not room.bot_has_contact(0), "stale contact cancelled action")
	room.bot_clear_order(0)
	_check(not room.bot_at_goal(0), "stale reached state")
	_check(room.bot_order(0, Vector3.UP * 3.0) and not room.bot_at_goal(0), "other floor was close enough")
	_check(room.bot_order(0, point, 50, 0.25), "equal priority update")
	for i in 20:
		_tick(bot)
	_check(room._brains[0].task.time <= 0.0, "goal did not expire")
	covered = false

func _hazard() -> void:
	_place(bot, Vector3.ZERO)
	_place(second, Vector3(-12, 0, 0))
	_place(third, Vector3(-15, 0, 0))
	_place(rival, Vector3(15, 0, 0))
	covered = true
	_check(room.bot_order(0, Vector3.ZERO, 90, 8.0, &"hold"), "refused hold")
	_check(room.bot_avoid(1, Vector3.ZERO, 3.0, 3.0) == 0, "invalid hazard listener")
	_check(room.bot_avoid(0, Vector3.ZERO, -1.0, 3.0) == 0, "negative radius")
	_check(room.bot_avoid(-1, Vector3(0, 0, 0.5), 3.0, 2.0) >= 1, "ignored alarm")
	var furthest := 0.0
	for i in 140:
		var previous := bot.body.position
		_tick(bot)
		var feet := bot.body.position
		_check(previous.distance_to(feet) < 0.16 and feet.y >= -0.10, "hazard caused jump or teleport")
		furthest = maxf(furthest, feet.length())
		if i >= 60:
			_check(feet.distance_to(Vector3(0, 0, 0.5)) >= 3.0, "returned to active hazard")
	_check(furthest >= 2.6, "did not escape")
	for i in 150:
		_tick(bot)
	_check(room.bot_at_goal(0), "did not resume interrupted order at " + str(bot.body.position))
	_place(bot, Vector3(-6, 0, 0))
	_check(room.bot_order(0, Vector3(6, 0, 0), 50, 7.5, &"carry"), "refused crossing")
	room.bot_avoid(0, Vector3.ZERO, 1.65, 7.0)
	var closest := 100.0
	for i in 250:
		_tick(bot)
		closest = minf(closest, bot.body.position.length())
		if room.bot_at_goal(0):
			break
	_check(closest > 1.65, "ran through hazard " + str(closest))
	_check(room.bot_at_goal(0), "did not bypass hazard at " + str(bot.body.position))
	_place(bot, Vector3(6, 0, 0), PI)
	var pilot := room._brains[0]
	pilot._lane = PackedVector3Array([Vector3.ZERO, Vector3(-6, 0, 0)])
	pilot._side = -1.0
	room.bot_avoid(0, Vector3.ZERO, 1.65, 7.0)
	closest = 100.0
	for i in 260:
		_tick(bot)
		closest = minf(closest, bot.body.position.length())
		if bot.body.position.x < -5.0:
			break
	_check(closest > 1.65 and bot.body.position.x < -5.0, "ordinary patrol failed to bypass hazard")
	covered = false

func _infection() -> void:
	_place(bot, Vector3(-6, 0, 0))
	_place(rival, Vector3(6, 0, 0), PI)
	_check(not room.bot_melee(0), "knife granted without mode kit")
	bot.body.equip_chamber()
	bot.body.credits = 450
	_check(room.bot_melee(0), "refused knife role")
	_check(room.bot_order(0, Vector3.ZERO, 20, 10.0, &"attack"), "refused approach")
	shots = 0
	for i in 360:
		var cmd := _tick(bot)
		_check(bot.body.weapon == Guns.BLADE and not cmd.reload and not cmd.aim, "bot used another weapon")
		if cmd.shoot:
			_check(bot.body.position.distance_to(rival.body.position) <= 1.72, "knife struck from range")
		if rival.body.hp <= 0:
			break
	_check(rival.body.hp <= 0 and shots == 3 and bot.kills == 1, "knife kill count=" + str(shots))
	_check(bot.body.credits == 450 + Guns.KILL_REWARD, "automatic purchase in knife role")
	_place(rival, Vector3(6, 0, 0), PI)
	_place(bot, Vector3(-5, 0, 0))
	bot.body.equip_fixed(1)
	rival.body.equip_fixed(Guns.BLADE, false)
	_check(not room._brains[0].melee_only, "knife role leaked between lives")
	_check(room.bot_order(0, bot.body.position, 50, 10.0, &"hold", rival.body.position), "failed defence")
	shots = 0
	for i in 400:
		_tick(bot)
		if rival.body.hp <= 0:
			break
	_check(shots > 0 and rival.body.hp <= 0, "survivor did not fire on infected")
	_check(room.bot_at_goal(0), "defender left post")

func _transfer() -> void:
	_place(bot, Vector3.ZERO)
	_check(room.bot_order(0, Vector3.RIGHT), "missing order before conversion")
	_check(room.bot_avoid(0, Vector3.ZERO, 4.0, 3.0) > 0, "missing threat")
	bot.team = 1
	room.bot_team_changed(bot)
	var task := room._brains[0].task
	_check(task.time <= 0 and task.remaining <= 0, "old side retained instructions")
	_check(room.bot_mark(1, Vector3.ZERO) == 1, "new side did not receive mark")
	room._replace(bot, 1000)
	_check(task.time <= 0 and not room.bot_order(0, Vector3.ZERO), "incoming player inherited order")
	room._replace(bot, -1)
	_check(task.time <= 0 and not room.bot_has_contact(0), "recycled slot retained order")

func _physics_process(_dt: float) -> bool:
	if not entered:
		entered = true
		room.rules = Room.Rules.defaults()
		room.rules.arena = Board.FACTORY
		room.rules.bots = false
		room._rng.seed = 211
		room._launch()
		room.set_smoke_test(_smoke)
		return false
	bot = room._create_fighter(-1, 0)
	second = room._create_fighter(-2, 1)
	third = room._create_fighter(-3, 2)
	rival = room._create_fighter(52, Room.Wire.TEAM_SIZE)
	_priority()
	_hazard()
	_infection()
	_transfer()
	if not errors:
		print("PASS TEAM ORDERS checks=",checks," priorities, watch, marks, smoke, hazards, melee, conversion")
	quit(1 if errors else 0)
	return false
