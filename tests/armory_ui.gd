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

func _initialize() -> void:
	mobile = "--touch" in OS.get_cmdline_user_args()
	_run.call_deferred()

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
	for size: Vector2 in SIZES:
		viewport.size = size
		_check(panel.size == size, "panel did not follow viewport")
		var center := (size * 0.5).round()
		var frame := Rect2(-center, size)
		_check(frame.encloses(panel.CARD), "armory clipped")
		var buttons: Array[Rect2] = [panel.BACK]
		for which in range(1, Ballistics.WEAPON_COUNT + 1):
			buttons.append(panel.weapon_button(which))
		_layout(panel.CARD, buttons)
		_tap(panel.handle, center + panel.BACK.get_center())
		_tap(panel.handle, center + panel.weapon_button(2).get_center())
		_check(choices == [2], "missed starter on %s" % size)
		choices.clear()
	_check(canceled == SIZES.size(), "close button")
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
		_tap(panel.handle, origin + panel.weapon_button(1).get_center())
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
	_check(choices.is_empty(), "swipe or canceled finger purchased a weapon")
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
	_check(choices == [3, 3, 4, 4] and canceled == SIZES.size() + 2, "free roam and back")
	viewport.free()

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
	if mobile:
		_tap(run._input, pad.weapon.get_center())
	else:
		_key(run._input, KEY_Q)
	_check(run.take_command().switch_to == -1, "quick swap")
	run.open_armory()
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
	runner.magazines[0] -= 1
	await _expect_draws("one round", not mobile, true)
	_check(run.hud._vitals.w == Ballistics.MAG_SIZE - 1, "magazine count")
	runner.tick_reload(true)
	await _expect_draws("start reload", true, true)
	_check(run.hud._reload_width == 0, "start progress")
	runner.tick_reload(false)
	await _expect_draws("same progress pixel", false, false)
	runner.reload_ticks = Ballistics.reload_duration(1) >> 1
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

func _purchase(run: Run) -> void:
	# The local bot room uses the same server inventory and snapshots, with
	# all transport confined to in-process signals.
	run.begin_bot()
	_check(run.online and run.bot_mode and not run.runner.has_weapon(3), "VS BOT inventory")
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
	run.leave_match()

func _run() -> void:
	_panel()
	var run: Run = load("res://scenes/dust_run.tscn").instantiate()
	run.automated = true
	root.add_child(run)
	run.change_mode(Run.Mode.PLAY)
	_input_routes(run)
	await _cache(run)
	await _purchase(run)
	print("PASS" if failures == 0 else "FAIL", " armory, purchase, HUD, reload and hit zones, mobile=", mobile)
	quit(1 if failures else 0)
