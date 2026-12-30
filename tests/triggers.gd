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

func _run() -> void:
	f = room._create_fighter(1)
	_judge()
	if not failed:
		print("PASS: weapon trigger state, release, loss, cooldown, damage bands and slot ownership")
	quit(int(failed))
