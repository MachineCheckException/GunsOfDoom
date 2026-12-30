extends SceneTree
## Regression checks for failure paths and controls that a successful run won't exercise.
const Game = preload("res://logic/game.gd")
const Command = preload("res://logic/controls.gd")
const Actor = preload("res://logic/actor.gd")
var game: Game
var phase := 0
var count := 0
var finished := false
var watched_bolt := false
var ever_hurt := false
var bypass := [Vector2(9.5, 17.5), Vector2(9.5, 6.5), Vector2(12.5, 6.5), Vector2(12.5, 7.65), Vector2(14.5, 7.65), Vector2(17.25, 5.25)]
var target := 0

func _initialize() -> void:
	game = load("res://scenes/main.tscn").instantiate()
	game.automated = true
	root.add_child(game)

func check(ok: bool, subject: String) -> void:
	if not ok:
		printerr("FAIL at ", phase, " tick ", count, ": ", subject, " / position ", game.player.position,
			" / health ", game.player.hp, " / mode ", game.mode)
		finished = true
		quit(1)

func next() -> void:
	phase += 1
	count = 0

func press(key: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = key
	event.pressed = true
	game._input(event)

func _physics_process(delta: float) -> bool:
	if finished:
		return false
	count += 1
	var player := game.player
	var cmd := Command.new()
	match phase:
		0:
			check(game.sound.clips.size() == game.sound.VOICES.size() and game.sound.STEPS.size() == 8 and game.sound.GUNS.size() == 6, "effects bank")
			for key in ["pulse", "burst", "blast", "hit", "hurt", "bolt", "item", "hatch", "switch", "splash", "empty", "charge", "head", "release", "insert", "rack", "latch"]:
				check(game.sound.clips.has(key), "missing effect " + key)
			for shot: AudioStreamWAV in game.sound.GUNS:
				check(shot.get_length() > 0.06, "gunfire sample")
			for key in game.sound.clips:
				var clip: AudioStreamWAV = game.sound.clips[key]
				check(clip.get_length() > 0.06 and clip.data.decode_s16(240) != 0, "PCM " + key)
			check(game.station.rooms.size() > 500, "empty station")
			for actor in game.actors:
				check(game.station.room_at(actor.position) != null, "object in wall " + actor.name)
				check(absf(game.station.ground(actor.position) - actor.position.y) < 0.001, "floating " + actor.name)
			check(game.mode == Game.Mode.PLAY, "campaign deploy")
			press(KEY_M)
			check(not game.sound.muted, "unmute")
			press(KEY_2)
			game._physics_process(delta)
			check(player.weapon == 1, "selected unavailable weapon")
			press(KEY_CTRL)
			game._physics_process(delta)
			check(player.cells == 63 and game.combat.shots == 1, "tap fire")
			check(game.sound.get_child_count() > 0, "sound voice")
			press(KEY_M)
			var mouse := InputEventMouseMotion.new()
			mouse.screen_relative = Vector2(20, -14)
			game._input(mouse)
			game._physics_process(delta)
			check(player.yaw > 0.045 and player.pitch > 0.02, "mouse motion")
			press(KEY_ESCAPE)
			check(game.mode == Game.Mode.PAUSE, "campaign pause")
			press(KEY_R)
			check(player.cells == 64 and game.combat.shots == 0, "fresh deploy")
			next()
		1:
			# Stand still in the landing corridor. This exercises the AI without auto-aim.
			game.step(cmd, delta)
			watched_bolt = watched_bolt or not game.combat.bolts.is_empty()
			ever_hurt = ever_hurt or player.hurt > 0.0
			check(count < 2300, "sentries unable to hit the player")
			if game.mode == Game.Mode.DEAD:
				check(watched_bolt and ever_hurt and player.hp == 0, "death without projectile damage")
				print("PASS: sentries, ranged damage, death after ", count, " ticks")
				press(KEY_R)
				check(game.mode == Game.Mode.PLAY and player.hp == 100 and game.combat.bolts.is_empty(), "death retry")
				next()
		2:
			cmd.move.x = 1.0
			cmd.sprint = true
			cmd.interact = true
			game.step(cmd, delta)
			check(game.mode == Game.Mode.PLAY, "locked gate approach")
			if count == 330:
				check(player.position.x < 24.81 and player.position.x > 24.7, "east gate collision")
				check(not game.mission.fuse and game.mission.hint == game.mission.Hint.LOCKED \
						and game.mission.prompt.contains("ПРЕДОХРАНИТЕЛЬ"), "east gate needs fuse")
				check(player.shotgun and player.weapon == 2, "auto equip")
				press(KEY_Q)
				game._physics_process(delta)
				check(player.weapon == 1, "cycle")
				var wheel := InputEventMouseButton.new()
				wheel.pressed = true
				wheel.button_index = MOUSE_BUTTON_WHEEL_UP
				game._input(wheel)
				game._physics_process(delta)
				check(player.weapon == 2, "wheel")
				print("PASS: locked east gate, scatter pickup and weapon switching")
				press(KEY_ESCAPE)
				press(KEY_R)
				next()
		3:
			# Reach the fuse via the west maintenance duct, with the service door closed.
			var goal: Vector2 = bypass[target]
			var offset := goal - Vector2(player.position.x, player.position.z)
			if offset.length() < 0.19:
				target += 1
				if target == bypass.size():
					check(game.mission.fuse and not game.station.gates[0].raised, "bypass failed")
					print("PASS: maintenance duct bypass and fuse collection")
					game.reset()
					next()
				return false
			cmd.move = (offset * 2.0).limit_length()
			cmd.sprint = true
			cmd.shoot = true
			game.step(cmd, delta)
			check(count < 800 and player.hp > 0, "maintenance duct blocked")
		4:
			# Direct damage tests isolate range falloff and the armor cap.
			var barrel: Actor = game.station.get_node("Actors/Barrel")
			var foe: Actor = game.station.get_node("Actors/Drone")
			var near_barrel: Actor = game.station.get_node("Actors/Barrel2")
			foe.position = barrel.position + Vector3(0, 0, -0.75)
			near_barrel.position = barrel.position + Vector3(-1, 0, 0)
			player.position = barrel.position + Vector3(-1.65, 0, 0)
			player.armor = 60
			game.combat.hit(barrel, 22)
			check(foe.hp == 0 and game.combat.kills == 2, "barrel splash / kill count")
			check(near_barrel.hp == 0, "chain reaction")
			check(player.hp < 100 and player.armor < 60, "blast protection")
			print("PASS: barrel chain reaction, blast damage, armor")
			game.reset()
			next()
		5:
			player.cells = 0
			cmd.shoot = true
			game.step(cmd, delta)
			check(game.note.begins_with("ПАТРОНЫ КОНЧИЛИСЬ") and game.combat.shots == 0, "empty gun")
			press(KEY_ESCAPE)
			press(KEY_R)
			check(player.cells == 64 and player.armor == 0 and not player.shotgun, "inventory reset")
			var dropped: Actor = game.station.get_node("Actors/Cells")
			player.position = dropped.position
			player.cells = 142
			game.step(Command.new(), delta)
			check(player.cells == 150 and not dropped.visible, "pickup cap")
			var medical: Actor = game.station.get_node("Actors/Medkit")
			player.position = medical.position
			game.step(Command.new(), delta)
			check(medical.visible, "full-health medkit consumed")
			game.hurt(10, player.position + Vector3.RIGHT)
			game.step(Command.new(), delta)
			check(player.hp == 100 and not medical.visible, "medkit")
			if not finished:
				print("PASS: controls, pause/retry, PCM generation, inventory and pickups")
				quit()
				finished = true
	return false
