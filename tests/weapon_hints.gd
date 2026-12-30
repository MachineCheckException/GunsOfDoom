extends "res://tests/armory_ui.gd"
## The ammo widget follows the currently accepted weapon timers. It cannot
## consume a shot, complete a reload or advance the predicted salvo.
const Canvas = preload("res://logic/combat_canvas.gd")
const Hint = Canvas.WeaponHint
var checks := 0
var game: Run

func _check(ok: bool, why: String) -> void:
	checks += 1
	super._check(ok, why)

func _expect(expected: int, why: String) -> void:
	var p := game.runner
	var basic := p.gear()
	var extra := p.extra_gear()
	game.hud._sync_state(true)
	_check(game.hud._ammo_hint_id == expected and Canvas.weapon_hint(p, p.ammo()) == expected, why)
	_check(basic == p.gear() and extra == p.extra_gear(), "read-only " + why)

func _salvos() -> void:
	var p := game.runner
	for left in [1, 2, 3, 4, 30]:
		p.equip_fixed(Ballistics.TRIDENT)
		p.magazines[p.weapon - 1] = left
		_expect(Hint.BURST_0 + mini(3, left), "burst fitted to remaining rounds")
		p.replay_equipment(0, false, true)
		_expect(Hint.BURST_0 + mini(left - 1, 2), "first shot")
		var state := {"gear": p.gear(), "extra": p.extra_gear(), "reload_ticks": p.reload_ticks,
				"weapon": p.weapon, "credits": p.credits}
		if left == 30:
			game._refresh_camera()
			await _capture("burst")
		for tick in Ballistics.SALVO_GAP * 2:
			p.replay_equipment(0, false, true)
		_expect(Hint.BURST_0, "last shot or empty magazine")
		_check(p.ammo() == maxi(0, left - 3), "correct cost")
		p.restore_gear(state)
		_expect(Hint.BURST_0 + mini(left - 1, 2), "network correction")
		p.replay_equipment(0, true, false)
		_expect(Hint.BURST_0, "reloading")
		p.select(Ballistics.PISTOL, null)
		_expect(Hint.NONE, "swap cancels salvo")
	p.equip_fixed(Ballistics.TRIDENT)
	p.replay_equipment(0, false, true)
	for i in 40:
		p.replay_equipment(0, false, true)
	_expect(Hint.BURST_0, "trigger still held")
	p.replay_equipment(0, false, false)
	_expect(Hint.BURST_3, "new press ready")
	p.hp = 0
	_expect(Hint.NONE, "hidden on death")
	p.hp = 100

func _pike() -> void:
	var p := game.runner
	p.equip_fixed(Ballistics.PIKE)
	game._refresh_camera()
	_expect(Hint.HIP, "unscoped PIKE")
	var hip: int = game.hud._sight
	await _capture("spread")
	p.aim_blend = Ballistics.SCOPE_IN - 0.01
	_expect(Hint.HIP, "still lifting")
	p.aim_blend = Ballistics.SCOPE_IN
	_expect(Hint.NONE, "scope in place")
	p.aim_blend = 0.0
	p.magazines[p.weapon - 1] -= 2
	p.tick_reload(true)
	_expect(Hint.NONE, "reloading PIKE")
	_check(hip > 0 and not game.hud._optic.visible, "hip reticle retained")

func _bolt() -> void:
	# BOLT has a stable model id even before the rules expose the card.
	var data := {"weapon": Ballistics.BOLT, "hp": 100, "reload_ticks": 1, "cooldown": 0}
	_check(Canvas.weapon_hint(data, 0) == Hint.WINDING, "final tick")
	data.reload_ticks = 0
	_check(Canvas.weapon_hint(data, 0) == Hint.WINDING, "no bolt")
	data.cooldown = 1
	_check(Canvas.weapon_hint(data, 1) == Hint.WINDING, "bolt not seated")
	data.cooldown = 0
	_check(Canvas.weapon_hint(data, 1) == Hint.READY, "bolt ready")
	if not Ballistics.valid_weapon(Ballistics.BOLT):
		return
	var p := game.runner
	p.equip_fixed(Ballistics.BOLT)
	p.replay_equipment(0, false, true)
	_expect(Hint.WINDING, "shot fired")
	for i in Ballistics.reload_duration(p.weapon) / 2:
		p.replay_equipment(0, false, false)
	game._refresh_camera()
	await _capture("winding")
	while p.reload_ticks or p.cooldown:
		_expect(Hint.WINDING, "not ready yet")
		p.replay_equipment(0, false, false)
	_expect(Hint.READY, "timer expired")
	game._refresh_camera()
	await _capture("ready")

func _pairs() -> void:
	var last := Vector2i(12, 12)
	for count in range(24, -1, -1):
		var pair := Canvas.paired_rounds(count)
		_check(pair.x + pair.y == count and pair.x >= pair.y and pair.x - pair.y <= 1, "TWIN remaining magazines")
		if count < 24:
			_check(last - pair == (Vector2i.DOWN if count & 1 else Vector2i.RIGHT), "TWIN alternating hand")
		last = pair
	game.runner.equip_fixed(Ballistics.TWIN)
	game.runner.magazines[Ballistics.TWIN - 1] = 21
	game._refresh_camera()
	await _capture("paired")

func _run() -> void:
	game = load("res://scenes/dust_run.tscn").instantiate()
	game.automated = true
	root.add_child(game)
	game.reset()
	game.change_mode(Run.Mode.PLAY)
	await process_frame
	var bounds: Rect2 = game.touch.weapon
	await _salvos()
	await _pike()
	await _pairs()
	await _bolt()
	_check(game.touch.weapon == bounds, "existing touch placement preserved")
	game.free()
	if not failures:
		print("PASS weapon hints ", checks, " checks, timers, correction, salvo, scope, BOLT active=",
				Ballistics.valid_weapon(Ballistics.BOLT), ", touch=", mobile)
	quit(1 if failures else 0)
