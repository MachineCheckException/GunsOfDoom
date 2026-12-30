extends SceneTree
## Offline menu → actual weapon → pause → lobby camera → Dust.
## No socket or OS input. Run with and without --touch.
const Run = preload("res://logic/dust_run.gd")
const Sheet = preload("res://logic/range_panel.gd")
const Data = preload("res://logic/arena_range.gd")
const Cmd = preload("res://logic/controls.gd")
const DT := 1.0 / 70.0
const GEOMETRY := "res://art/range/geometry.res"
var game: Run = preload("res://scenes/dust_run.tscn").instantiate()
var failures := 0

func _check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL range game ", why)

func _key(code: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = true
	game._input(event)

func _tap(at: Vector2) -> void:
	for down: bool in [true, false]:
		var event: InputEvent = InputEventScreenTouch.new() if game.mobile else InputEventMouseButton.new()
		if not game.mobile:
			event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = down
		event.position = at
		game._input(event)

func _initialize() -> void:
	game.automated = true
	root.add_child(game)
	_test.call_deferred()

func _test() -> void:
	await process_frame
	await physics_frame
	var dust := game.get_node("DustII")
	var old := game.get_world_3d().environment
	var old_mask := game.runner.collision_mask
	var gym := game.range_session
	_check(not ResourceLoader.has_cached(GEOMETRY), "loaded at launch")
	_tap(game.front.button("play").get_center())
	_tap(game.front.button("range").get_center())
	await physics_frame
	_check(gym.active and game.mode == Run.Mode.PLAY and not dust.visible, "menu entry")
	_check(not game.online and not game.bot_match and game.avatars.is_empty(), "unexpected opponents")
	_check(game.hud._location(game.runner.position) == "Рубеж 01", "stale location")
	_check(game.runner.collision_mask == Data.MASK and game.runner.camera.current, "camera or mask")
	var floor_hit := game.trace(Vector3(0, 1, -8), Vector3(0, -1, -8))
	_check(not floor_hit.is_empty() and floor_hit.collider.collision_layer == Data.MASK, "wrong world")
	for i in 12:
		game.step(Cmd.new(), DT)
	var shot := Cmd.new()
	shot.shoot = true
	game.step(shot, DT)
	_check(game.runner.ammo() == 29 and game.combat.shots == 1, "not a real shot")
	_check(game.hit_time > 0 and game.hit_damage == 22 and game.hit_zone == 0, "missing feedback")
	_check(gym.drill.report.hits == 1 and gym.target.history.size() == 1, "lost mark")
	if game.mobile:
		_tap(game.touch.map.get_center())
	else:
		_key(KEY_TAB)
	_check(game.mode == Run.Mode.MAP and gym.panel.detailed and not gym.playing, "sheet")
	var when := gym.drill.elapsed
	game.step(shot, DT)
	_check(gym.drill.elapsed == when and game.runner.ammo() == 29, "unpaused")
	_tap(gym.panel._offset + gym.panel._scale * Sheet.distance_box(2).get_center())
	_check(gym.drill.metres == 5, "distance")
	_tap(gym.panel._offset + gym.panel._scale * Sheet.ARMORY.get_center())
	_check(game.mode == Run.Mode.ARMORY and not gym.panel.visible and game.armory.free_roam, "armory")
	game.select_weapon(Run.Ballistics.BLADE)
	game.step(game.take_command(), DT)
	_check(gym.playing and gym.drill.metres == 1 and game.runner.weapon == Run.Ballistics.BLADE, "weapon")
	_tap(gym.panel.toolbar.get_center())
	game.navigate_back()
	_check(gym.playing and game.mode == Run.Mode.PLAY, "system back")
	game.change_mode(Run.Mode.PAUSE)
	_key(KEY_R)
	_check(gym.playing and game.runner.position == Data.START and game.runner.weapon == Run.Ballistics.BLADE, "reset")
	game.change_mode(Run.Mode.PAUSE)
	_key(KEY_Q)
	await process_frame
	_check(not gym.active and game.mode == Run.Mode.TITLE and dust.visible, "title")
	_check(game.get_world_3d().environment == old and game.runner.collision_mask == old_mask, "restoration")
	_check(not ResourceLoader.has_cached(GEOMETRY), "geometry leak")
	_tap(game.front.button("play").get_center())
	_tap(game.front.button("roam").get_center())
	_check(game.runner.position == game.spawn.position and game.mode == Run.Mode.PLAY, "dust spawn")
	_check(not gym.active and not game.bot_match and not game.online and dust.visible, "leaked exercise")
	print("FAIL " if failures else "PASS ", "range game, touch=", game.mobile, ", errors=", failures)
	quit(1 if failures else 0)
