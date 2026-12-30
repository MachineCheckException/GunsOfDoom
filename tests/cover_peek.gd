extends "res://tests/blade.gd"
## Use a solid corner at eye level. Both sides in the shot below are real
## match bodies, including the network history used for rewind.
const Wire = Arena.Wire
const Batch = Arena.InputWindow
const Frame = Batch.Frame
const Cmd = Arena.Command
const Runner = Arena.Runner
const Zones = Arena.HitZones
const Rival = preload("res://logic/rival.gd")
const START := Vector3(0, 60, 0)
var checks := 0

func _check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		printerr("FAIL peek ", why)
		failed = true

func _inputs() -> void:
	var writer := Batch.new()
	var reader := Batch.new()
	var cmd := Cmd.new()
	cmd.move = Vector2(0, 0.4)
	cmd.aim = true
	for i in Batch.WINDOW:
		cmd.peek = bool(i % 2)
		a.body.weapon = Guns.WHISPER if i % 3 == 0 else Guns.PISTOL
		writer.push(cmd, a.body, i + 1, true)
		var legacy := Wire.input_frame(cmd, a.body, i + 1, true)
		var got := Wire.decode_input(legacy, 0, true)
		_check(got and got.peek == cmd.peek and got.switch_to == a.body.weapon, "single")
		legacy[21] |= 128
		legacy[0] &= 127
		_check(not Wire.decode_input(legacy, 0, true), "requires aim")
		legacy[21] = 4
		_check(not Wire.decode_input(legacy, 0, true), "reserved bits")
	var encoded := writer.encode(1, 6)
	_check(encoded[13] == 198 and encoded[14] == 9 and encoded[15] == 42, "independent masks")
	_check(reader.unpack(encoded, 6, true) == 6, "decode redundant batch")
	for i in Batch.WINDOW:
		var copy := reader.command(i)
		_check(copy.peek == bool(i % 2) and copy.aim, "intent differs on repeated controls")
		_check(copy.switch_to == (Guns.WHISPER if i % 3 == 0 else Guns.PISTOL), "weapon independent")
	_check(reader.unpack(encoded, 6, false) == 0, "no aim capability")
	for i in encoded.size():
		_check(reader.unpack(encoded.slice(0, i), 6, true) == 0, "short controls")
	for value in [0, 64, 255]:
		var bad := encoded.duplicate()
		bad[15] = value
		_check(reader.unpack(bad, 6, true) == 0, "invalid mask")
	encoded[15] |= 1
	encoded[17] &= 127
	_check(reader.unpack(encoded, 6, true) == 0, "peeking during hip fire")
	writer.clear()
	cmd.peek = false
	writer.push(cmd, a.body, 1, true)
	_check(writer.encode(1, 1).size() == Batch.HEADER + Batch.STRIDE, "default cost")

func _samples() -> void:
	var actor := Rival.new()
	root.add_child(actor)
	a.body.reset_inventory(true)
	a.body.weapon = Guns.WHISPER
	var last := Vector3.ZERO
	for amount in [0, 1, 2, 3, -1, -2, -3]:
		a.body.peek.level = amount
		room.tick += 2
		for yaw in [0.0, PI * 0.5]:
			a.body.yaw = yaw
			a.body.update_camera()
			var expected := Runner.Peek.offset(yaw, amount)
			_check(a.body.shot_origin().distance_to(a.body.camera.global_position) < 0.0005, "camera vs shot")
			var full := Wire.players(Wire.state(room.tick, [a]))
			var compact := Frame.players(Frame.encode(room.tick, [a], []))
			if not full or not compact:
				_check(false, "encoded state")
				continue
			_check(full[0].peek == amount and compact[0].peek == amount, "both layouts")
			actor.sync(compact[0], -1)
			actor._remote.advance(0.0)
			actor._pose(Vector3.ZERO, yaw, 0, DT)
			_check(actor.peek_shift().distance_to(expected) < 0.001, "observer shift")
			var side := Runner.Peek.offset(yaw, 1).normalized()
			var actual := (actor._head.to_global(Vector3(0, .071, 0)) - actor.global_position).dot(side)
			_check(absf(actual - 0.08 * amount) < 0.021, "visible head %d at %.3f" % [amount, actual])
			actor.clear()
		last = a.body.peek_shift()
	var invalid := a.body.extra_gear() | Runner.Peek.BITS
	_check(not Wire.valid_gear(a.body.gear(), 0, a.body.weapon, false, invalid), "invalid snapshot code")
	actor.free()
	a.body.clear_aim()
	_check(last.length() > 0.23 and not a.body.peek.level, "clear aim")

func _volumes() -> void:
	var box := Vector4(0, 0, 0, Runner.STANDING)
	var shift := Vector3(0, 0, 0.24)
	for side in [1.0, -1.0]:
		var offset: Vector3 = shift * side
		var head := Vector3(-3, 1.60, 0) + offset
		_check(Zones.intersect(head, Vector3.RIGHT, box).x < 0.0, "unexposed head")
		var hit := Zones.intersect(head, Vector3.RIGHT, box, offset)
		_check(hit.y == Zones.HEAD and is_equal_approx(hit.x, 3.0 - Zones.HEAD_RADIUS), "exposed head")
		_check(Zones.intersect(Vector3(-3, 1.60, 0), Vector3.RIGHT, box, offset).x < 0, "original spot cleared")
		var knee := Vector3(-3, 0.29, 0)
		_check(Zones.intersect(knee, Vector3.RIGHT, box, offset) == Zones.intersect(knee, Vector3.RIGHT, box), "legs planted")
		var high := Zones.intersect(Vector3.UP * 3 + offset, Vector3.DOWN, box, offset)
		_check(high.y == Zones.HEAD and is_equal_approx(high.x, 3 - Runner.STANDING), "vertical")
		var cross := Vector3(0, 1.4, 0) + offset - Vector3(-3, .15, 0)
		_check(Zones.intersect(Vector3(-3, .15, 0), cross.normalized(), box, offset).x > 0.0, "waist crossing")

func _run() -> void:
	_box(START + Vector3.DOWN * 0.5, Vector3(40, 1, 40))
	_box(START + Vector3(0.91, 1.05, -0.9), Vector3(0.15, 2.1, 2))
	await physics_frame
	a = room._create_fighter(1)
	b = room._create_fighter(2)
	room._start_life(a, 0, START, 0.0)
	_inputs()
	_samples()
	_volumes()
	room._start_life(a, 0, START, 0.0)
	room._start_life(b, 1, START + Vector3(4.0, 0, 0.24), PI)
	a.body.aim_rules = true
	for i in 6:
		a.body.run_tick(Cmd.new(), DT, room._sound)
	var cmd := Cmd.new()
	cmd.aim = true
	cmd.peek = true
	cmd.move.y = 0.4
	for i in 11:
		a.body.run_tick(cmd, DT, room._sound)
		_check(a.body.peek.level == mini(3, floori((i + 1) / 3.0)), "progression %d was %d" % [i, a.body.peek.level])
	_check(a.body.position.distance_to(START) < 0.01, "feet stay put")
	room.tick += 25
	var earlier := room.tick - Arena.VISUAL_DELAY
	a.history.record(earlier, a.body.position, false, a.body.peek_shift())
	a.body.run_tick(Cmd.new(), DT, room._sound)
	a.history.record(room.tick, a.body.position, false, a.body.peek_shift())
	_check(a.body.peek.level == 0 and a.history.shift_at(earlier, room.tick).z > 0.23, "left cover since the shot")
	b.view_tick = room.tick
	b.body.pitch = 0.0
	room._fire(b, [a, b])
	_check(a.body.hp < 100, "rewound exposed shoulder or head can be hit")
	a.body.reset(START)
	a.body.aim_rules = true
	for i in 5:
		a.body.run_tick(Cmd.new(), DT, room._sound)
	cmd.move.y = -0.4
	_check(not a.body.peek.update(a.body, cmd, true), "wrong side")
	cmd.move.y = 0.4
	for prop in ["jump", "crouch", "reload", "sprint"]:
		cmd.set(prop, true)
		_check(not a.body.peek.update(a.body, cmd, true), prop)
		cmd.set(prop, false)
	_check(not a.body.peek.update(a.body, cmd, false), "air")
	_box(START + Vector3(0, 1.57, 0.15), Vector3(0.17, 0.7, 0.07))
	await physics_frame
	_check(not a.body.peek.update(a.body, cmd, true), "cannot pass through side wall")
	if not failed:
		print("PASS cover peek ", checks, " checks of input, edge physics, snapshots, both avatars and rewind")
	quit(int(failed))
