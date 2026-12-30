extends SceneTree
## Exercise real weapon swaps, body movement and readiness on the factory floor.
const Room = preload("res://logic/party_match.gd")
const Guns = Room.Ballistics
const DT := 1.0 / Room.Wire.HZ
var room := Room.new()
var bot: Room.Fighter
var target: Room.Fighter
var errors := 0
var checks := 0
var started := false
var tested := 0

func _initialize() -> void:
	root.add_child(room)

func _check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		errors += 1
		if errors <= 15:
			printerr("FAIL team weapons ", why)

func _loadout(weapon: int, distance: float) -> void:
	room._start_life(bot, bot.last_spawn, Vector3.LEFT * (distance * 0.5), 0.0)
	room._start_life(target, target.last_spawn, Vector3.RIGHT * (distance * 0.5), PI)
	bot.body.equip_fixed(weapon, false)
	bot.body.run_tick(Room.Command.new(), DT, room._sound)
	target.body.run_tick(Room.Command.new(), DT, room._sound)
	room._brains[0]._pilot._rng.seed = 13 + weapon

func _shot(weapon: int) -> void:
	var start := 27.0 if weapon == Guns.PIKE else 16.0
	_loadout(weapon, start)
	var pilot := room._brains[0]._pilot
	var fired := false
	for i in 490:
		room.tick += 1
		target.history.record(room.tick, target.body.position, false)
		if not room._move(bot, DT):
			continue
		var distance := bot.body.position.distance_to(target.body.position)
		_check(bot.body.weapon == weapon and bot.body.can_fire(), "invalid weapon or early trigger")
		_check(distance <= Guns.shot_range(weapon) + 0.1, "beyond legal reach")
		if weapon == Guns.PIKE:
			_check(bot.body.aim_blend == 1.0 and bot.body.ballistics.deviation() < deg_to_rad(0.35),
					"hip fire or moving sniper")
			_check(distance > 25.0, "sniper rushed lane")
		elif weapon in [2, Guns.DOUBLE]:
			_check(distance <= 7.6 and distance < start * 0.5, "shotgun fired across a hall")
		elif weapon == Guns.BLADE:
			_check(distance <= 1.65, "knife missed contact")
		_check(distance <= pilot.hold_range + 0.1, "wrong tactical range")
		room._fire(bot, [bot, target])
		fired = true
		print("WEAPON ",Guns.weapon_name(weapon)," ticks=",i," range=",snappedf(distance,0.1))
		break
	_check(fired, "did not engage with " + Guns.weapon_name(weapon))
	tested += 1

func _pellets() -> void:
	_loadout(Guns.DOUBLE, 5.8)
	var ally := room._create_fighter(90, 1)
	room._start_life(ally, ally.last_spawn, Vector3(0, 0, 0.70), PI)
	for i in 120:
		var cmd := room._next_command(bot, DT)
		_check(not cmd.shoot, "pellet cone crossed ally")
		cmd.move = Vector2.ZERO
		bot.body.run_tick(cmd, DT, room._sound)
	_check(room.bot_has_contact(0), "test lacked a visible target")
	room._detach_fighter(ally)
	ally.body.free()
	var fired := false
	for i in 120:
		if room._move(bot, DT):
			fired = true
			break
	_check(fired, "failed to fire after cone cleared")

func _physics_process(_dt: float) -> bool:
	if not started:
		started = true
		room.rules = Room.Rules.defaults()
		room.rules.arena = Room.Layout.FACTORY
		room.rules.bots = false
		room._rng.seed = 198
		room._launch()
		return false
	bot = room._create_fighter(-1, 0)
	target = room._create_fighter(70, 30)
	for weapon in range(1, Guns.WEAPON_COUNT + 1):
		_shot(weapon)
	if Guns.valid_weapon(Guns.DOUBLE):
		_pellets()
	if not errors:
		print("PASS TEAM WEAPONS count=",tested," checks=",checks," range, scope, pellet safety")
	quit(1 if errors else 0)
	return false
