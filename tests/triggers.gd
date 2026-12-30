extends SceneTree
## Test authoritative fire through the same command window used for phones.
const Match = preload("res://logic/arena_match.gd")
const Guns = Match.Ballistics
const Wire = Match.Wire
const Frame = preload("res://logic/net_frame.gd")
const Inputs = preload("res://logic/net_input.gd")
const DT := 1.0 / 70.0
var room := Match.new()
var f: Match.Fighter
var writer := Inputs.new()
var shots: Array[int] = []
var failed := false
var sequence := 0

func _initialize() -> void:
	root.add_child(room)
	room.outgoing.connect(_event)
	_run.call_deferred()

func _event(data: PackedByteArray, _reliable: bool) -> void:
	if data[0] == Wire.Kind.SHOT:
		shots.append(room.tick)

func check(ok: bool, why: String) -> void:
	if not ok:
		printerr("FAIL trigger: ", why, " at ", room.tick)
		failed = true

func arm(id: int) -> void:
	f.body.reset_inventory(true)
	f.body.weapon = id
	f.body.reset(Vector3(0, 100, 0))
	f.body.pitch = 0.0
	f.view_tick = room.tick
	f.queue.clear()
	shots.clear()
	writer.clear()

func step(pressed: bool, reload := false, send := true) -> void:
	var cmd := Match.Command.new()
	cmd.shoot = pressed
	cmd.reload = reload
	sequence += 1
	writer.push(cmd, f.body, room.tick)
	if send:
		room._inputs(f, writer.encode(f.life, sequence, f.ack))
	room.tick += 1
	room._advance(DT)

func _judge() -> void:
	arm(Guns.JUDGE)
	check(Guns.price(Guns.JUDGE) == 175 and f.body.ammo() == 6, "revolver")
	for zone in 3:
		check(Guns.damage(Guns.JUDGE, 10.0, zone) == [42, 100, 29][zone], "near damage")
		check(Guns.damage(Guns.JUDGE, 55.0, zone) < Guns.damage(Guns.PIKE, 55.0, zone), "range")
	for i in 45:
		step(true)
	check(shots.size() == 1 and f.body.ammo() == 5, "one tap, one shot")
	var copy := Match.Runner.new()
	var frame := Frame.encode(room.tick, [f], [])
	var states := Frame.players(frame)
	check(states.size() == 1, "decode trigger lock")
	if states:
		copy.restore_gear(states[0])
		check(copy.trigger_locked and not copy.wants_shot(true), "snapshot preserves held press")
	copy.free()
	for i in 9:
		step(true, false, false)
	check(f.body.trigger_locked, "packet silence cannot rearm")
	for i in 9:
		step(true)
	check(shots.size() == 1, "late input cannot double fire")
	# Let the server consume the six-sample recovery window before timing.
	for i in f.queue.size():
		room.tick += 1
		room._advance(DT)
	check(f.queue.is_empty() and f.ack == sequence, "backlog drained")
	step(false)
	step(true)
	check(shots.size() == 2, "release")
	var at := room.tick
	for i in 33:
		step(i % 2 == 1)
	check(shots.size() == 2, "cooldown")
	step(true)
	check(shots.size() == 3 and shots.back() == at + 34, "cadence")
	f.body.lose_loadout()
	f.body.equip_slots()
	f.body.credits = 175
	check(f.body.purchase(Guns.JUDGE) and not f.body.has_weapon(Guns.PISTOL) and f.body.has_weapon(Guns.BLADE), "replace sidearm")
	check(f.body.weapon == Guns.JUDGE and not f.body.credits and f.body.ammo() == 6, "paid cylinder")

func _trident() -> void:
	arm(Guns.TRIDENT)
	var body := f.body
	check(Guns.price(body.weapon) == 250 and Guns.damage(body.weapon, 20.0) == 19, "TRIDENT role")
	step(true)
	var at := room.tick
	var mirror := Match.Runner.new()
	mirror.hp = body.hp
	mirror.restore_gear(Frame.players(Frame.encode(room.tick, [f], []))[0])
	check(body.salvo == 2 and mirror.salvo == 2 and body.ammo() == 29, "start salvo")
	for i in 30:
		step(false)
		mirror.replay_equipment(body.weapon, false, false)
		check(body.gear() == mirror.gear() and body.extra_gear() == mirror.extra_gear(), "server and replay tick %d" % i)
	mirror.free()
	check(shots == [at, at + 5, at + 10] and body.ammo() == 27 and not body.salvo, "tap fires three")
	step(true)
	for i in 60:
		step(true)
	check(shots.slice(3) == [at + 31, at + 36, at + 41], "post-burst delay and release")
	for left in [1, 2, 3]:
		arm(Guns.TRIDENT)
		body.magazines[body.weapon - 1] = left
		step(true)
		for i in 12:
			step(false)
		check(shots.size() == left and not body.salvo and not body.ammo() and body.reload_ticks > 0, "last rounds %d" % left)
	arm(Guns.TRIDENT)
	step(true)
	step(false, true)
	for i in 32:
		step(true)
	check(shots.size() == 1 and not body.salvo and body.reload_ticks > 0, "manual reload interrupts")
	arm(Guns.TRIDENT)
	step(true)
	body.select(Guns.PISTOL, null)
	check(not body.salvo, "swap cancels salvo")
	arm(Guns.TRIDENT)
	step(true)
	room._die(f, null)
	check(not body.salvo and body.hp == 0, "death cancels salvo")
	arm(Guns.TRIDENT)
	step(true)
	at = room.tick
	for i in 11:
		step(true, false, false)
	check(shots == [at, at + 5, at + 10], "lost packets cannot swallow or multiply shots")
	check(not Wire.valid_gear(body.gear(), 0, body.weapon, false, body.extra_gear() | Match.Runner.SALVO_BITS), "invalid salvo")

func _double() -> void:
	arm(Guns.DOUBLE)
	var body := f.body
	check(body.ammo() == 2 and Guns.price(body.weapon) == 175, "DOUBLE role")
	var dirs := body.shot_directions()
	check(dirs.size() == 8 and Guns.damage(body.weapon, 2.5) == 15, "eight pellets")
	check(Wire.endpoints(Wire.shot(1, Vector3.ZERO, dirs, body.weapon)).size() == 8, "eight trajectories")
	check(Guns.damage(body.weapon, 8) * 8 < Guns.damage(2, 8) * 9 and Guns.damage(body.weapon, 10.1) == 0, "SCATTER has more reach")
	step(true)
	for i in 20:
		step(true)
	check(shots.size() == 1 and body.ammo() == 1, "one barrel per trigger")
	step(false)
	step(true)
	check(shots.size() == 2 and body.reload_ticks == 147 and body.ammo() == 0, "second barrel")
	for i in 147:
		step(false)
	check(not body.reload_ticks and body.ammo() == 2, "2.1 s reload")

func _fang() -> void:
	arm(Guns.FANG)
	check(Guns.price(Guns.FANG) == 275 and f.body.ammo() == 12, "FANG rifle")
	check(Guns.slot(Guns.FANG) == Guns.Slot.PRIMARY and Guns.supports_aim(Guns.FANG), "rifle slot")
	check(Guns.damage(Guns.FANG, 25.0) == 36 and Guns.damage(Guns.FANG, 60.0) < 30, "medium range")
	for i in 36:
		step(true)
	check(shots.size() == 1 and f.body.ammo() == 11, "FANG needs a new tap")
	for i in 11:
		step(false)
		step(true)
		check(shots.size() == i + 2 and f.body.ammo() == 10 - i, "FANG tap %d" % i)
		for wait in 16:
			step(true)
	check(shots.size() == 12, "12 pressed shots at 18-tick intervals")
	for i in 160:
		step(false, i == 2)
	check(f.body.ammo() == 12 and not f.body.reload_ticks, "FANG fresh magazine")
	check(Guns.damage(Guns.FANG, 30) * 3 >= 100 and Guns.cooldown_ticks(Guns.FANG) * 2 < 4 * Guns.PULSE_COOLDOWN, "perfect taps win torso duel")
	check(Guns.cooldown_ticks(Guns.FANG) * 3 > 4 * Guns.PULSE_COOLDOWN, "one miss loses torso duel")

func _whisper() -> void:
	arm(Guns.WHISPER)
	check(Guns.price(Guns.WHISPER) == 250 and f.body.ammo() == 24, "WHISPER receipt")
	for zone in 3:
		var close := Guns.damage(Guns.WHISPER, 18.0, zone)
		check(close == [18, 36, 12][zone] and close == Guns.damage(Guns.WHISPER, 2.0, zone), "flat until 18m")
		check(Guns.damage(Guns.WHISPER, 25.0, zone) < 0.75 * close, "decline after 18m")
		check(Guns.damage(Guns.WHISPER, 32.0, zone) < 0.45 * close and Guns.damage(Guns.WHISPER, 44.0, zone) == 0, "falloff")
	check(Guns.damage(Guns.WHISPER, 19.6) * 6 < 100 and Guns.damage(Guns.WHISPER, 18.0) * 6 >= 100, "extra torso hit beyond the quiet zone")
	for tick in 139:
		step(true)
		check(shots.size() == 1 + tick / 6, "WHISPER sustained fire " + str(tick))
	check(f.body.ammo() == 0, "24 rounds")
	for tick in 124:
		step(false, tick == 9)
	check(f.body.ammo() == 24 and not f.body.reload_ticks, "WHISPER refill")

func _twin() -> void:
	arm(Guns.TWIN)
	check(Guns.price(Guns.TWIN) == 200 and f.body.ammo() == 24 and not f.body.can_aim(), "TWIN dual magazines")
	check(Guns.slot(Guns.TWIN) == Guns.Slot.SIDEARM, "paired pistols replace DART")
	var ends := PackedVector3Array([Vector3.FORWARD])
	for before in range(24, 0, -1):
		var shot := Wire.shot(1, Vector3.ZERO, ends, Guns.TWIN, before)
		var batch := PackedByteArray([Wire.Kind.EVENTS, shot.size()])
		batch.append_array(shot)
		check(Wire.endpoints(shot) == ends and Wire.shot_parity(shot) == before % 2, "barrel parity")
		check(Wire.events(batch) == [shot], "batched shot")
		shot[-1] = 2
		batch[-1] = 2
		check(Wire.endpoints(shot).is_empty() and Wire.events(batch).is_empty(), "invalid barrel side")
		check(Wire.endpoints(shot.slice(0, -1)).is_empty(), "missing barrel side")
		for tick in 5:
			step(true)
		check(f.body.ammo() == before - 1, "paired cadence " + str(before))
	check(shots.size() == 24, "no extra discharge")
	for i in 150:
		step(false, i == 1)
	check(f.body.ammo() == 24, "reload both magazines")

func _run() -> void:
	f = room._create_fighter(1)
	_judge()
	_trident()
	_double()
	_fang()
	_whisper()
	_twin()
	if not failed:
		print("PASS: weapon trigger state, release, loss, cooldown, damage bands and slot ownership")
	quit(int(failed))
