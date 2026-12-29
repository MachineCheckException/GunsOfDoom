extends SceneTree
## All five runs begin at the same marker. Waypoints are X/Y in source units.
## Steering goes through the player's physics controller, including each stair.
const Run = preload("res://logic/dust_run.gd")
const Command = preload("res://logic/controls.gd")
const EAST := [
	[-1160, -720], [-850, -720], [-450, -712], [-175, -712],
	[247, -715], [356, -575], [357, -200], [366, 165],
]
const TOP_MID := EAST + [[200, 280], [0, 393], [-400, 400]]
const TUNNELS := [
	[-1890, -700], [-1940, -485], [-1950, 90], [-1720, 421], [-1680, 717], [-1740, 1016],
]
const PATHS := {
	"long A": EAST + [
		[535, 210], [638, 317], [647, 496], [583, 558], [582, 884],
		[990, 954], [1248, 960], [1460, 1000], [1460, 1950], [1610, 2190],
		[1490, 2570], [1450, 2880], [1160, 2910], [1130, 2620], [1160, 2410],
	],
	"short A": TOP_MID + [
		[-210, 612], [-200, 1100], [-161, 1440], [-75, 1490], [309, 1530],
		[320, 1820], [369, 1980], [440, 2310], [427, 2570], [665, 2650],
		[998, 2624], [1140, 2580],
	],
	"mid doors": TOP_MID + [
		[-400, 885], [-420, 1340], [-340, 1500], [-338, 1590], [-388, 1630],
		[-433, 1670], [-414, 1800], [-410, 2040], [-400, 2155], [105, 2155], [380, 2200],
	],
	"upper B": TUNNELS + [
		[-1720, 1230], [-1971, 1251], [-1982, 1624], [-1984, 1950],
		[-1900, 2170], [-1550, 2240], [-1550, 2680],
	],
	"lower tunnel": TUNNELS + [
		[-1500, 1140], [-1270, 1100], [-1110, 1170], [-1092, 1378],
		[-1020, 1430], [-766, 1450], [-497, 1400],
	],
}
const HEIGHTS := {"long A": 2.4, "short A": 2.4, "mid doors": -3.2, "upper B": 0.0, "lower tunnel": -2.8}
var level: Run
var photos := ""
var failed := false

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var at := args.find("--photos")
	if at >= 0:
		if DisplayServer.get_name() == "headless" or at + 1 >= args.size():
			printerr("FAIL --photos requires graphics and a destination directory")
			quit(1)
			return
		photos = ProjectSettings.globalize_path(args[at + 1])
		DirAccess.make_dir_recursive_absolute(photos)
	level = load("res://scenes/dust_run.tscn").instantiate()
	level.automated = true
	root.add_child(level)
	_run.call_deferred()

func _check(ok: bool, message: String) -> void:
	if not ok:
		printerr("FAIL ", message, " at ", level.runner.position, " tick ", level.ticks)
		failed = true
		quit(1)

func _key(code: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = true
	level._input(event)

func _capture(id: String) -> void:
	if photos.is_empty():
		return
	await RenderingServer.frame_post_draw
	var frame := root.get_texture().get_image()
	_check(frame.save_png(photos.path_join("dust_" + id + ".png")) == OK, "capture " + id)

func _run() -> void:
	await physics_frame
	var p := level.runner
	_check(level.mode == Run.Mode.TITLE and level.combat.practice, "practice mode")
	_check(level.find_children("*", "CharacterBody3D").size() == 1, "unexpected other character")
	await _capture("ready")
	_key(KEY_ENTER)
	_key(KEY_3)
	await _capture("spawn")
	_key(KEY_TAB)
	level.step(Command.new(), 1.0 / 70.0)
	_check(level.mode == Run.Mode.MAP and level.ticks == 0, "map did not freeze the session")
	await _capture("map")
	_key(KEY_TAB)
	_key(KEY_ESCAPE)
	_check(level.mode == Run.Mode.PAUSE, "pause")
	await _capture("pause")
	_key(KEY_ESCAPE)
	for i in 145:
		await physics_frame
		var cmd := Command.new()
		cmd.jump = i == 3
		cmd.crouch = i >= 58 and i < 80
		cmd.shoot = i == 2 or i == 39
		if i == 17:
			cmd.switch_to = 2
		level.step(cmd, 1.0 / 70.0)
		if i == 2:
			_check(p.is_on_floor() and p.light.visible and p.ammo() == 29, "spawn and rifle fire")
		if i == 23:
			_check(p.position.y > level.spawn.position.y + 0.9 and not p.is_on_floor(), "jump")
		if i == 39:
			_check(p.weapon == 2 and p.ammo() == 29 and level.combat.shots == 2, "shotgun")
			await _capture("fire")
		if i == 76:
			_check(p.is_on_floor() and p.crouched and p.camera.position.y < 1.0, "crouch after landing")
		if i == 106:
			_check(not p.crouched and p.camera.position.y > 1.5, "standing up")
			await _capture("scatter")
	# Run directly into the south wall. The cylinder must stop in front of it.
	for i in 135:
		await physics_frame
		var cmd := Command.new()
		cmd.look.x = PI * 0.5 - p.yaw
		cmd.move.x = 1.0
		cmd.sprint = true
		level.step(cmd, 1.0 / 70.0)
	_check(p.position.z > 24.9 and p.position.z < 25.4, "south wall collision")
	_key(KEY_R)
	_check(level._pending.reload and level.combat.shots == 2, "reload key in free roam")
	_key(KEY_ESCAPE)
	_key(KEY_R)
	_check(p.position == level.spawn.position and level.combat.shots == 0, "respawn")
	print("PASS: Dust II solo spawn, map, pause, weapons, jump, crouch, wall and respawn")
	for route: String in PATHS:
		level.reset()
		for point: Array in PATHS[route]:
			var destination := Vector2(point[0], -point[1]) * 0.025
			await _walk(destination, route)
			if failed:
				return
		_check(absf(p.position.y - HEIGHTS[route]) < 0.05 and p.is_on_floor(), "floor on " + route)
		print("PASS: Dust II ", route, " in ", level.ticks, " ticks")
		if not photos.is_empty() and route in ["long A", "upper B"]:
			for frame in 20:
				await physics_frame
				var cmd := Command.new()
				var yaw := 2.62 if route == "long A" else 0.42
				cmd.look.x = wrapf(yaw - p.yaw, -PI, PI)
				level.step(cmd, 1.0 / 70.0)
			await _capture("a" if route == "long A" else "b")
	quit(1 if failed else 0)

func _walk(target: Vector2, route: String) -> void:
	var p := level.runner
	for i in 450:
		await physics_frame
		var offset := target - Vector2(p.position.x, p.position.z)
		if offset.length() < 0.205:
			return
		var cmd := Command.new()
		cmd.look.x = clampf(wrapf(offset.angle() - p.yaw, -PI, PI), -0.18, 0.18)
		var heading := Vector2.from_angle(p.yaw + cmd.look.x)
		cmd.move = Vector2(heading.dot(offset), heading.cross(offset)).limit_length(0.65) / 0.65
		cmd.sprint = true
		level.step(cmd, 1.0 / 70.0)
		if level.ticks == 0:
			break
	_check(false, "stuck on %s approaching %s" % [route, target])
