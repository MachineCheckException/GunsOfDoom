extends SceneTree
## FFA listeners share neither targets nor allies. Picking up a gun consumes
## the same authoritative item, even if a human tries it in the same tick.
const Match = preload("res://logic/team_match.gd")
const Gear = Match.FloorGear
const DT := 1.0 / Match.Wire.HZ

class Solo extends Match:
	func _spawn(f: Fighter) -> void:
		f.team = -1
		_start_life(f, f.slot, Vector3(f.slot * 5, 0, 0), 0.0 if f.slot == 0 else PI)
		f.body.equip_fixed(Ballistics.PISTOL)
		f.body.equip_slots()

var room := Solo.new()
var checks := 0
var failures := 0

func _initialize() -> void:
	var world := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var floor_box := BoxShape3D.new()
	floor_box.size = Vector3(40, 1, 40)
	shape.shape = floor_box
	world.position.y = -.5
	world.add_child(shape)
	root.add_child(world)
	root.add_child(room)
	_run.call_deferred()

func _check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		printerr("FAIL SOLO ", why)
		failures += 1

func _run() -> void:
	await physics_frame
	room.configure_bots(2)
	var left := room._create_fighter(-1, 0)
	var other := room._create_fighter(-2, 1)
	var host := room._create_fighter(71, 2)
	var gear := room.ground
	gear.enabled = true
	var loot := gear.place(3, 13, Vector3(.65, .13, 0), room.tick)
	_check(not gear.take_bot(other, loot, room.tick, room._space), "remote pickup")
	_check(not gear.take_bot(host, loot, room.tick, room._space), "human using bot path")
	_check(not gear.take(left, Gear.request(left.life, loot, 0), room.tick, room._space), "bot using network")
	_check(not gear.take_bot(left, loot, room.tick + Gear.LIFETIME, room._space), "expired pickup")
	_check(gear.take_bot(left, loot, room.tick, room._space), "take")
	_check(left.body.weapon == 3 and left.body.ammo() == 13, "weapon or rounds")
	host.body.position = Vector3(.7, 0, 0)
	_check(not gear.take(host, Gear.request(host.life, loot, 0), room.tick, room._space), "double take")
	var replaced := gear.place(1, 24, Vector3(.8, .13, 0), room.tick)
	_check(gear.take_bot(left, replaced, room.tick, room._space), "swap")
	_check(gear.items.size() == 1 and gear.items.values()[0].rounds == 13, "old rounds")
	host.body.position = Vector3(15, 0, 0)
	var brain := room._brains[0]
	left.body.steps.report.call(left.body.position, 6, false, false)
	_check(not brain._heard.is_finite(), "heard self")
	_check(room._brains[1]._heard.is_finite(), "missed enemy steps")
	_check(room._solo.alive.size() == 3 and room._solo.listeners.size() == 2, "roster")
	_check(not brain.pair and room._sides[0].alive.is_empty() and room._sides[1].alive.is_empty(), "false team")
	room.bot_order(0, left.body.position, 50, 20.0, &"hold", other.body.position)
	for i in 45:
		room.tick += 1
		var cmd := room._next_command(left, DT)
		left.body.run_tick(cmd, DT, room._sound)
		_check(brain._focus != left.body, "targeted self")
	_check(brain._focus == other.body, "closest threat")
	room._die(other, left)
	_check(not brain._focus and left.kills == 1, "stale target")
	room._refresh_contacts()
	_check(room._solo.listeners.size() == 1 and room._solo.alive.size() == 2, "stale dead bot")
	for i in 15:
		room.tick += 1
		room._next_command(left, DT)
	_check(brain._focus == host.body, "human as threat")
	room._detach_fighter(host)
	host.body.queue_free()
	room._refresh_contacts()
	_check(room._solo.alive.size() == 1 and not brain._focus, "stale human")
	if not failures:
		print("PASS SOLO BOTS checks=", checks)
	quit(1 if failures else 0)
