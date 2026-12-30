extends SceneTree
## A pilot plays one uninterrupted round through the regular input path.
## No relocation, inventory injection, invincibility, damage changes or enemy overrides.
const Game = preload("res://logic/game.gd")
const Command = preload("res://logic/controls.gd")
const Actor = preload("res://logic/actor.gd")
const ROUTE := [
	Vector2(10, 17.5), Vector2(15.5, 17.5), Vector2(15.5, 12.15),
	Vector2(15.5, 8), Vector2(17.25, 5.25), Vector2(15.5, 8.5),
	Vector2(15.5, 17.5), Vector2(15.75, 23.5), Vector2(16, 28),
	Vector2(15.75, 17.5), Vector2(22.8, 17.5), Vector2(26.5, 17.5),
	Vector2(33.2, 17.5), Vector2(33.2, 16.3), Vector2(35.6, 16.3),
	Vector2(37.5, 17.5), Vector2(43.2, 17.5),
]
const PHOTOS := {0:"yard", 3:"service", 4:"fuse", 8:"vault", 11:"gate", 12:"reactor", 16:"victory"}
var game: Game
var phase := -1
var target := 0
var budget := 0
var photos := ""
var waiting := false
var stopped := false

func chapter() -> int:
	return 0

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if "--photos" in args:
		if DisplayServer.get_name() == "headless" or args.find("--photos") + 1 >= args.size():
			printerr("FAIL --photos needs a directory and a graphical display")
			stopped = true
			quit(1)
			return
		photos = args[args.find("--photos") + 1]
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(photos))
	game = load("res://scenes/main.tscn").instantiate()
	game.automated = true
	game.chapter = chapter()
	root.add_child(game)

func snap(key: String) -> void:
	if photos.is_empty():
		return
	waiting = true
	if game.mobile:
		game.touch.queue_redraw()
	await process_frame
	await process_frame
	RenderingServer.force_draw(false)
	var picture := root.get_texture().get_image()
	if game.mobile:
		if picture.get_width() < 480 or picture.get_height() < 270:
			fail("undersized mobile viewport")
	elif picture.get_size() != Vector2i(480, 270):
		fail("wrong viewport size")
	elif key in ["start", "indexed"]:
		var colors := {}
		for y in picture.get_height():
			for x in picture.get_width():
				colors[picture.get_pixel(x, y).to_rgba32()] = true
		if colors.size() < 24 or (key == "indexed") != (colors.size() <= 256):
			fail("unexpected palette in %s, %d colors" % [key, colors.size()])
		if key == "start" and picture.get_pixel(10, 225).to_html(false) != "58f3e5":
			fail("HUD did not render")
		print("PASS: ", key, " viewport 480x270, colors=", colors.size())
	if picture.save_png(photos.path_join(key + ".png")) != OK:
		fail("Could not save " + key)
	waiting = false

func fail(reason: String) -> void:
	printerr("FAIL ", reason, " tick ", game.ticks, " at ", game.player.position,
		" HP ", game.player.hp, " kills ", game.combat.kills, " next ", ROUTE[mini(target, ROUTE.size()-1)])
	stopped = true
	quit(1)

func key(code: int) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = true
	game._input(event)

func _physics_process(delta: float) -> bool:
	if waiting or stopped:
		return false
	if phase < 8:
		phase += 1
		match phase:
			0:
				if game.mode != Game.Mode.PLAY or game.enemies != 11 or game.station.gates.size() != 4 or game.hud.get_script() == null:
					fail("scene setup")
			1:
				if game.mode != Game.Mode.PLAY or game.player.hp != 100:
					fail("deploy")
				if not game.sight(game.player.eye(), Vector3(13.0, 0.61, 17.5)):
					fail("landing sight line")
				if game.sight(Vector3(24, 0.61, 17.5), Vector3(27, 0.61, 17.5)):
					fail("closed gate leaks")
				snap("start")
			2:
				key(KEY_TAB)
				game.step(Command.new(), delta)
				if game.mode != Game.Mode.MAP or game.ticks != 0:
					fail("map did not freeze simulation")
				snap("map")
			3:
				key(KEY_ESCAPE)
				key(KEY_ESCAPE)
				game.step(Command.new(), delta)
				if game.mode != Game.Mode.PAUSE or game.ticks != 0:
					fail("pause")
				snap("pause")
			4:
				key(KEY_ESCAPE)
				key(KEY_P)
				if not game.palette.visible:
					fail("palette")
				snap("indexed")
			5:
				key(KEY_P)
			6, 7, 8:
				pass
		return false
	if target == ROUTE.size():
		if game.mode != Game.Mode.WON or game.combat.kills != game.enemies or not game.mission.secret:
			fail("incomplete extraction")
			return false
		print("PASS: extracted, ticks=", game.ticks, ", hp=", game.player.hp,
			", kills=", game.combat.kills, "/", game.enemies, ", secret=1/1, hits=", game.combat.hits, "/", game.combat.shots)
		key(KEY_ENTER)
		if game.chapter != (1 if Game.CHAPTERS.size() > 1 else 0) or game.mode != Game.Mode.PLAY or game.player.shotgun or game.mission.online or game.combat.kills or game.mission.fuse:
			fail("new chapter retained state")
		else:
			stopped = true
			quit()
		return false
	var p := game.player.position
	var goal: Vector2 = ROUTE[target]
	var distance := Vector2(p.x, p.z).distance_to(goal)
	if distance < 0.20 or game.mode == Game.Mode.WON:
		if target == 4 and not game.mission.fuse:
			fail("missed fuse")
		elif target == 8 and (not game.mission.secret or game.player.armor <= 0):
			fail("vault not reached")
		elif target == 10 and not game.player.shotgun:
			fail("missed scattergun")
		elif target == 12 and not game.mission.online:
			var cmd := Command.new()
			cmd.interact = true
			cmd.look.x = -game.player.yaw
			game.step(cmd, delta)
			if not game.mission.online:
				fail("relay did not start")
			return false
		if PHOTOS.has(target):
			snap(PHOTOS[target])
		print("Waypoint ", target, " ", p, " tick ", game.ticks, " kills ", game.combat.kills, " hp ", game.player.hp)
		target += 1
		budget = 0
		return false
	budget += 1
	if budget > 520 or game.mode != Game.Mode.PLAY:
		fail("route blocked or pilot dead")
		return false
	game.step(pilot(goal), delta)
	if game.ticks == 70:
		snap("combat")
	if game.ticks == 135:
		snap("spillway")
	return false

func pilot(to: Vector2) -> Command:
	var cmd := Command.new()
	var player := game.player
	var here := Vector2(player.position.x, player.position.z)
	var nearest := 14.0
	var enemy: Actor
	for actor in game.actors:
		if not actor.enemy or actor.hp <= 0:
			continue
		var d := here.distance_to(Vector2(actor.position.x, actor.position.z))
		if d < nearest and game.sight(player.eye(), actor.center()):
			nearest = d
			enemy = actor
	var offset := to - here
	var aim := offset.angle()
	if enemy:
		aim = (Vector2(enemy.position.x, enemy.position.z) - here).angle()
	cmd.look.x = clampf(wrapf(aim - player.yaw, -PI, PI), -0.18, 0.18)
	var face := Vector2.from_angle(player.yaw + cmd.look.x)
	if not enemy or nearest >= 3.0:
		var travel := (offset * 2.0).limit_length()
		cmd.move = Vector2(face.dot(travel), face.cross(travel))
	cmd.shoot = enemy != null and absf(wrapf(aim - player.yaw - cmd.look.x, -PI, PI)) < 0.018
	cmd.interact = true
	return cmd
