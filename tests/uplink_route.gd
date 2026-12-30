extends "res://tests/route.gd"
## --south takes the service passage instead of the gallery.
## --plain bypasses the hidden stash. --bypass sprints onto the locked pad
## without firing in the courtyard, while the Warden is still alive.
const STEPS := [
	Vector2(7.4,17.5), Vector2(14.5,17.5), Vector2(19.2,17.5), Vector2(14.5,17.5),
	Vector2(14.5,12.6), Vector2(14.5,7.5), Vector2(6.6,7.5), Vector2(5.5,4.9),
	Vector2(5.5,7.5), Vector2(2,7.5), Vector2(1.6,5.55), Vector2(2,7.5),
	Vector2(14.5,7.5), Vector2(14.5,17.5), Vector2(23.9,17.5), Vector2(27.8,17.5),
	Vector2(25.5,17.5), Vector2(25.5,15.2), Vector2(25.5,17.5), Vector2(28.7,17.5),
	Vector2(32.4,17.5), Vector2(35.55,17.5)
]
const GALLERY := [Vector2(35.55,12.55), Vector2(38.5,10.45), Vector2(44.5,10.5), Vector2(44.85,15.65)]
const LOWER := [Vector2(35.5,21.5), Vector2(35.5,22.45), Vector2(37.6,22.5),
		Vector2(38.5,23.5), Vector2(39.4,22.4), Vector2(44.6,22.5), Vector2(44.5,23.5), Vector2(45.1,19)]
const PIER := [Vector2(45.1,17.5), Vector2(50.5,17.5)]
const EYES := {0: Vector2(0, .13), 5: Vector2(PI, -.08), 7: Vector2(-PI*.5, -.11),
	14: Vector2(-.99,.11), 19: Vector2(0,.27), 20: Vector2(0,.31), 22: Vector2(.88,.31),
	23: Vector2(PI*.5,.25)}
const SHOTS := {0:"landing",2:"interlock",4:"pressure",5:"sump",6:"vault",7:"fuse",
	10:"stash",14:"console",15:"launch-seal",17:"online",19:"court",20:"warden",22:"north",23:"gallery"}
var warden: Actor
var southern := "--south" in OS.get_cmdline_user_args()
var plain := "--plain" in OS.get_cmdline_user_args()
var challenge := "--bypass" in OS.get_cmdline_user_args()
var course := STEPS + (LOWER if southern else GALLERY) + PIER
var fought := false
var saw_volley := false
var previous_health := 0

func chapter() -> int:
	return 3

func fail(reason: String) -> void:
	printerr("FAIL Uplink ", reason, " tick ", game.ticks, " at ", game.player.position,
		" HP ", game.player.hp, " kills ", game.combat.kills, " next ", course[mini(target, course.size()-1)])
	stopped = true
	quit(1)

func _door(id: int) -> bool:
	for gate in game.station.gates:
		if gate.tag == id:
			return gate.raised
	return false

func _guard(id: int, delta: float) -> void:
	# Approach the actual control and use it while locked. The prompt is
	# asserted without depending on the current interface language.
	var cmd := Command.new()
	cmd.look.x = -game.player.yaw
	cmd.interact = true
	game.step(cmd, delta)
	if game.mission.prompt.is_empty() or _door(id):
		fail("premature unlock at " + str(id))

func _physics_process(delta: float) -> bool:
	if stopped or waiting:
		return false
	if phase < 0:
		if challenge:
			course = STEPS.slice(0,20) + [Vector2(31.7,17.5), Vector2(32.1,22.5)] + LOWER.slice(1) + PIER
		warden = game.mission.warden
		if game.chapter != chapter() or not warden or not warden.is_warden or warden.hp != Actor.WARDEN_HP:
			fail("unenhanced final fight")
			return false
		previous_health = warden.hp
		if game.enemies != 13 or game.station.gates.size() != 4:
			fail("roster")
		phase = 0
		snap("uplink-start")
		return false
	if warden.awake and warden.delay > 0 and warden.charge == 0:
		saw_volley = true
	if warden.hp < previous_health:
		if not game.mission.online or not _door(3):
			fail("damaged protected Warden")
			return false
		if not fought:
			snap("defender")
		fought = true
		previous_health = warden.hp
		if waiting:
			return false
	if game.mode == Game.Mode.WON and challenge:
		fail("escaped past live Warden")
		return false
	if game.mode == Game.Mode.WON:
		if game.mission.secret == plain or not game.mission.online or not game.mission.fuse or not fought or warden.hp > 0:
			fail("incomplete")
			return false
		if not saw_volley:
			fail("fight ended before first volley")
			return false
		if not southern and game.enemies != game.combat.kills:
			fail("gallery not cleared")
			return false
		print("PASS Uplink south=",southern," plain=",plain," ticks=",game.ticks," health=",game.player.hp," kills=",game.combat.kills,
				" enemies=",game.enemies," shots=",game.combat.shots," warden=",warden.hp)
		quit()
		return false
	if target >= course.size():
		fail("extraction did not activate")
		return false
	var position := game.player.position
	var goal: Vector2 = course[target]
	if Vector2(position.x,position.z).distance_to(goal) < .20:
		if challenge and target == course.size() - 1:
			if warden.hp <= 0 or game.mode != Game.Mode.PLAY:
				fail("bypass did not test a living Warden")
				return false
			print("PASS Uplink bypass prevented at ",position," warden=",warden.hp," hp=",game.player.hp)
			quit()
			return false
		if target == 2:
			_guard(2,delta)
		if target == 7 and not game.mission.fuse:
			fail("fuse")
		if target == 10 and (not game.mission.secret or game.player.armor <= 0):
			fail("secret")
		if target == 15:
			_guard(3,delta)
		if target == 17 and not game.mission.online:
			var button := Command.new()
			button.look.x = -PI*.5 - game.player.yaw
			button.interact = true
			game.step(button,delta)
			if not game.mission.online:
				fail("console")
			return false
		if EYES.has(target) or target == course.size() - 2:
			var look := Command.new()
			look.look = EYES.get(target, Vector2.ZERO) - Vector2(game.player.yaw,game.player.pitch)
			game.step(look,delta)
		if SHOTS.has(target):
			snap(SHOTS[target])
		elif target == course.size() - 2:
			snap("pier")
		print("at=", target, " ", position, " t=",game.ticks," kills=",game.combat.kills," hp=",game.player.hp," shield=",game.player.armor)
		target = 12 if plain and target == 7 else target + 1
		budget = 0
		return false
	budget += 1
	if budget > 520 or game.mode != Game.Mode.PLAY:
		fail("stuck heading to " + str(goal))
		return false
	var walk := pilot(goal)
	if plain and target == 12:
		walk.interact = false
	if challenge and game.mission.online:
		var offset := goal - Vector2(position.x,position.z)
		walk.look.x = wrapf(offset.angle() - game.player.yaw, -PI, PI)
		walk.shoot = false
		walk.move = Vector2.RIGHT * clampf(offset.length() * 2,.2,1.0)
		walk.sprint = true
	walk.look.y = -game.player.pitch
	game.step(walk,delta)
	return false
