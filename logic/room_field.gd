extends "res://logic/field_devices.gd"
## A room owns one authoritative field and each client owns a replica.
## Never add this mask to the arena itself: quick matches share its World3D.
const Layout = preload("res://logic/arena_layout.gd")
const Bases = preload("res://logic/team_spawns.gd")
const Solo = preload("res://logic/net_spawns.gd")
const Lab = preload("res://logic/arena_lab.gd")
const Catalog = preload("res://logic/device_catalog.gd")
const Rules = Catalog.Rules
const Packet = preload("res://logic/device_wire.gd")

var _obstacle := KinematicCollision3D.new()
var _previous_mask := 0
var _plates := 0

func _mount(d: Device, silent: bool) -> void:
	super._mount(d,silent)
	if d.kind == MINE:
		_plates += 1

func _unmount(d: Device) -> void:
	if d.kind == MINE:
		_plates -= 1
	super._unmount(d)

# Cover ages without any actor data. Mines start using the targets on
# the exact tick when the last step of their arming delay elapses.
func needs_targets() -> bool:
	if _plates:
		for id: int in _live:
			if _live[id].kind == MINE and _live[id].ticks <= 2:
				return true
	return false

static func spawns(layout: Layout, rules: Dictionary) -> PackedVector3Array:
	var points := PackedVector3Array()
	if layout.arena == Layout.FULL:
		if rules.mode == Rules.FFA:
			for i in Solo.POINTS.size():
				points.append(Solo.feet(i))
		else:
			for side in 2:
				for i in Bases.POINTS[side].size():
					points.append(Bases.feet(side,i))
	else:
		for i in Layout.DATA[layout.arena].SPAWNS.size():
			points.append(layout.feet(i))
		if Rules.scenario(rules) == Rules.SURVIVAL:
			for p: Vector3 in Lab.DEFENDERS:
				points.append(p)
			for gate: Array in Lab.WAVES:
				for p: Vector3 in gate:
					points.append(p)
	return points

func start(layout: Layout, rules: Dictionary, draw: bool) -> int:
	var mask := Layout.mask(layout.arena) | PRIVATE_LAYER
	configure(mask,draw,spawns(layout,rules),Rules.scenario(rules) == Rules.SURVIVAL,PRIVATE_LAYER)
	return mask

func host(room, devices) -> void:
	room.add_child(self)
	room._shot_ray.collision_mask = start(room.layout,room.rules,false)
	room._cover_hit = devices.hit
	event.connect(_deliver)
	damage.connect(devices._impact)

func stop() -> void:
	var room = get_parent()
	room._shot_ray.collision_mask &= ~PRIVATE_LAYER
	room._cover_hit = Callable()
	reset()
	room.remove_child(self)
	queue_free()

func _deliver(record: Dictionary) -> void:
	var room = get_parent()
	for peer: int in room.members:
		if peer <= 0 or not room.fighters.has(peer):
			continue
		var row := for_team(record,room.fighters[peer].team)
		if not row.is_empty():
			room.device_packet.emit(peer,Packet.event(row))

func place(f, dir: Vector3, item: int, boxes: Dictionary) -> bool:
	if not boxes.has(f.slot) or absf(f.body.velocity.y) > .15:
		return false
	return deploy(item,f.slot,f.team,boxes[f.slot],dir,boxes)

# Route graphs deliberately never learn the live locations of devices. Change
# only movement, and only when a normal body sweep actually meets the panel.
func steer(body: Runner, cmd) -> void:
	if count() == _plates or body.mantle.remaining or cmd.move.is_zero_approx():
		return
	var facing := Vector2.from_angle(body.yaw + cmd.look.x)
	var wish: Vector2 = cmd.move.rotated(body.yaw + cmd.look.x).normalized()
	if not body.test_move(body.global_transform,Vector3(wish.x,0,wish.y)*.72,_obstacle):
		return
	var id: int = _by_body.get(_obstacle.get_collider_rid(),0)
	if not id or _live[id].kind != BARRIER:
		return
	# Follow the local contact tangent. Resolve the turn relative to the
	# panel centre, keeping the same turn as the contact rounds a corner.
	var away := body.position - _live[id].pos
	var normal := _obstacle.get_normal()
	var side := -1.0 if Vector2(away.x,away.z).cross(wish) < 0 else 1.0
	var lateral := Vector2(-normal.z,normal.x).normalized()*side
	cmd.move = Vector2(facing.dot(lateral),facing.cross(lateral)) * cmd.move.length()
	cmd.jump = false

func join(run, rules: Dictionary, slot) -> void:
	if Gear.BARRIER not in Catalog.available(rules):
		return
	_previous_mask = run.runner.collision_mask
	sound = run.sound
	run.runner.world_mask(start(run.layout,rules,true))
	slot.placement(self,run.runner)

func leave(body: Runner) -> void:
	if not _previous_mask:
		return
	body.world_mask(_previous_mask)
	_previous_mask = 0
	configure(0,false,PackedVector3Array())

func mask(arena: int) -> int:
	return Layout.mask(arena) | _layer

func restore(rows: Array, view) -> void:
	# Moving and placed equipment have independent ids, even on one SYNC.
	var fixed: Array[Dictionary] = []
	var flying: Array[Dictionary] = []
	for row: Dictionary in rows:
		if row.kind in [BARRIER,MINE]:
			fixed.append(row)
		else:
			flying.append(row)
	if sync(fixed):
		view.sync(flying)
