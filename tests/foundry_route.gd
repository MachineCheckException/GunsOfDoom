extends "res://tests/route.gd"
## Walk through the tooling loop, test the unpowered door, visit the
## vault and fuse, try the wrong switch first, then take the upper gallery.
const PATH := [
	Vector2(9.25, 17.5), Vector2(11.25, 17.5), Vector2(11, 10.5), Vector2(11, 6), Vector2(13.5, 5.65),
	Vector2(17, 6.6), Vector2(17, 15.5), Vector2(17, 17.5), Vector2(25, 17.5), Vector2(14.5, 17.5),
	Vector2(14.5, 21.5), Vector2(14.5, 25), Vector2(12.15, 24.9), Vector2(12.2, 28), Vector2(8.65, 28),
	Vector2(5.1, 28), Vector2(5.1, 25.3), Vector2(5.1, 28), Vector2(13.5, 28), Vector2(14.5, 25.5),
	Vector2(21.3, 25.5), Vector2(24, 26), Vector2(14.5, 25.5), Vector2(14.5, 17.5), Vector2(25, 17.5),
	Vector2(29.5, 17.5), Vector2(36.5, 17.5), Vector2(43, 17.5), Vector2(43, 15.5), Vector2(42.85, 18.3),
	Vector2(40.5, 21.15), Vector2(40.5, 17.5), Vector2(29.5, 17.5), Vector2(29.5, 13.5), Vector2(29.5, 5.5),
	Vector2(30.95, 5.5), Vector2(31.3, 7.5), Vector2(37.5, 7.5), Vector2(42.5, 7.5), Vector2(42.5, 14.7),
	Vector2(43, 15.5), Vector2(42.85, 18.3), Vector2(40.5, 21.4), Vector2(40.5, 26.5), Vector2(46.5, 26.5),
]
const VIEWS := {1:"ladle", 8:"locked", 10:"pump", 14:"vault", 20:"fuse", 25:"stair", 28:"wrong",
	35:"auxiliary", 37:"bridge", 40:"main", 44:"victory"}
const LOCK := 8
const MAIN_FIRST := 28
const EXIT_LOCK := 30
const AUXILIARY := 35
const MAIN := 40

func chapter() -> int:
	return 2

func _open(tag: int) -> bool:
	for gate in game.station.gates:
		if gate.tag == tag:
			return gate.raised
	return false

# Cross-check the topology independently of the pilot. An open decorative
# side aisle must never turn a mandatory gate or the secret into a shortcut.
func _reachable(doors: Array) -> Dictionary:
	var origin: Vector3 = game.station.get_node("Start").position
	var tiles := game.station.rooms
	var work := [Vector2i(floori(origin.x), floori(origin.z))]
	var reached := {work[0]: true}
	while not work.is_empty():
		var tile: Vector2i = work.pop_back()
		for step: Vector2i in [Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT]:
			var other := tile + step
			if not tiles.has(other) or reached.has(other):
				continue
			if tiles[other].gate and tiles[other].gate not in doors:
				continue
			if tiles[other].position.y - tiles[tile].position.y > 0.3:
				continue
			work.append(other)
			reached[other] = true
	return reached

func _setup() -> void:
	var station := game.station
	if game.chapter != chapter() or game.enemies != 21 or station.gates.size() != 4 or not station.has_node("AuxTerminal"):
		fail("wrong chapter")
		return
	for actor in game.actors:
		if not station.room_at(actor.home) or not is_equal_approx(station.ground(actor.home), actor.home.y):
			fail("misplaced " + actor.name)
	var cold := _reachable([1])
	var hot := _reachable([1, 2])
	if Vector2i(24, 26) not in cold or Vector2i(5, 25) in cold or Vector2i(29, 17) in cold:
		fail("bypass in the pump room")
	if Vector2i(31, 5) not in hot or Vector2i(43, 15) not in hot or Vector2i(46, 26) in hot:
		fail("missing switch or open extraction path")
	if _reachable([1, 2, 3, 4]).size() != station.rooms.size():
		fail("unreachable floor")

func _arrive(delta: float, index: int) -> void:
	var state := game.mission
	if index in [LOCK, MAIN_FIRST, EXIT_LOCK, AUXILIARY, MAIN]:
		var cmd := Command.new()
		cmd.look.x = (PI / 2.0 if index == EXIT_LOCK else 0.0) - game.player.yaw
		game.step(cmd, delta)
		var enabled := index in [AUXILIARY, MAIN]
		if state.hint != (state.Hint.SWITCH if enabled else state.Hint.LOCKED):
			fail("incorrect action hint at %d got %s" % [index, state.prompt])
			return
		if index == AUXILIARY:
			await snap("power")
		cmd.look = Vector2.ZERO
		cmd.interact = true
		game.step(cmd, delta)
		if enabled and (state.hint != state.Hint.NONE or not state.prompt.is_empty()):
			fail("completed switch still advertised")
	match index:
		4:
			if not game.player.shotgun:
				fail("missed scattergun")
		LOCK:
			if _open(2) or state.fuse or game.sight(game.player.eye(), Vector3(27.5, 0.61, 17.5)):
				fail("fuse lock opened early")
		16:
			if not _open(4) or not state.secret or game.station.get_node("Actors/CacheVest").visible:
				fail("secret supplies")
		21:
			if not state.fuse or state.goal() != game.station.get_node("AuxTerminal").position:
				fail("fuse did not mark the left switch")
		MAIN_FIRST:
			if state.online or state.auxiliary or not _open(2):
				fail("main before auxiliary")
		EXIT_LOCK:
			if _open(3) or game.sight(game.player.eye(), Vector3(40.5, 0.61, 23.5)):
				fail("exit opened early")
		AUXILIARY:
			if not state.auxiliary or state.online or state.goal() != state.terminal:
				fail("left switch")
		MAIN:
			if not state.online or state.goal() != state.pad:
				fail("main switch")
	if VIEWS.has(index):
		snap(VIEWS[index])

func _physics_process(delta: float) -> bool:
	if waiting or stopped:
		return false
	if phase < 3:
		phase += 1
		match phase:
			1:
				_setup()
				snap("entry")
			2:
				key(KEY_TAB)
				snap("layout")
			3:
				key(KEY_ESCAPE)
		return false
	if target == PATH.size():
		if game.mode != Game.Mode.WON or game.combat.kills != game.enemies or not _open(3) or not _open(1):
			fail("incomplete extraction")
			return false
		var result := "ticks=%d, hp=%d, kills=%d/%d, secret=1/1, hits=%d/%d" % [
			game.ticks, game.player.hp, game.combat.kills, game.enemies, game.combat.hits, game.combat.shots]
		key(KEY_R)
		var state := game.mission
		if game.chapter != chapter() or game.mode != Game.Mode.PLAY or game.combat.kills or game.player.shotgun \
				or state.fuse or state.secret or state.auxiliary or state.online or state.goal() != state.key_at:
			fail("retry retained foundry progress")
			return false
		for gate in game.station.gates:
			if gate.raised:
				fail("retry left a door open")
				return false
		print("PASS Foundry, ", result, ", clean retry")
		stopped = true
		quit()
		return false
	var p := game.player.position
	var goal: Vector2 = PATH[target]
	if Vector2(p.x, p.z).distance_to(goal) < 0.19 or game.mode == Game.Mode.WON:
		_arrive(delta, target)
		target += 1
		budget = 0
		return false
	budget += 1
	if budget > 570 or game.mode != Game.Mode.PLAY:
		fail("pilot blocked at %d, goal %s" % [target, goal])
		return false
	var cmd := pilot(goal)
	if target in [LOCK, MAIN_FIRST, EXIT_LOCK] or target >= 31 and target <= MAIN:
		cmd.interact = false
	game.step(cmd, delta)
	if game.ticks == 121:
		snap("casting")
	return false
