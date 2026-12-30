extends "res://tests/personal_ui.gd"
## Cosmetics have no game or network contract. The optional GPU run checks
## the actual first person render in a motionless scene, then restores stock.
const Finishes = Book.Finishes
const Hands = preload("res://logic/view_weapon.gd")
const Guns = Hands.Ballistics
var hands: Hands

func _saved_finishes() -> void:
	var path := "user://finish-test-%d-%d.json" % [OS.get_process_id(), Time.get_ticks_usec()]
	var local := Book.new()
	local.open(path)
	_check(Finishes.TITLES.size() == Finishes.COLORS.size(), "palette")
	_check(local.finish == 0 and not local.select_finish(-1) and not local.select_finish(6), "unsupported choice")
	_check(local.select_patch(1), "starting badge")
	for i in Finishes.TITLES.size():
		_check(local.select_finish(i), "choose")
		local.open(path)
		_check(local.finish == i and local.patch == 1, "round trip")
	local._path = path + "/unwritable"
	_check(not local.clear() and local.finish == 5, "failed wipe rollback")
	local.open(path)
	_check(local.clear(), "wipe")
	local.open(path)
	_check(not local.finish and not local.patch, "clear both cosmetics")
	for invalid: Variant in [-1,6,"1",.5,{}]:
		var raw := JSON.stringify({"version":1,"history":[], "finish":invalid})
		_put(path, raw)
		local.open(path)
		_check(not local.finish and not local.error.is_empty(), "bad finish")
		local.select_finish(4)
		_check(FileAccess.get_file_as_string(path) == raw, "protect invalid save")
	_check(DirAccess.remove_absolute(ProjectSettings.globalize_path(path)) == OK, "temporary journal")

func _controls() -> void:
	_key(KEY_F1)
	_key(KEY_9)
	_hit(panel.button("finishes"))
	_check(panel.tab == "finishes", "tab via pointer")
	for i in Finishes.TITLES.size():
		_hit(panel.button("finish_%d" % i))
		_check(book.finish == i and hands._finish == i, "wear by pointer")
	await _capture("colors")
	_key(KEY_1)
	_key(KEY_3)
	_check(panel.tab == "finishes", "tab by number")
	for i in panel._keys.find("finish_1")+1:
		_key(KEY_TAB)
	_key(KEY_ENTER)
	_check(book.finish == 1 and hands._finish == 1, "wear via keyboard")
	_hit(panel.button("clear_log"))
	await _capture("confirm")
	_hit(panel.button("erase_all"))
	_check(hands._finish == 0 and not book.finish, "reset immediately")
	_hit(panel.button("back"))
	run.navigate_back()
	_check(run.mode == Run.Mode.TITLE, "back to title")
	var state := _finished()
	_show_results(state)
	_key(KEY_C)
	var album := board.moments.collection
	_hit(album.button("finishes"))
	for bounds: Vector2 in SIZES:
		board.moments.place(bounds * .5, minf(1, minf(bounds.x / 480.0, bounds.y / 270.0)))
		_bounds(album, Rect2(Vector2.ZERO, bounds))
		_hit(album.button("finish_3"))
		_check(book.finish == 3 and hands._finish == 3, "choose from results")
	run.navigate_back()
	run.navigate_back()
	run.friends = false
	run.change_mode(Run.Mode.TITLE)

func _combat() -> void:
	run.reset()
	run.set_physics_process(false)
	var other := Hands.new()
	run.add_child(other)
	other.hide()
	var fresh := Book.new()
	fresh.open("")
	other.bind_collection(fresh)
	var player := run.runner
	for id in range(1, Guns.WEAPON_COUNT+1):
		player.equip_fixed(id)
		for team in [0,1]:
			run.local_team = team
			run._refresh_camera()
			var muzzle := hands.muzzle_position()
			var origin := player.shot_origin()
			var direction := player.shot_directions()
			var gear := player.gear()
			var extra := player.extra_gear()
			var reserve := player.credits
			var fabric: Variant = hands._fabric.get_shader_parameter("finish_color")
			var ignition: Variant = hands._fire.get_shader_parameter("finish_color")
			for i in Finishes.TITLES.size():
				book.select_finish(i)
				_check(hands._steel.get_shader_parameter("finish_color") == Finishes.tint(i), "shader tint")
				_check(hands._fabric.get_shader_parameter("finish_color") == fabric and hands._team == team, "gloves")
				_check(hands._fire.get_shader_parameter("finish_color") == ignition, "muzzle flash")
				_check(other._finish == 0 and other._steel != hands._steel, "no shared materials")
				_check(hands.muzzle_position() == muzzle and player.shot_origin() == origin, "muzzle position")
				_check(player.shot_directions() == direction, "aim and spread")
				_check(player.gear() == gear and player.extra_gear() == extra, "ammo and cooldowns")
				_check(player.credits == reserve and player.hp == 100, "combat stats")
	other.free()

func _image(label: String) -> Image:
	await process_frame
	await process_frame
	RenderingServer.force_draw(false)
	var frame := root.get_texture().get_image()
	_check(frame.save_png(photos.path_join(label + ".png")) == OK, "capture")
	return frame

func _compare(before: Image, after: Image, changed: bool) -> void:
	var count := 0
	var outside := 0
	for y in range(0, before.get_height(), 3):
		for x in range(0, before.get_width(), 3):
			if before.get_pixel(x,y) != after.get_pixel(x,y):
				count += 1
				if y < before.get_height() * .35:
					outside += 1
	_check(count > 80 if changed else count == 0, "pixel changes %d" % count)
	_check(not outside, "scene above the weapon")

func _render_finishes() -> void:
	if photos.is_empty():
		return
	run.runner.equip_fixed(1)
	run._refresh_camera()
	book.select_finish(0)
	var stock := await _image("stock")
	for i in range(1, Finishes.TITLES.size()):
		book.select_finish(i)
		_compare(stock,await _image("paint_%d" % i),true)
	book.select_finish(0)
	_compare(stock,await _image("restored"), false)
	run.runner.equip_fixed(Guns.PIKE)
	run.runner.aim_blend = 1.0
	run._refresh_camera()
	var scope := await _image("scope")
	book.select_finish(3)
	_compare(scope,await _image("scope_painted"),false)

func _run() -> void:
	_saved_finishes()
	await _start_ui()
	hands = run.hands
	await _controls()
	_combat()
	await _render_finishes()
	_finish_ui("personal finishes")
