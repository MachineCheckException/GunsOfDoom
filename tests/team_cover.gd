extends SceneTree
## Deterministic exposed, covered, low, blocked and unsupported reload cases.
## Only the initial sight line is held fixed. The same runner that moves a
## player must reach and stay in cover through the last tick of the reload.
const Match = preload("res://logic/team_match.gd")
const Brain = Match.Brain
const Guns = Match.Ballistics
const DT := 1.0 / Match.Wire.HZ
var room := Match.new()
var bot: Match.Fighter
var enemy: Match.Fighter
var brain: Brain
var errors := 0
var checks := 0
var sheltered := 0

func _box(position: Vector3, size: Vector3) -> void:
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = size
	var block := StaticBody3D.new()
	block.position = position
	block.add_child(shape)
	root.add_child(block)

func _initialize() -> void:
	_box(Vector3(0, -0.5, 0), Vector3(40, 1, 90))
	_box(Vector3(3, 1.5, 3), Vector3(0.3, 3, 4))
	_box(Vector3(3, 1.5, -13), Vector3(0.3, 3, 4))
	_box(Vector3(2, 0.65, 15), Vector3(0.3, 1.30, 5))
	_box(Vector3(3, 1.5, 33), Vector3(0.3, 3, 4))
	_box(Vector3(0, 1.5, 31.0), Vector3(2.0, 3, 0.25))
	_box(Vector3(3, 1.5, 47), Vector3(0.3, 3, 4))
	root.add_child(room)

func _check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		errors += 1
		if errors <= 15:
			printerr("FAIL team cover ", why)

func _stage(z: float, skill := Brain.Skill.STANDARD) -> void:
	room._start_life(bot, 0, Vector3(0, 0.005, z), 0.0)
	room._start_life(enemy, 0, Vector3(9, 0.005, z), PI)
	bot.body.equip_fixed(1)
	bot.body.run_tick(Match.Command.new(), DT, room._sound)
	enemy.body.run_tick(Match.Command.new(), DT, room._sound)
	brain.reset(0, 0, skill)
	brain._pilot._rng.seed = 477
	# Observe until the gun is empty. No world movement during acquisition.
	bot.body.cooldown = 70
	for i in 65:
		var frame := room._next_command(bot, DT)
		frame.move = Vector2.ZERO
		frame.jump = false
		bot.body.run_tick(frame, DT, room._sound)
	_check(room.bot_has_contact(0) and brain._pilot._reaction <= 0.0, "missing initial sight")
	bot.body.magazines[0] = 0
	bot.body.tick_reload(false)

func _reload(z: float, side: int, skill: int) -> void:
	_stage(z, skill)
	var concealed := 0
	var selected := Vector3.INF
	var total := Guns.reload_duration(1)
	for i in total:
		room.tick += 1
		_check(not room._move(bot, DT), "fired mid-reload")
		if i == 0:
			selected = brain._shelter
			_check(selected.is_finite(), "no cover selected")
		var at := bot.body.position
		_check(brain._shelter == selected and not bot.body.slide_ticks, "changed shelter or slid")
		if not brain._pilot._clear(room._space, enemy.body.eye(), bot.body.eye()):
			concealed += 1
			if concealed == 10:
				# A hidden opponent shifting along the wall should not move the destination.
				enemy.body.position.z += 0.45 * side
		_check(bot.body.reload_ticks == total - i - 1 and at.y > -0.01, "timing or floor")
	_check(bot.body.ammo() == Guns.capacity(1) and not bot.body.reload_ticks, "reload did not finish")
	_check(concealed >= 70 and not room.bot_has_contact(0), "exposed during reload at z=%s" % z)
	if side:
		_check((bot.body.position.z - z) * side > 1.65 and not bot.body.crouched, "wrong corner")
	else:
		_check(bot.body.crouched and absf(bot.body.position.z - z) < 0.10, "did not use low cover")
	room._move(bot, DT)
	_check(not brain._shelter.is_finite() and not bot.body.crouched, "stayed in cover after reload")
	sheltered += concealed

func _limits() -> void:
	for z: float in [30.0, 44.0, -30.0]:
		_stage(z)
		room._move(bot, DT)
		_check(brain._searched and not brain._shelter.is_finite(), "chose blocked, missing or airborne route")
	_stage(0.0, Brain.Skill.PRACTICE)
	room._move(bot, DT)
	_check(not brain._searched, "training opponent used advanced cover")
	_stage(0.0)
	room.bot_order(0, bot.body.position, 90, 2.0, &"use")
	room._move(bot, DT)
	_check(not brain._searched and room.bot_at_goal(0), "abandoned an interaction")
	_stage(0.0)
	room._move(bot, DT)
	room.bot_avoid(0, brain._shelter, 3.0, 1.0)
	room._move(bot, DT)
	_check(not brain._shelter.is_finite() and room._commands[0].move.y < 0, "entered danger")

func _physics_process(_dt: float) -> bool:
	if room.get_physics_process_delta_time() <= 0.0:
		return false
	bot = room._create_fighter(-1, 0)
	enemy = room._create_fighter(80, Match.Wire.TEAM_SIZE)
	brain = room._brains[0]
	for level: int in [Brain.Skill.STANDARD, Brain.Skill.EXPERT]:
		_reload(0.0, 1, level)
		_reload(-10.0, -1, level)
		_reload(15.0, 0, level)
	_limits()
	if not errors:
		print("PASS TEAM COVER checks=", checks, " hidden_ticks=", sheltered, " corners, crouch, ledge, danger")
	quit(1 if errors else 0)
	return false
