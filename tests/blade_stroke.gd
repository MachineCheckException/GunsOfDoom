extends SceneTree
## Sample every physics tick. Optional contact sheets use the real renderer.
const Hands = preload("res://logic/view_weapon.gd")
const Runner = preload("res://logic/runner.gd")
const Rival = preload("res://logic/rival.gd")
const Blade = Hands.Blade
const ID := Hands.Motion.BLADE
const SHOTS := [0, 4, 7, 10, 12, 15, 18, 22, 27, 35]
var player: Runner
var hands: Hands
var failed := false
var shots := ""
var sheet: Image
var checks := 0

func _initialize() -> void:
	_drive.call_deferred()

func check(ok: bool, subject: String) -> void:
	checks += 1
	if not ok:
		if not failed:
			printerr("FAIL blade ", subject)
		failed = true

func capture(name: String, frame: int) -> void:
	if shots.is_empty() or not SHOTS.has(frame):
		return
	await process_frame
	await process_frame
	RenderingServer.force_draw(false)
	var picture := root.get_texture().get_image()
	if frame in [0, 10, 15]:
		check(picture.save_png(shots.path_join("%s-%02d.png" % [name, frame])) == OK, "store still")
	picture.convert(Image.FORMAT_RGBA8)
	picture.resize(288, 162, Image.INTERPOLATE_LANCZOS)
	if frame == 0:
		sheet = Image.create(1440, 324, false, Image.FORMAT_RGBA8)
	var i := SHOTS.find(frame)
	sheet.blit_rect(picture, Rect2i(0, 0, 288, 162), Vector2i(i % 5 * 288, int(i / 5.0) * 162))
	if i == SHOTS.size() - 1:
		check(sheet.save_png(shots.path_join(name + ".png")) == OK, "store sheet")

func _view() -> void:
	var body := load("res://scenes/player.tscn").instantiate() as Node3D
	body.set_script(Runner)
	root.add_child(body)
	player = body
	player.reset_inventory(true)
	player.reset(Vector3.ZERO)
	player.camera.current = true
	hands = Hands.new()
	player.camera.add_child(hands)
	player.weapon = ID
	player.swap = 0.0
	player.muzzle = 0.0
	hands.pose(player, 0.0, 0, 1)
	var rest := hands.transform
	var home := rest * Blade.TIP
	var elbow_rest := rest * hands._sleeve.transform * Blade.ELBOW
	var interval := 39.0 / 70.0
	for combo in 4:
		var last := home
		var deviation := 0.0
		var arc := 0.0
		var wrist_arc := 0.0
		var bend := 0.0
		var sample_tip := Vector3.ZERO
		for i in 39:
			var time := 0.2 + combo * interval + i / 70.0
			player.muzzle = maxf(0.0, 1.0 - i * 0.25)
			hands.pose(player, time, 0, 1)
			check(hands._cut.style == combo % 3, "one arc per edge")
			var sleeve := hands.transform * hands._sleeve.transform
			var wrist := hands.transform * Blade.WRIST
			var elbow := sleeve * Blade.ELBOW
			var tip := hands.transform * Blade.TIP
			check(wrist.distance_to(sleeve * Blade.WRIST) < 0.0001, "wrist seam")
			check(absf(wrist.distance_to(elbow) - Blade.WRIST.distance_to(Blade.ELBOW)) < 0.0001, "forearm length")
			check(absf(elbow.distance_to(Blade.SHOULDER) - Blade.ARM_LENGTH) < 0.001, "upper length")
			check(tip.z < -0.15 and wrist.z < -0.1, "camera clipping")
			check(not hands._bursts[0].visible and not hands._bolt and hands._sleeve.visible, "blade equipped")
			arc = maxf(arc, home.distance_to(tip))
			wrist_arc = maxf(wrist_arc, wrist.distance_to(rest * Blade.WRIST))
			deviation = maxf(deviation, last.distance_to(tip))
			bend = maxf(bend, (elbow - elbow_rest).distance_to(wrist - rest * Blade.WRIST))
			last = tip
			if i == 11:
				sample_tip = tip
			if combo < 3:
				await capture("knife-%d" % combo, i)
		print("Combo ", combo, " tip ", sample_tip, " max step ", snappedf(deviation, .001), " travel ", arc, " wrist ", wrist_arc, " bend ", bend)
		check(arc > 0.23 and wrist_arc > 0.17 and bend > 0.08, "articulated swing")
		check(deviation < 0.25, "smooth canvas trajectory")
		check(last.distance_to(home) < 0.008, "ready before next contact")
	player.muzzle = 1.0
	hands.pose(player, 4.0, 0)
	check(hands._cut.style == Blade.CUT, "idle restarts phrase")
	player.muzzle = 0.0
	player.weapon = 1
	hands.pose(player, 4.1, 0)
	check(not hands._sleeve.visible and hands._cut.style == -1 and hands._trigger.mesh == hands._grip_mesh, "rifle hands restored")

func _drive() -> void:
	var args := OS.get_cmdline_user_args()
	if "--photos" in args:
		shots = args[args.find("--photos") + 1]
		DirAccess.make_dir_recursive_absolute(shots)
	RenderingServer.set_default_clear_color(Color("6b7581"))
	await _view()
	if not failed:
		print("PASS articulated knife ", checks, " checks")
	quit(int(failed))
