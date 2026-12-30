extends SceneTree
## Exercise real DustRun input on both layouts and the same simulation the
## host uses. No fake zoom shader, second camera or global input injection.
const Run = preload("res://logic/dust_run.gd")
const Command = preload("res://logic/controls.gd")
const Guns = preload("res://logic/ballistics.gd")
const Wire = preload("res://logic/net_wire.gd")
const InputBuffer = preload("res://logic/net_input.gd")
const DT := 1.0 / 70.0
const Scene := preload("res://scenes/dust_run.tscn")
var run: Run
var failed := false
var checks := 0
var photos := ""
var draws := 0

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if "--photos" in args:
		photos = ProjectSettings.globalize_path(args[args.find("--photos") + 1])
		DirAccess.make_dir_recursive_absolute(photos)
	_start.call_deferred()

func _check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		printerr("FAIL aim: ", why, " at tick ", run.ticks)
		failed = true

func _capture(key: String) -> void:
	if photos.is_empty():
		return
	await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	_check(image.save_png(photos.path_join("aim_" + key + ".png")) == OK, "save frame")

func _tap(at: Vector2) -> void:
	for down in [true, false]:
		var event := InputEventScreenTouch.new()
		event.index = 4
		event.pressed = down
		event.position = at
		run._input(event)

func _mouse(button: MouseButton, down: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = down
	run._input(event)

func _focus(down: bool) -> void:
	if run.mobile:
		if down != run.touch._aiming():
			_tap(run.touch.aim_button)
	else:
		_mouse(MOUSE_BUTTON_RIGHT, down)

func _step(count: int) -> void:
	for i in count:
		run.step(run.take_command(), DT)

func _profiles() -> void:
	var p := run.runner
	for gun in range(1, Guns.WEAPON_COUNT + 1):
		p.reset(Vector3(36.5, 0.005, -25))
		p.yaw = -PI / 2
		p.pitch = 0.0
		run.select_weapon(gun)
		_step(24)
		if not Guns.supports_aim(gun):
			_focus(true)
			_step(24)
			_check(not p.can_aim() and p.aim_blend == 0.0, "unscoped weapon")
			_focus(false)
			continue
		_check(p.weapon == gun and p.aim_blend == 0.0 and p.can_aim(), "weapon ready")
		var capacity := Guns.capacity(gun)
		var hip := p.camera.fov
		if gun == Guns.PIKE:
			_check(p.ballistics.deviation() >= deg_to_rad(10.0), "PIKE hip fire is inaccurate even at rest")
		_focus(true)
		var prev := hip
		for i in Guns.AIM_TICKS[gun - 1]:
			var cmd := run.take_command()
			_check(cmd.aim and cmd.switch_to == 0 and not cmd.shoot, "right button or tap must not cycle or fire")
			run.step(cmd, DT)
			_check(p.camera.fov < prev, "smooth field of view")
			if gun == Guns.PIKE:
				if i + 1 < Guns.AIM_TICKS[gun - 1]:
					_check(p.ballistics.deviation() > deg_to_rad(3.0), "no precision during scope animation")
				else:
					_check(p.ballistics.deviation() == 0.0, "precision at full scope only")
			prev = p.camera.fov
		_check(is_equal_approx(p.aim_blend, 1.0), "reaches full aim on time")
		var zoom := tan(deg_to_rad(hip * 0.5)) / tan(deg_to_rad(p.camera.fov * 0.5))
		_check(absf(zoom - Guns.ZOOM[gun - 1]) < 0.001, "optical magnification")
		run._pending.look = Vector2(0.10, -0.07)
		_check(run.take_command().look.distance_to(Vector2(0.10, -0.07) / zoom) < 0.0001, "screen-relative turn speed")
		_step(4)
		await process_frame
		await process_frame
		_check(run.hud._optic.visible == (gun == 4) and run.scope_active() == (gun == 4), "lens only on Pike")
		if gun == 4:
			_check(run.scope_range >= 36 and run.scope_range <= 42, "distance to visible wall")
			draws = 0
			for i in 12:
				_step(1)
				await process_frame
			_check(draws == 0, "fixed scope should reuse the draw list")
			_focus(false)
			_step(1)
			_focus(true)
			_step(2)
			_check(p.aim_blend > 0.996 and p.aim_blend < 1.0, "near-full PIKE reversal")
			_check(p.ballistics.deviation() >= deg_to_rad(3.0), "reversing aim cannot bypass settling")
			_step(1)
			_check(p.ballistics.deviation() == 0.0, "reversal reaches full precision on time")
		await _capture(Guns.weapon_name(gun).to_lower())
		var before := run.combat.shots
		run._pending.shoot = true
		_step(1)
		_check(run.combat.shots == before + 1 and p.ammo() == capacity - 1 and p.weapon == gun, "one aimed shot")
		if capacity == 1:
			_check(p.reload_ticks > 0 and run.waiting_for_aim(), "single shot starts reload in ADS")
		_focus(false)
		_step(p.LOWER_TICKS)
		_check(is_equal_approx(p.camera.fov, hip) and p.aim_blend == 0.0, "release restores camera")
		if gun == Guns.PIKE:
			_check(p.ballistics.deviation() > deg_to_rad(10.0), "lowering scope restores hip penalty")
		if capacity == 1:
			# A single-shot weapon cannot have a partly filled magazine.
			# The release above cancelled restoration during its auto reload.
			_step(p.reload_ticks + Guns.AIM_TICKS[gun - 1])
			_check(p.ammo() == capacity and p.aim_blend == 0.0 and not run.waiting_for_aim(), "lowered while loading single shot")
			run.request_reload()
			_step(1)
			_check(p.reload_ticks == 0, "full single shot cannot reload")
		else:
			_focus(true)
			_step(21)
			run.request_reload()
			_step(10)
			_check(p.reload_ticks > 0 and not run.take_command().aim and p.aim_blend == 0.0, "no sticky ADS after reload")
			_check(run.waiting_for_aim(), "manual reload remembers original aim")
			_step(p.reload_ticks + Guns.AIM_TICKS[gun - 1])
			_check(p.ammo() == capacity and p.aim_blend == 1.0, "manual reload restores ADS")
			_focus(false)
			_step(p.LOWER_TICKS)
			_check(p.aim_blend == 0.0, "release after auto restore")
		# Last bullet, held aim, automatic reload.
		p.magazines[gun - 1] = 1
		_focus(true)
		_step(20)
		run._pending.shoot = true
		_step(1)
		_check(p.ammo() == 0 and run.waiting_for_aim(), "last round captured aim")
		_step(Guns.reload_duration(gun) + Guns.AIM_TICKS[gun - 1])
		_check(p.ammo() == capacity and p.aim_blend == 1.0, "empty magazine restores ADS")
		# A release or another tap while reloading overrides restoration.
		p.magazines[gun - 1] = mini(12, capacity - 1)
		run.request_reload()
		_step(9)
		_focus(false)
		_step(Guns.reload_duration(gun) + 10)
		_check(p.aim_blend == 0 and not run.waiting_for_aim(), "cancel while reloading")
		run.restore_aim = false
		_focus(true)
		_step(22)
		p.magazines[gun - 1] = 1
		run._pending.shoot = true
		_step(Guns.reload_duration(gun) + 25)
		_check(p.ammo() == capacity and not run.take_command().aim and p.aim_blend == 0, "disabled restore")
		run.restore_aim = true
		p.magazines[gun - 1] = mini(4, capacity - 1)
		run.request_reload()
		_step(Guns.reload_duration(gun) + 15)
		_check(p.aim_blend == 0.0 and not run.take_command().aim, "hip reload keeps gun down")

func _cancel() -> void:
	var p := run.runner
	run.select_weapon(1)
	_step(24)
	run.select_weapon(Guns.RIVET)
	_step(24)
	for mode in [Run.Mode.PAUSE, Run.Mode.MAP, Run.Mode.ARMORY]:
		_focus(true)
		_step(22)
		run.change_mode(mode)
		_check(p.aim_blend == 0.0 and p.camera.fov == p.HIP_FOV, "release while opening a menu")
		run.change_mode(Run.Mode.PLAY)
		_check(not run.take_command().aim, "new gameplay session cannot inherit held input")
	_focus(true)
	_step(12)
	if run.mobile:
		_tap(run.touch.weapon.get_center())
	else:
		var key := InputEventKey.new()
		key.keycode = KEY_Q
		key.pressed = true
		run._input(key)
	_step(18)
	_check(p.weapon == 1 and p.aim_blend == 0.0 and not run.take_command().aim, "weapon swap drops aim")
	_focus(true)
	_step(6)
	var raised := p.aim_blend
	_focus(false)
	_step(2)
	_check(p.aim_blend < raised and p.aim_blend > 0, "partial reversal")
	_focus(true)
	_step(9)
	_check(p.aim_blend > raised and p.aim_blend < 1.0, "raise from previous progress")
	_step(1)
	_check(is_equal_approx(p.aim_blend, 1), "reacquire without snapping")
	_focus(false)
	_step(10)

func _rules() -> void:
	var p := run.runner
	for weapon in range(1, Guns.WEAPON_COUNT + 1):
		if not Guns.supports_aim(weapon):
			continue
		var hip := Guns.new()
		var aim := Guns.new()
		aim.steady = 1.0
		for b: Guns in [hip, aim]:
			b.profile = weapon
			b.tick(DT, Vector3(3.0, 0, 0), true, false)
			for i in 4:
				b.kick(Guns.projectile_count(weapon) > 1)
		_check(aim.deviation() < hip.deviation() and aim.aim().length() < hip.aim().length(), "less grounded spread and recoil")
		for b: Guns in [hip, aim]:
			b.reset()
			b.profile = weapon
			b.tick(DT, Vector3.ZERO, false, false)
		aim.steady = 1.0
		_check(aim.deviation() == hip.deviation() and aim.directions(0, 0, Guns.projectile_count(weapon) > 1) == hip.directions(0, 0, Guns.projectile_count(weapon) > 1), "air penalty preserved")
		p.weapon = weapon
		p.reset(Vector3(36.5, 0.005, -25))
		p.yaw = -PI / 2
		for tick in 32:
			var cmd := Command.new()
			cmd.sprint = true
			cmd.aim = true
			cmd.move = Vector2.RIGHT
			run.step(cmd, DT)
		_check(absf(Vector2(p.velocity.x, p.velocity.z).length() - Guns.AIM_SPEED[weapon - 1]) < 0.02, "no sprint while aiming")

func _wire() -> void:
	var cmd := Command.new()
	cmd.aim = true
	cmd.reload = true
	cmd.shoot = true
	var p := run.runner
	p.weapon = 4
	var legacy := Wire.input_frame(cmd, p, 12)
	var modern := Wire.input_frame(cmd, p, 12, true)
	_check(legacy.size() == modern.size() and (legacy[0] ^ modern[0]) == 128, "optional flag, unchanged size")
	_check(Wire.decode_input(modern, 0) == null and not Wire.decode_input(legacy, 0).aim, "older input format")
	var decoded := Wire.decode_input(modern, 0, true)
	_check(decoded.aim and decoded.reload and decoded.shoot and decoded.switch_to == 4, "full precision aim")
	var writer := InputBuffer.new()
	var reader := InputBuffer.new()
	for i in 5:
		cmd.aim = i in [1, 2, 3]
		writer.push(cmd, p, 12 + i, true)
	var batch := writer.encode(1, 5)
	_check(reader.unpack(batch, 18) == 0 and reader.unpack(batch, 18, true) == 5, "negotiate before accepting packed flag")
	for i in 5:
		_check(reader.command(i).aim == (i in [1, 2, 3]) and reader.command(i).switch_to == 4, "preserve aim edges during packet loss")
	p.weapon = Guns.PISTOL
	cmd.aim = true
	var dart := Wire.input_frame(cmd, p, 24, true)
	_check(Wire.decode_input(dart, 0, true).switch_to == 5, "full DART input")
	writer.clear()
	for i in 6:
		p.weapon = 5 if i % 2 else 1
		writer.push(cmd, p, 24 + i, true)
	var switched := writer.encode(1, 6)
	_check(reader.unpack(switched, 30, true) == 6, "compressed sidearm history")
	for i in 6:
		_check(reader.command(i).switch_to == (5 if i % 2 else 1), "weapon survives identical movement")
	var option := Wire.aim_option()
	_check(Wire.supports_aim(option) and not Wire.supports_aim(Wire.options()), "feature records")
	for length in option.size():
		_check(not Wire.supports_aim(option.slice(0, length)), "truncated feature")
	option[5] += 1
	_check(not Wire.supports_aim(option), "unknown feature revision")

func _indicator() -> void:
	run.runner.yaw = 0.0
	run.incoming = Vector2.RIGHT
	_check(run.threat_direction().is_equal_approx(Vector2.UP), "front threat")
	run.runner.yaw = PI * 0.5
	_check(run.threat_direction().is_equal_approx(Vector2.LEFT), "threat moves left after turning right")
	run.runner.yaw = PI
	_check(run.threat_direction().is_equal_approx(Vector2.DOWN), "rear threat")
	run.runner.yaw = -PI * 0.5
	_check(run.threat_direction().is_equal_approx(Vector2.RIGHT), "threat on right")

func _start() -> void:
	run = Scene.instantiate()
	run.automated = true
	root.add_child(run)
	run.reset()
	run.hud._optic.draw.connect(func(): draws += 1)
	await physics_frame
	await _profiles()
	_cancel()
	_rules()
	_wire()
	_indicator()
	if not failed:
		print("PASS: ", checks, " ADS checks for optics, accuracy, input, speed, networking and damage indicators, touch=", run.mobile)
	quit(1 if failed else 0)
