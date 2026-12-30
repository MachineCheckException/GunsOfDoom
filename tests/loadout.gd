extends SceneTree
## Deterministic authoritative firing, accounting, decoding and reconciliation.
## No production sockets, no client-provided balances or hit claims.
const Arena = preload("res://logic/arena_match.gd")
const Guns = preload("res://logic/ballistics.gd")
const Hit = preload("res://logic/hit_zones.gd")
const Link = preload("res://logic/arena_link.gd")
const Frame = preload("res://logic/net_frame.gd")
const Wire = preload("res://logic/net_wire.gd")
const Command = preload("res://logic/controls.gd")
const Runner = preload("res://logic/runner.gd")
const DT := 1.0 / Wire.HZ
var room := Arena.new()
var shooter: Arena.Fighter
var enemy: Arena.Fighter
var failed := false
var shots := 0
var checks := 0
var hurt := PackedByteArray()

func _initialize() -> void:
	root.add_child(room)
	room.outgoing.connect(_event)
	_run.call_deferred()

func _event(data: PackedByteArray, _reliable: bool) -> void:
	if data[0] == Wire.Kind.SHOT:
		shots += 1
	elif data[0] == Wire.Kind.HURT:
		hurt = data

func _check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		if not failed:
			printerr("FAIL loadout: ", why)
		failed = true

func _fire_at(weapon: int, height: float, distance := 8.0, hp := 100, low := false) -> int:
	var body := shooter.body
	body.reset(Vector3.ZERO)
	body.weapon = weapon
	body.ballistics.profile = weapon
	if weapon == Guns.PIKE:
		var cmd := Command.new()
		cmd.aim = true
		for tick in Guns.AIM_TICKS[weapon - 1]:
			body._advance_aim(cmd)
		_check(body.ballistics.deviation() == 0.0, "settled rifle for zone test")
	body.pitch = atan((height - Runner.EYE) / distance)
	var feet := Vector3.RIGHT * distance
	if enemy.respawn > 0:
		room._start_life(enemy, 0, feet, 0.0)
	enemy.body.position = feet
	enemy.body.hp = hp
	enemy.history.record(room.tick, feet, low)
	shooter.view_tick = room.tick + Wire.VIEW_TICKS
	hurt.clear()
	room._fire(shooter, [shooter, enemy])
	return hp - enemy.body.hp

func _damage() -> void:
	var body := shooter.body
	body.reset_inventory(true)
	var cases := [
		[1, 1.60, 55, Hit.HEAD], [1, 1.10, 22, Hit.BODY], [1, 0.43, 15, Hit.LEGS],
		[3, 1.60, 28, Hit.HEAD], [3, 1.10, 14, Hit.BODY], [3, 0.43, 10, Hit.LEGS],
		[4, 1.60, 100, Hit.HEAD], [4, 1.10, 43, Hit.BODY], [4, 0.43, 30, Hit.LEGS],
		[5, 1.60, 17, Hit.HEAD], [5, 1.10, 9, Hit.BODY], [5, 0.43, 6, Hit.LEGS],
		[6, 1.60, 40, Hit.HEAD], [6, 1.10, 18, Hit.BODY], [6, 0.43, 12, Hit.LEGS],
	]
	for sample in cases:
		var before := body.credits
		var amount := _fire_at(sample[0], sample[1])
		_check(amount == sample[2] and hurt.size() == 17 and hurt[3] == amount, "damage %s" % [sample])
		_check(not hurt.is_empty() and (hurt[16] & 3) == sample[3] and bool(hurt[16] & 4) == (amount == 100), "zone and fatal flag")
		_check(body.credits - before == (Guns.KILL_REWARD if amount == 100 else 0), "only lethal hits pay")
		_check(body.ammo() == Guns.capacity(sample[0]) - 1, "one round per trigger")
	_check(_fire_at(1, 1.60, 8.0, 100, true) == 0 and hurt.is_empty(), "crouched target avoids high round")
	_check(_fire_at(1, 0.94, 8.0, 100, true) == 55, "crouched headshot")
	_check(_fire_at(1, 0.60, 8.0, 100, true) == 22, "crouched chest")
	_check(_fire_at(1, 0.14, 8.0, 100, true) == 15, "crouched legs")
	_check(Guns.damage(3, 40.0, Hit.HEAD) < Guns.damage(3, 6.0, Hit.HEAD), "SMG falloff")
	_check(_fire_at(2, 1.13, 16.0) == 0 and hurt.is_empty(), "shotgun hard limit")
	var before := body.credits
	_check(_fire_at(2, 1.13, 2.8, 7) == 7 and body.credits - before == Guns.KILL_REWARD, "one reward per lethal volley")
	_check(body.ammo() == 29 and hurt.size() == 17 and hurt[16] == 4, "one shell and one aggregate event")
	before = body.credits
	shooter.team = 0
	enemy.team = 0
	_check(_fire_at(4, 1.6) == 0 and body.credits == before, "friendly fire pays nothing")
	shooter.team = -1
	enemy.team = -1
	body.credits = Guns.MAX_CREDITS - 1
	_fire_at(4, 1.60)
	_check(body.credits == Guns.MAX_CREDITS, "bounded wallet")

func _economy() -> void:
	var body := shooter.body
	body.reset_inventory()
	body.reset(Vector3.ZERO)
	_check(body.owned_mask == Guns.STARTER_MASK and body.weapon == Guns.PISTOL and body.ammo() == 30, "pistol start")
	for gun in range(1, Guns.WEAPON_COUNT + 1):
		if gun == Guns.PISTOL:
			continue
		_check(not body.has_weapon(gun) and not room.buy(shooter, Wire.buy(shooter.life, gun)), "no free primary")
	var buy := Wire.buy(shooter.life, 3)
	body.credits = 199
	_check(not room.buy(shooter, buy) and not body.has_weapon(3), "insufficient funds")
	body.select(3, room._sound)
	_check(body.weapon == Guns.PISTOL and body.credits == 199, "cannot equip before purchase")
	body.credits = 675
	for n in buy.size():
		_check(not room.buy(shooter, buy.slice(0, n)), "truncated order")
	_check(not room.buy(shooter, Wire.buy(shooter.life + 1, 3)), "stale order")
	_check(not room.buy(shooter, Wire.buy(shooter.life, 255)), "unknown gun")
	_check(room.buy(shooter, buy) and body.credits == 475 and body.has_weapon(3), "server charges exact cost")
	_check(room.buy(shooter, Wire.buy(shooter.life, Guns.HEAVY_SHIELD)) and body.armor == 50, "weapon and heavy shield")
	_check(not room.buy(shooter, buy) and body.credits == 350, "repeat cannot charge twice")
	body.select(3, room._sound)
	body.magazines[2] = 4
	body.tick_reload(true)
	room._die(shooter, null)
	_check(body.reload_ticks == 0 and not room.buy(shooter, Wire.buy(shooter.life, 4)), "death cancels reload and blocks purchase")
	_check(body.armor == 0 and not body.has_weapon(3) and body.weapon == Guns.PISTOL, "death clears all paid equipment")
	var stale := Wire.buy(shooter.life, 4)
	room._start_life(shooter, 0, Vector3.ZERO, 0.0)
	_check(not room.buy(shooter, stale) and body.owned_mask == Guns.STARTER_MASK and body.weapon == Guns.PISTOL and body.ammo() == 30 and body.armor == 0, "respawn only with a fresh pistol")
	_check(body.credits == 350 and room.buy(shooter, Wire.buy(shooter.life, 4)) and body.credits == 0, "no payout on fall")
	body.reset_inventory()
	_check(body.owned_mask == Guns.STARTER_MASK and body.weapon == Guns.PISTOL and body.credits == 0, "clean handoff")

func _shields() -> void:
	var body := enemy.body
	room._start_life(enemy, 0, Vector3.RIGHT * 8.0, 0.0)
	var light := Wire.buy(enemy.life, Guns.LIGHT_SHIELD)
	var heavy := Wire.buy(enemy.life, Guns.HEAVY_SHIELD)
	body.reset_inventory()
	body.credits = 74
	_check(not room.buy(enemy, light) and body.armor == 0 and body.credits == 74, "shield is not free")
	body.credits = 400
	_check(room.buy(enemy, light) and body.armor == 25 and body.credits == 325, "light shield price")
	_check(not room.buy(enemy, light) and not room.buy(enemy, Wire.buy(enemy.life + 1, Guns.HEAVY_SHIELD)), "duplicate and stale shield requests")
	_check(_fire_at(Guns.PISTOL, 1.10) == 0 and body.armor == 16 and hurt[3] == 9 and (hurt[16] >> 3) == Wire.SHIELD_HIT, "absorb pistol hit")
	_check(_fire_at(Guns.PISTOL, 1.60) == 1 and body.armor == 0 and hurt[3] == 17 and (hurt[16] >> 3) == Wire.SHIELD_BROKEN, "rest of headshot reaches health")
	_check(room.buy(enemy, heavy) and body.armor == 50 and body.credits == 200, "heavy shield price")
	_check(not room.buy(enemy, heavy) and not room.buy(enemy, light) and body.credits == 200, "no stacking, downgrade or duplicate charge")
	_check(_fire_at(4, 1.60) == 50 and body.hp == 50 and body.armor == 0 and hurt[3] == 100, "survive high damage headshot")
	_check(room.buy(enemy, light) and body.take_hit(13) == 13 and room.buy(enemy, heavy) and body.credits == 0 and body.armor == 50, "replace, never stack")
	var old := shooter.body.credits
	_check(_fire_at(4, 1.60, 8.0, 3) == 3 and hurt[3] == 53 and shooter.body.credits == old + Guns.KILL_REWARD, "combined hit pays one kill")
	_check(not room.buy(enemy, light) and body.take_hit(4) == 0 and body.hp == 0, "dead players cannot buy or take extra damage")

func _reloads() -> void:
	var body := shooter.body
	body.reset_inventory(true)
	for weapon in range(1, Guns.WEAPON_COUNT + 1):
		body.weapon = weapon
		body.reset(Vector3.ZERO)
		var total := Guns.reload_duration(weapon)
		var capacity := Guns.capacity(weapon)
		body.tick_reload(true)
		_check(body.reload_ticks == 0 and body.can_fire(), "full reload ignored")
		var before := shots
		if weapon == Guns.BLADE:
			room._fire(shooter, [shooter])
			body.tick_reload(true)
			_check(body.cooldown == 39 and body.ammo() == 1 and not body.reload_ticks, "no blade ammo leak")
			continue
		for i in capacity:
			body.cooldown = 0
			room._fire(shooter, [shooter])
			_check(body.ammo() == capacity - 1 - i, "authoritative shot count")
		_check(shots - before == capacity and body.reload_ticks == total and body.ammo() == 0, "auto reload on last round")
		for i in total - 1:
			body.replay_equipment(weapon, true, true)
			_check(not body.can_fire() and body.ammo() == 0, "repeated inputs cannot bypass reload")
		room._fire(shooter, [shooter])
		_check(shots - before == capacity and body.reload_ticks == 1, "blocked on penultimate tick")
		body.replay_equipment(weapon, false, false)
		_check(body.can_fire() and body.ammo() == capacity, "reload duration")
		for cycle in 4:
			var fired := shots
			room._fire(shooter, [shooter])
			# One-round launchers already began their reload on the shot.
			# An extra tick_reload here would advance it before we checked it.
			if capacity > 1:
				body.tick_reload(true)
			_check(shots == fired + 1 and body.reload_ticks == total and body.ammo() == capacity - 1,
					"reload start %s cycle %d" % [Guns.weapon_name(weapon), cycle])
			for i in total:
				body.replay_equipment(weapon, capacity == 1, false)
				if Guns.in_flight(weapon):
					# Let launched rounds expire between shots as in the match.
					room.devices.step()
				if i == total - 2:
					_check(body.reload_ticks == 1 and not body.can_fire(), "last reload tick")
			_check(body.ammo() == capacity and body.can_fire(), "unlimited reserve")
	body.weapon = 4
	body.magazines[3] = 6
	body.tick_reload(true)
	body.select(1, room._sound)
	_check(body.reload_ticks == 0 and body.ammo() == 30 and not body.can_fire(), "swap interrupts reload")
	body.select(4, room._sound)
	_check(body.ammo() == 6 and body.reload_ticks == 0, "partial magazine remains")
	body.magazines[3] = 0
	body.select(1, room._sound)
	body.replay_equipment(4, false, true)
	_check(body.reload_ticks == Guns.reload_duration(4), "returning to empty gun restarts reload")

func _ramp() -> void:
	var body := shooter.body
	body.reset_inventory(true)
	body.weapon = Guns.RIVET
	body.reset(Vector3.ZERO)
	var shot_ticks: Array[int] = []
	for tick in 508:
		var before := body.ammo()
		body.replay_equipment(body.weapon, false, true)
		if body.ammo() != before:
			shot_ticks.append(tick)
	_check(shot_ticks.size() == 100 and body.reload_ticks == 245 and body.spin == 0, "box spent in 508 ticks")
	_check(shot_ticks.slice(0, 7) == [0, 8, 16, 23, 30, 36, 42], "two shots per speed step")
	for i in range(7, shot_ticks.size()):
		_check(shot_ticks[i] - shot_ticks[i - 1] == 5, "sustained 840 rpm")
	for tick in 245:
		body.replay_equipment(body.weapon, false, false)
	_check(body.can_fire() and body.ammo() == 100 and body.spin == 0, "ready after automatic reload")
	for tick in 43:
		body.replay_equipment(body.weapon, false, true)
	_check(body.spin == 36 and body.cooldown == 5 and body.ammo() == 93, "full spin after reload")
	for tick in 7:
		body.replay_equipment(body.weapon, false, false)
	_check(body.spin == 30, "spin decays once the bolt is ready")
	for tick in 15:
		body.replay_equipment(body.weapon, false, false)
	body.replay_equipment(body.weapon, false, true)
	_check(body.spin == 6 and body.cooldown == 8, "released trigger returns to cold rate")
	body.replay_equipment(Guns.PISTOL, false, false)
	body.replay_equipment(Guns.RIVET, false, false)
	_check(body.spin == 0 and body.ammo() == 92 and body.cooldown == Runner.SWAP_TICKS,
		"switch keeps box and resets spin without bypassing the timer")

func _codec() -> void:
	var body := shooter.body
	# Keep these corruptions pinned to the original unextended offsets.
	body.owned_mask = 63
	for id in range(Guns.JUDGE, Guns.WEAPON_COUNT + 1):
		body.magazines[id - 1] = Guns.capacity(id)
	body.credits = Guns.MAX_CREDITS
	body.armor = 49
	body.magazines[Guns.PISTOL - 1] = 19
	var cmd := Command.new()
	cmd.reload = true
	var input := Wire.input_frame(cmd, body, 3)
	var copy := Wire.decode_input(input, 0)
	_check(copy.reload and copy.switch_to == 4, "full precision input")
	input[0] |= 128
	_check(Wire.decode_input(input, 0) == null, "reserved input bit")
	var full := Wire.state(9, [shooter])
	var packed := Frame.encode(9, [shooter], [])
	var a := Wire.players(full)
	var b := Frame.players(packed)
	_check(a.size() == 1 and b.size() == 1, "decode both records")
	for state: Dictionary in a + b:
		_check(state.weapon == 4 and state.gear == body.gear() and state.credits == Guns.MAX_CREDITS and state.reload_ticks == 147, "both gear formats")
	for field in [5 + 49, 5 + 50, 5 + 52, 5 + 53, 5 + 56, 5 + 59]:
		var broken := full.duplicate()
		broken[field] = 255
		_check(Wire.players(broken).is_empty(), "reject malformed full inventory")
	var bad := packed.duplicate()
	bad[Frame.HEADER + Frame.BASE + 4] |= 31
	_check(Frame.players(bad).is_empty(), "31 rounds rejected")
	bad = packed.duplicate()
	bad[Frame.HEADER + Frame.BASE + Frame.HUMAN_BYTES] = 0
	_check(Frame.players(bad).is_empty(), "reload flag and remaining time must agree")
	body.reset(Vector3.ZERO)
	body.weapon = 1
	shooter.ack = 10
	var state: Dictionary = Wire.players(Wire.state(11, [shooter]))[0]
	var link := Link.new()
	link._slot = shooter.slot
	link._new_life(shooter.life)
	link._seq = 12
	link._gun_commands[11] = 1 | 32
	link._gun_commands[12] = 1 | 16
	for i in 3:
		link.reconcile_gear(body, state)
		_check(body.ammo() == 29 and body.reload_ticks == 126 and body.cooldown == 9, "unacknowledged fire then reload replayed once")
	link.free()

func _run() -> void:
	room.tick = 100
	shooter = room._create_fighter(1)
	enemy = room._create_fighter(2)
	_damage()
	_economy()
	_shields()
	_ramp()
	_reloads()
	_codec()
	if not failed:
		print("PASS: ", checks, " gear, damage zone, economy, reload and reconciliation checks")
	quit(1 if failed else 0)
