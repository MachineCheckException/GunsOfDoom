extends RefCounted
## Simulate focus loss and replacement of the local stream. The outage
## clock is controlled. No OS window operations, Wi-Fi changes or sockets.
const Fixture = preload("res://tests/arena_party_fixture.gd")
const Run = Fixture.Run
const Wire = Fixture.Wire
var fixture := Fixture.new()
var game: Run
var records := []
var row := 0
var tree: SceneTree
var tier := ""

func _finger(index: int, at: Vector2, down := true) -> void:
	var touch := InputEventScreenTouch.new()
	touch.index = index
	touch.position = at
	touch.pressed = down
	game._input(touch)

func _move() -> void:
	var home: Vector2 = game.touch.stick_home
	_finger(1, home)
	var drag := InputEventScreenDrag.new()
	drag.index = 1
	drag.position = home + Vector2.UP * 28
	game._input(drag)

func _command() -> Run.Command:
	var cmd := Run.Command.new()
	game.touch.sample(cmd)
	return cmd

func _released() -> void:
	var cmd := _command()
	fixture.check(not cmd.shoot and not cmd.aim and cmd.move == Vector2.ZERO and cmd.look == Vector2.ZERO,
			"held controls")
	fixture.check(not game.armory.visible and not game._awaiting_weapon, "stale store")

func _control() -> int:
	var start := game.runner.position
	_move()
	var frames := 0
	for i in 5:
		var cmd := _command()
		fixture.check(cmd.move.x > .2 and not cmd.shoot, "return command")
		game.step(cmd, Fixture.DT)
		frames += 1
		if game.runner.position.distance_to(start) > .001:
			break
	var delta := game.runner.position - start
	fixture.check(Vector2(delta.x, delta.z).length() > .001 and frames <= 3, "no control")
	_finger(1, game.touch.stick_home, false)
	return frames

func _cycle(seconds: int, shopping: bool) -> void:
	var room := fixture.room
	var guest := fixture.guest
	var fighter := room.fighters[guest]
	var body := fighter.body
	var original_slot := game.local_slot
	var original_life := game.life
	var saved := body.gear()
	if shopping:
		game.open_armory()
		fixture.check(game.armory.visible, "store did not open")
	else:
		_move()
		_finger(2, game.touch.fire)
		_finger(3, game.touch.aim_button)
		var cmd := _command()
		fixture.check(cmd.aim and cmd.shoot and cmd.move.x > .2, "three touches")
	# Automated scenes ignore native notifications. Invoke their production
	# handler directly, leaving the host's actual application focus untouched.
	game._focus_lost()
	fixture.check(game.mode == Run.Mode.PAUSE, "not paused")
	game.navigate_back()
	fixture.check(game.mode == Run.Mode.PLAY, "not playing")
	_released()
	var focus_ticks := _control()
	_finger(2, game.touch.fire)
	var now := 20000 * row + 100
	var reserved := room.suspend(guest, now)
	fixture.check(reserved < 0 and room.reservations.size() == 1, "reservation")
	game.arena.leave(false)
	game._clear_round()
	game.reset(Run.Mode.FRIENDS)
	await tree.process_frame
	await tree.process_frame
	fixture.check(not game.online and game.avatars.is_empty() and game._steps.is_empty(), "stale proxies")
	room.tick += roundi(seconds * Wire.HZ)
	fixture.guest += 10
	fixture.check(room.reclaim(reserved, fixture.guest, now + seconds * 1000), "seat")
	fixture.attach()
	fixture.publish()
	fixture.snapshot()
	fixture.snapshot()
	fixture.check(game.online and game.mode == Run.Mode.PLAY and game.life == original_life
			and game.local_slot == original_slot, "wrong life")
	fixture.check(room.fighters.size() == 2 and room.fighters[fixture.guest] == fighter
			and room.reservations.is_empty(), "duplicate seat")
	fixture.check(game.peers.size() == 2 and game.avatars.size() == 1 and game._steps.size() == 1, "duplicate proxy")
	fixture.check(game.runner.hp == body.hp and game.runner.gear() == saved and game.runner.credits == body.credits
			and game.runner.weapon == body.weapon and game.runner.ammo() == 9, "lost kit")
	_released()
	var control_ticks := _control()
	var record := {"tier":tier, "gap_s":seconds, "store":shopping, "focus_ticks":focus_ticks,
		"control_ticks":control_ticks, "control_ms_simulated":control_ticks*1000.0/Wire.HZ,
		"avatars":game.avatars.size(), "roster":room.fighters.size(), "ammo":game.runner.ammo(),
		"hp":game.runner.hp, "life_preserved":game.life == original_life, "errors":fixture.failures}
	records.append(record)
	print("AVD_PROBE RETURN ", JSON.stringify(record))
	row += 1

func run(parent: Node, level: int, profile: String) -> Dictionary:
	tree = parent.get_tree()
	tier = profile
	fixture.setup(parent, level)
	game = fixture.game
	await tree.physics_frame
	fixture.start()
	var fighter := fixture.room.fighters[fixture.guest]
	fixture.check(fixture.room.buy(fighter, Wire.buy(fighter.life, 1)), "purchase")
	fighter.body.select(1, null)
	fighter.body.magazines[0] = 9
	fighter.body.hp = 63
	fixture.room.tick += 1
	fixture.snapshot()
	for seconds in [1, 3, 12]:
		for shopping in [false, true]:
			await _cycle(seconds, shopping)
	fixture.dispose()
	return {"runs":records, "errors":fixture.failures, "packets":fixture.packets}
