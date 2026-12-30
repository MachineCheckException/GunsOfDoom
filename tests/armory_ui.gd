extends SceneTree
## Exercise touch and mouse/keyboard via Godot events without a socket or OS input.
const Run = preload("res://logic/dust_run.gd")
const Pad = preload("res://logic/touch_panel.gd")
const Zones = preload("res://logic/hit_zones.gd")
const Armory = preload("res://logic/armory_panel.gd")
const Ballistics = preload("res://logic/ballistics.gd")
const Wire = preload("res://logic/net_wire.gd")
const SIZES := [Vector2(480, 270), Vector2(585, 270), Vector2(600, 270), Vector2(480, 360)]
var mobile := false
var failures := 0
var choices: Array[int] = []
var canceled := 0
var draws := Vector2i.ZERO
var shop_draws := 0
var photos := ""

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	mobile = "--touch" in args
	if "--photos" in args:
		photos = ProjectSettings.globalize_path(args[args.find("--photos") + 1])
		DirAccess.make_dir_recursive_absolute(photos)
	_run.call_deferred()

func _capture(label: String) -> void:
	if photos.is_empty():
		return
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	var frame := root.get_texture().get_image()
	_check(frame.save_png(photos.path_join("rivet_" + label + ".png")) == OK, "screenshot")

func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL armory UI: ", message)

func _key(action: Callable, key: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = key
	event.pressed = true
	action.call(event)

func _press(action: Callable, pos: Vector2, down: bool, id := 0) -> void:
	var event: InputEvent = InputEventScreenTouch.new() if mobile else InputEventMouseButton.new()
	if mobile:
		event.index = id
	else:
		event.button_index = MOUSE_BUTTON_LEFT
	event.position = pos
	event.pressed = down
	action.call(event)

func _tap(action: Callable, pos: Vector2) -> void:
	_press(action, pos, true)
	_press(action, pos, false)

func _layout(frame: Rect2, buttons: Array[Rect2]) -> void:
	for i in buttons.size():
		var box := buttons[i]
		_check(frame.encloses(box), "button outside frame %s" % box)
		_check(box.size.x >= 32 and box.size.y >= 32, "small touch target")
		for j in i:
			_check(not box.intersects(buttons[j]), "overlapping buttons %d and %d" % [i, j])

func _panel() -> void:
	var viewport := Control.new()
	root.add_child(viewport)
	var panel := Armory.new()
	viewport.add_child(panel)
	panel.selected.connect(func(which): choices.append(which))
	panel.canceled.connect(func(): canceled += 1)
	var viewports := [Vector2(420, 240)] + SIZES
	_check(panel.PROFILES.size() >= Ballistics.WEAPON_COUNT and panel.PROFILES[5] != panel.PROFILES[0],
			"distinct machine gun thumbnail")
	for size: Vector2 in viewports:
		viewport.size = size
		_check(panel.size == size, "panel did not follow viewport")
		var center := (size * 0.5).round()
		var frame := Rect2(-center, size)
		var bounds := Rect2(panel.card.position * panel._scale, panel.card.size * panel._scale)
		_check(frame.encloses(bounds), "armory clipped")
		var buttons: Array[Rect2] = [Rect2(panel.back.position * panel._scale, panel.back.size * panel._scale)]
		for which: int in [1, 2, 3, 4, 5, 6, Ballistics.LIGHT_SHIELD, Ballistics.HEAVY_SHIELD]:
			var box := panel.weapon_button(which)
			var button := Rect2(box.position * panel._scale, box.size * panel._scale)
			buttons.append(button)
			for corner in [button.position + Vector2.ONE, button.end - Vector2.ONE]:
				_check(panel._target(center + corner) == which, "scaled card edge")
		_layout(bounds, buttons)
		_tap(panel.handle, center + buttons[0].get_center())
		for which in range(1, Armory.PER_PAGE + 1):
			_tap(panel.handle, center + buttons[which].get_center())
		_check(choices == [Ballistics.PISTOL], "starter or unaffordable gun on %s" % size)
		choices.clear()
		panel.credits = Ballistics.price(Ballistics.RIVET)
		_tap(panel.handle, center + buttons[Ballistics.RIVET].get_center())
		_check(choices == [Ballistics.RIVET], "RIVET selection on %s" % size)
		choices.clear()
		panel.credits = 0
	_check(canceled == viewports.size(), "close button")
	var origin := (panel.size * 0.5).round()
	var viper := origin + panel.weapon_button(3).get_center()
	var pike := origin + panel.weapon_button(4).get_center()
	panel.credits = Ballistics.price(3) - 1
	_tap(panel.handle, viper)
	_key(panel.handle, KEY_4)
	_press(panel.handle, viper, true)
	panel.credits += 1
	_press(panel.handle, viper, false)
	_check(choices.is_empty(), "spent points on a blocked card")
	_press(panel.handle, viper, true)
	_press(panel.handle, pike, false)
	if mobile:
		_press(panel.handle, viper, true, 1)
		_tap(panel.handle, origin + panel.weapon_button(Ballistics.PISTOL).get_center())
		var drag := InputEventScreenDrag.new()
		drag.index = 1
		drag.position = pike
		panel.handle(drag)
		_press(panel.handle, viper, false, 1)
		_press(panel.handle, viper, true)
		var cancel := InputEventScreenTouch.new()
		cancel.canceled = true
		cancel.position = viper
		panel.handle(cancel)
		_press(panel.handle, viper, false)
	else:
		_press(panel.handle, viper, true)
		var move := InputEventMouseMotion.new()
		move.position = pike
		panel.handle(move)
		_press(panel.handle, viper, false)
		_press(panel.handle, viper, true)
		var cancel := InputEventMouseButton.new()
		cancel.canceled = true
		cancel.button_index = MOUSE_BUTTON_LEFT
		cancel.position = viper
		panel.handle(cancel)
		_press(panel.handle, viper, false)
	_check(choices.is_empty(), "swipe or canceled pointer purchased a weapon")
	_tap(panel.handle, viper)
	_check(choices == [3] and panel.credits == Ballistics.price(3)
		and panel.owned_mask == Ballistics.STARTER_MASK, "local purchase changed the inventory")
	panel.owned_mask |= 1 << 2
	panel.credits = 0
	_key(panel.handle, KEY_3)
	panel.current_weapon = 3
	panel.credits = Ballistics.price(4)
	_key(panel.handle, KEY_RIGHT)
	_key(panel.handle, KEY_ENTER)
	_check(choices == [3, 3, 4], "owned selection and keyboard routing")
	panel.free_roam = true
	panel.credits = 0
	_tap(panel.handle, pike)
	_key(panel.handle, KEY_B)
	_key(panel.handle, KEY_ESCAPE)
	_check(choices == [3, 3, 4, 4] and canceled == viewports.size() + 2, "free roam and back")
	_shortcuts(panel)
	_shields(panel, origin)
	viewport.free()

func _shortcuts(panel: Armory) -> void:
	panel.free_roam = true
	panel.current_weapon = Ballistics.PISTOL
	panel.armor = 0
	for first in [KEY_1, KEY_KP_1]:
		choices.clear()
		var count := mini(9, Ballistics.WEAPON_COUNT)
		for i in count:
			_key(panel.handle, first + i)
		if panel.pages() == 1:
			_key(panel.handle, first + 6)
			_key(panel.handle, first + 7)
		else:
			_key(panel.handle, KEY_L)
			_key(panel.handle, KEY_H)
		_check(choices == range(1, count + 1) + Armory.SHIELDS, "number row and keypad")
	choices.clear()
	panel.focus_weapon(Ballistics.PISTOL)
	for arrow in [KEY_RIGHT, KEY_DOWN, KEY_UP, KEY_DOWN, KEY_RIGHT, KEY_UP, KEY_LEFT]:
		_key(panel.handle, arrow)
		_key(panel.handle, KEY_ENTER)
	var heavy := Ballistics.HEAVY_SHIELD
	_check(choices == [6, heavy, 6, heavy, Ballistics.LIGHT_SHIELD, 2, 1], "keyboard traversal across both rows")
	var echo := InputEventKey.new()
	echo.pressed = true
	echo.echo = true
	echo.keycode = KEY_6
	choices.clear()
	panel.handle(echo)
	_key(panel.handle, KEY_9 if Ballistics.WEAPON_COUNT < 9 else KEY_0)
	_check(choices.is_empty(), "repeated or invalid shortcut")

func _shield_key(heavy: bool) -> Key:
	if Ballistics.WEAPON_COUNT <= Armory.PER_PAGE:
		return KEY_8 if heavy else KEY_7
	return KEY_H if heavy else KEY_L

func _shields(panel: Armory, origin: Vector2) -> void:
	var light := Ballistics.LIGHT_SHIELD
	var heavy := Ballistics.HEAVY_SHIELD
	var small := origin + panel.weapon_button(light).get_center()
	var large := origin + panel.weapon_button(heavy).get_center()
	panel.free_roam = false
	panel.credits = Ballistics.price(light) - 1
	_tap(panel.handle, small)
	_key(panel.handle, _shield_key(true))
	_check(choices.is_empty(), "bought an unaffordable shield")
	panel.credits += 1
	_tap(panel.handle, small)
	_check(choices == [light] and panel.credits == Ballistics.price(light) and panel.armor == 0,
			"shield selection mutated inventory")
	panel.armor = Ballistics.shield_capacity(light)
	panel.credits = Ballistics.price(heavy)
	_tap(panel.handle, small)
	_press(panel.handle, large, true)
	_key(panel.handle, _shield_key(true))
	panel.armor = Ballistics.shield_capacity(heavy)
	_press(panel.handle, large, false)
	_tap(panel.handle, small)
	_check(choices == [light], "equal, stale, overlapping or weaker selection")
	panel.armor -= 1
	_tap(panel.handle, large)
	_check(choices == [light, heavy], "replenish damaged shield")
	panel.armor = Ballistics.shield_capacity(light) - 1
	panel.credits = 1
	_tap(panel.handle, small)
	_check(choices == [light, heavy], "replacement charged only the difference")
	panel.free_roam = true
	_tap(panel.handle, small)
	_tap(panel.handle, large)
	panel.armor = Ballistics.shield_capacity(heavy)
	_key(panel.handle, _shield_key(false))
	_key(panel.handle, _shield_key(true))
	_check(choices == [light, heavy, light, heavy], "free shields or downgrade in practice")

func _controls(pad: Pad) -> void:
	pad.set_anchors_preset(Control.PRESET_TOP_LEFT, true)
	for size: Vector2 in SIZES:
		pad.size = size
		pad.layout_controls()
		var frame := Rect2(Vector2.ZERO, size)
		var boxes: Array[Rect2] = [pad.armory.grow(4), pad.weapon.grow(5), pad.map.grow(4)]
		_layout(frame, boxes)
		var centers := [pad.stick_home, pad.fire, pad.reload_button, pad.jump, pad.duck, pad.pause]
		var radii := [44, 32, 25, 25, 25, 23]
		for i in centers.size():
			var center: Vector2 = centers[i]
			var radius: float = radii[i]
			_check(frame.encloses(Rect2(center, Vector2.ZERO).grow(radius)), "clipped touch button")
			for j in i:
				_check(center.distance_to(centers[j]) > radius + radii[j], "overlapping circles")
			for box in boxes:
				var nearest := center.clamp(box.position, box.end)
				_check(center.distance_to(nearest) > radius, "circle overlaps button")
	pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func _input_routes(run: Run) -> void:
	var pad: Pad = run.touch
	if mobile:
		_controls(pad)
		_press(run._input, pad.stick_home + Vector2.UP * 30, true, 1)
		_press(run._input, pad.fire, true, 2)
		_tap(run._input, pad.reload_button)
		var cmd := run.take_command()
		_check(cmd.reload and cmd.shoot and cmd.sprint, "reload interrupted other fingers")
		_tap(run._input, pad.armory.get_center())
		_press(run._input, pad.fire, false, 2)
		_press(run._input, pad.stick_home, false, 1)
	else:
		_key(run._input, KEY_R)
		_check(run.take_command().reload, "reload key")
		_key(run._input, KEY_B)
	_check(run.mode == Run.Mode.ARMORY and run.armory.visible and run.armory.free_roam, "open armory")
	var center := (run.armory.size * 0.5).round()
	_tap(run._input, center + run.armory.weapon_button(4).get_center())
	var choice := run.take_command()
	_check(run.mode == Run.Mode.PLAY and choice.switch_to == 4, "equip PIKE")
	_check(not choice.shoot and choice.move.is_zero_approx() and not choice.reload, "stale input")
	var initial := run.runner.weapon
	run.step(choice, 1.0 / 70.0)
	_check(run.runner.weapon == 4 and run.runner.previous == initial, "remember equipped weapon")
	if mobile:
		_tap(run._input, pad.weapon.get_center())
	else:
		_key(run._input, KEY_Q)
	_check(run.take_command().switch_to == initial, "quick swap")
	var prior := run.runner.weapon
	for shield in [Ballistics.LIGHT_SHIELD, Ballistics.HEAVY_SHIELD]:
		run.open_armory()
		_tap(run._input, center + run.armory.weapon_button(shield).get_center())
		_check(run.mode == Run.Mode.PLAY and run.runner.armor == Ballistics.shield_capacity(shield)
				and run.runner.weapon == prior and run.runner.credits == 0, "free shield and weapon")
	run.open_armory()
	_key(run._input, _shield_key(false))
	_check(run.mode == Run.Mode.ARMORY and run.armory.armor == Ballistics.MAX_SHIELD, "downgraded in training")
	run.navigate_back()
	_check(not run.armory.visible and run.mode == Run.Mode.PLAY, "back to game")

func _expect_draws(reason: String, hud: bool, touch: bool) -> void:
	await process_frame
	await process_frame
	var expected := Vector2i(int(hud), int(mobile and touch))
	_check(draws == expected, "%s expected %s got %s" % [reason, expected, draws])
	draws = Vector2i.ZERO

func _cache(run: Run) -> void:
	var runner := run.runner
	run.hud.draw.connect(func(): draws.x += 1)
	run.touch.draw.connect(func(): draws.y += 1)
	await process_frame
	await process_frame
	draws = Vector2i.ZERO
	runner.magazines[runner.weapon - 1] -= 1
	await _expect_draws("one round", not mobile, true)
	_check(run.hud._vitals.w == Ballistics.MAG_SIZE - 1, "magazine count")
	runner.tick_reload(true)
	await _expect_draws("start reload", true, true)
	_check(run.hud._reload_width == 0, "start progress")
	runner.tick_reload(false)
	await _expect_draws("same progress pixel", false, false)
	runner.reload_ticks = Ballistics.reload_duration(runner.weapon) >> 1
	await _expect_draws("half magazine swap", true, false)
	_check(run.hud._reload_width == run.hud.RELOAD_WIDTH >> 1, "half progress")
	while runner.reload_ticks > 0:
		runner.tick_reload(false)
	await _expect_draws("end reload", true, true)
	_check(run.hud._reload_width < 0 and run.hud._vitals.w == Ballistics.MAG_SIZE, "full magazine")
	run.online = true
	run.local_slot = 0
	await process_frame
	await process_frame
	draws = Vector2i.ZERO
	runner.credits = 123
	await _expect_draws("credits", not mobile, true)
	for zone in [Zones.BODY, Zones.HEAD, Zones.LEGS]:
		var damage := Ballistics.damage(1, 3.0, zone)
		run._hurt(1, 0, damage, Vector3.ZERO, zone)
		await _expect_draws("new hit zone", true, false)
		_check(run.hud._hit == Vector3i(zone, damage, 8), "missing hit label")
		run.hit_time -= 1
		await _expect_draws("same damage pixel", false, false)
	run.hit_time = 0
	runner.mark = 0
	await _expect_draws("clear hit", true, false)
	run.online = false
	runner.weapon = Ballistics.RIVET
	runner.ballistics.profile = runner.weapon
	await _expect_draws("machine gun", true, true)
	_check(run.hud._vitals.w == 100 and run.hud._ramp == 0, "fresh box and idle ramp")
	runner.spin = Ballistics.RAMP_STEP
	await _expect_draws("first segment", true, false)
	runner.spin += 2
	await _expect_draws("same segment", false, false)
	runner.spin = Ballistics.RAMP_MAX
	await _expect_draws("full rate", true, false)
	_check(run.hud._ramp == 6, "full ramp")
	runner.magazines[Ballistics.RIVET - 1] -= 1
	await _expect_draws("100 to 99", not mobile, true)
	runner.tick_reload(true)
	await _expect_draws("box reload", true, true)
	_check(run.hud._ramp == 0 and run.hud._reload_width == 0, "reload replaces ramp")
	while runner.reload_ticks > 0:
		runner.tick_reload(false)
	await _expect_draws("box full", true, true)
	_check(run.hud._vitals.w == 100 and run.hud._reload_width < 0, "100-round refill")

func _purchase(run: Run) -> void:
	# The local bot room uses the same server inventory and snapshots, with
	# all transport confined to in-process signals.
	run.begin_bot()
	_check(run.online and run.bot_mode and run.runner.weapon == Ballistics.PISTOL
			and run.runner.owned_mask == Ballistics.STARTER_MASK and run.runner.armor == 0
			and run.runner.credits == 0, "VS BOT inventory")
	_key(run._input, KEY_1)
	_check(run.mode == Run.Mode.ARMORY, "locked rifle shortcut")
	_key(run._input, KEY_5)
	_check(run.mode == Run.Mode.PLAY and run.take_command().switch_to == Ballistics.PISTOL,
			"could not return to starter")
	run.armory.draw.connect(func(): shop_draws += 1)
	_key(run._input, KEY_3)
	_check(run.mode == Run.Mode.ARMORY and not run.armory.free_roam, "locked shortcut bypassed shop")
	await process_frame
	await process_frame
	shop_draws = 0
	for tick in 5:
		run._sync_armory()
		await process_frame
	_check(shop_draws == 0, "stationary inventory repainted open shop")
	var viper := (run.armory.size * 0.5).round() + run.armory.weapon_button(3).get_center()
	_tap(run._input, viper)
	_check(run.mode == Run.Mode.ARMORY and not run.runner.has_weapon(3), "insufficient points")
	run.navigate_back()
	run.bot_match.fighters[1].body.credits = Ballistics.price(3)
	for tick in 3:
		run.step(run.take_command(), 1.0 / Wire.HZ)
	run.open_armory()
	_check(run.armory.credits == Ballistics.price(3), "balance not synced")
	_tap(run._input, viper)
	_check(run.mode == Run.Mode.PLAY, "purchase did not close the armory")
	for tick in 5:
		run.step(run.take_command(), 1.0 / Wire.HZ)
	_check(run.runner.has_weapon(3) and run.runner.weapon == 3 and run.runner.credits == 0,
		"purchase did not equip once")
	var light := Ballistics.LIGHT_SHIELD
	var heavy := Ballistics.HEAVY_SHIELD
	run.bot_match.fighters[1].body.credits = Ballistics.price(light) + Ballistics.price(heavy)
	for tick in 3:
		run.step(run.take_command(), 1.0 / Wire.HZ)
	run.open_armory()
	_tap(run._input, (run.armory.size * 0.5).round() + run.armory.weapon_button(light).get_center())
	for tick in 3:
		run.step(run.take_command(), 1.0 / Wire.HZ)
	_check(run.runner.armor == Ballistics.shield_capacity(light)
			and run.runner.credits == Ballistics.price(heavy) and run.runner.weapon == 3, "light shield purchase")
	run.open_armory()
	_key(run._input, _shield_key(false))
	_check(run.mode == Run.Mode.ARMORY and run.armory.armor == Ballistics.shield_capacity(light),
			"equal shield was purchased twice")
	_key(run._input, _shield_key(true))
	for tick in 3:
		run.step(run.take_command(), 1.0 / Wire.HZ)
	_check(run.mode == Run.Mode.PLAY and run.runner.armor == Ballistics.shield_capacity(heavy)
			and run.runner.credits == 0 and run.runner.weapon == 3, "shield replacement stacked or changed weapon")
	var cost := Ballistics.price(Ballistics.RIVET)
	var rivet := (run.armory.size * 0.5).round() + run.armory.weapon_button(Ballistics.RIVET).get_center()
	for balance in [cost - 1, cost]:
		run.bot_match.fighters[1].body.credits = balance
		for tick in 3:
			run.step(run.take_command(), 1.0 / Wire.HZ)
		_key(run._input, KEY_6)
		_check(run.mode == Run.Mode.ARMORY and run.armory.credits == balance, "locked machine gun shortcut")
		await _capture("shop" if balance == cost else "locked")
		_tap(run._input, rivet)
		if balance < cost:
			_check(run.mode == Run.Mode.ARMORY and run._awaiting_weapon == 0, "unaffordable machine gun")
			run.navigate_back()
	for tick in 22:
		run.step(run.take_command(), 1.0 / Wire.HZ)
	_check(run.mode == Run.Mode.PLAY and run.runner.weapon == Ballistics.RIVET and run.runner.credits == 0
			and run.runner.armor == 50 and run.runner.ammo() == 100, "RIVET purchase and shield")
	run.leave_match()

func _photos(run: Run) -> void:
	run.reset()
	run.runner.position = Vector3(36.5, 0.005, -25)
	run.runner.yaw = -PI * 0.5
	run.runner.pitch = -0.05
	_key(run._input, KEY_6)
	for tick in 26:
		run.step(run.take_command(), 1.0 / Wire.HZ)
	await _capture("idle")
	for tick in 85:
		var cmd := run.take_command()
		cmd.shoot = true
		cmd.aim = tick >= 58
		run.step(cmd, 1.0 / Wire.HZ)
		if tick == 19:
			await _capture("spin")
		elif tick == 40:
			await _capture("full")
		elif tick == 50:
			await _capture("burst")
	await _capture("aim")
	run.request_reload()
	for tick in 120:
		run.step(run.take_command(), 1.0 / Wire.HZ)
	await _capture("reload")
	run.open_armory()
	await _capture("training")

func _run() -> void:
	_panel()
	var run: Run = load("res://scenes/dust_run.tscn").instantiate()
	run.automated = true
	root.add_child(run)
	run.change_mode(Run.Mode.PLAY)
	_input_routes(run)
	await _cache(run)
	await _purchase(run)
	if not photos.is_empty():
		await _photos(run)
	print("PASS" if failures == 0 else "FAIL", " armory, ", Ballistics.WEAPON_COUNT, " weapons, 2 shields, HUD, ramp, reload and hit zones, mobile=", mobile)
	quit(1 if failures else 0)
