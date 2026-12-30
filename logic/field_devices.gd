extends Node3D
## Static equipment shares Ordnance's team and damage convention. Only the
## server places, arms and destroys devices. A replica has no damage clock.
const Gear = preload("res://logic/ordnance.gd")
const Runner = preload("res://logic/runner.gd")
const MINE := Gear.MINE
const MINE_HP := 20
const MINE_ARM := 105
const MINE_RADIUS := .245
const MINE_HEIGHT := .14
const MINE_OFFSET := 1.45
const SPAWN_GAP := 2.4
const PRIVATE_LAYER := 1 << 16
const HISTORY := 128
signal damage(owner: int, victim: int, amount: int, zone: int, at: Vector3, kind: int, id: int)
signal event(record: Dictionary)

class Device:
	var id := 0
	var kind := 0
	var owner := -1
	var team := -1
	var pos := Vector3.ZERO
	var facing := Vector3.FORWARD
	var hp := 0
	var ticks := 0
	var body: StaticBody3D
	var model

	func record(op: int) -> Dictionary:
		# owner and team are server-only. Clients see anonymous geometry.
		return {"id":id, "kind":kind, "op":op, "owner":owner, "team":team,
				"pos":pos, "vel":Vector3(facing.x,hp,facing.z), "ticks":ticks}

var sound
var _mines := Gear.new()
var _live: Dictionary[int, Device] = {}
var _retired: Dictionary[int, bool] = {}
var _by_body: Dictionary[RID, int] = {}
var _spawns := PackedVector3Array()
var _ray := PhysicsRayQueryParameters3D.new()
var _volume := PhysicsShapeQueryParameters3D.new()
var _draw := false
var _coop := false
var _mask := 0
var _layer := 0
var _next := 0

func _init() -> void:
	_mines.damage.connect(damage.emit)

func configure(mask: int, draw: bool, spawns: PackedVector3Array, cooperative := false, layer := 0) -> void:
	reset()
	_mask = mask
	_draw = draw
	_coop = cooperative
	_spawns = spawns.duplicate()
	_ray.collision_mask = mask
	_volume.collision_mask = mask
	# All three match types share Dust's bit 1. A panel must never turn
	# solid for a runner in another room in that same physics world.
	_layer = layer if layer != 0 else (PRIVATE_LAYER if mask & PRIVATE_LAYER else mask & ~1)
	if _layer <= 1 or _layer & (_layer - 1) or not _layer & mask:
		_layer = 0

func active() -> bool:
	return not _live.is_empty()

func count() -> int:
	return _live.size()

func reset() -> void:
	for d: Device in _live.values():
		_unmount(d)
	# Remaining children are short-lived impact effects.
	for burst in get_children():
		remove_child(burst)
		burst.queue_free()
	_retired.clear()
	_mines.reset()

func forget(slot: int) -> void:
	if slot < 0:
		return
	for d: Device in _live.values():
		if d.owner == slot:
			_finish(d, Gear.CLEAR)

func can_deploy(kind: int, slot: int) -> bool:
	if not _layer or slot < 0 or count() >= Gear.CAP or kind != MINE or not _coop:
		return false
	for id: int in _live:
		var d := _live[id]
		if d.kind == kind and d.owner == slot:
			return false
	return true

func _floor(space: PhysicsDirectSpaceState3D, at: Vector3) -> Vector3:
	_ray.from = at + Vector3.UP * .38
	_ray.to = at - Vector3.UP * .28
	var ground := space.intersect_ray(_ray)
	if ground.is_empty() or ground.normal.y < .99 or absf(ground.position.y - at.y) > .075:
		return Vector3.INF
	return ground.position

func _allowed(at: Vector3, boxes: Dictionary) -> bool:
	for p in _spawns:
		if p.distance_squared_to(at) < SPAWN_GAP * SPAWN_GAP:
			return false
	var gap := MINE_RADIUS + Runner.RADIUS + .08
	for b: Vector4 in boxes.values():
		if b.y > at.y + Runner.STANDING or b.y + b.w < at.y:
			continue
		if Vector2(b.x - at.x,b.z - at.z).length_squared() < gap*gap:
			return false
	for other: Device in _live.values():
		if other.pos.distance_squared_to(at) < 1:
			return false
	return true

func _clear_mine(space: PhysicsDirectSpaceState3D, at: Vector3) -> bool:
	# Leave standing-room above the plate. A view through a low opening
	# alone must not permit placement where no runner could stand.
	var hull := CylinderShape3D.new()
	hull.radius = Runner.RADIUS + .035
	hull.height = Runner.STANDING
	_volume.shape = hull
	_volume.transform = Transform3D(Basis.IDENTITY,at + Vector3.UP * (.02 + hull.height*.5))
	if not space.intersect_shape(_volume,1).is_empty():
		return false
	for i in 8:
		var p := at + Vector3.RIGHT.rotated(Vector3.UP, i*TAU/8) * MINE_RADIUS
		if p.distance_squared_to(_floor(space,p)) > .0004:
			return false
	return true

func candidate(kind: int, box: Vector4, dir: Vector3, boxes: Dictionary) -> Vector3:
	if not is_inside_tree() or not _layer or kind != MINE or not _coop:
		return Vector3.INF
	if not box.is_finite() or not dir.is_finite() or box.w < Runner.CROUCHED or box.w > Runner.STANDING + .01:
		return Vector3.INF
	var front := Vector3(dir.x,0,dir.z).normalized()
	if front.is_zero_approx():
		return Vector3.INF
	var feet := Vector3(box.x,box.y,box.z)
	var space := get_world_3d().direct_space_state
	var at := _floor(space,feet + front*MINE_OFFSET)
	for fraction: float in [0,.25,.5,.75]:
		if not _floor(space,feet + front*MINE_OFFSET*fraction).is_finite():
			return Vector3.INF
	if not at.is_finite() or not _allowed(at,boxes):
		return Vector3.INF
	# Both a hand-level line of sight and a walkable approach must be
	# available. A thin wall, slit or ledge cannot extend the placement.
	for h: float in [.21, box.w * .83]:
		_ray.from = feet + Vector3.UP*h
		_ray.to = at + Vector3.UP*.1
		if not space.intersect_ray(_ray).is_empty():
			return Vector3.INF
	if not _clear_mine(space,at):
		return Vector3.INF
	var path := CylinderShape3D.new()
	path.radius = Runner.RADIUS
	path.height = box.w
	_volume.shape = path
	_volume.transform = Transform3D(Basis.IDENTITY,feet + Vector3.UP*(.02 + path.height*.5))
	_volume.motion = at - feet
	var passable := space.cast_motion(_volume)[0] >= 1
	_volume.motion = Vector3.ZERO
	return at if passable else Vector3.INF

func deploy(kind: int, slot: int, team: int, box: Vector4, dir: Vector3, boxes: Dictionary) -> bool:
	if not can_deploy(kind,slot) or team < 0:
		return false
	var at := candidate(kind,box,dir,boxes)
	if not at.is_finite():
		return false
	_next = 1 + _next % 65535
	while _live.has(_next) or _retired.has(_next):
		_next = 1 + _next % 65535
	var d := Device.new()
	d.id = _next
	d.kind = kind
	d.owner = slot
	d.team = team
	d.pos = at
	d.facing = Vector3(dir.x,0,dir.z).normalized()
	d.hp = MINE_HP
	d.ticks = MINE_ARM + 1
	_mount(d, false)
	event.emit(d.record(Gear.FIELD))
	return true

func _shape(_kind: int) -> Shape3D:
	var plate := CylinderShape3D.new()
	plate.radius = MINE_RADIUS
	plate.height = MINE_HEIGHT
	return plate

func _mount(d: Device, silent: bool) -> void:
	d.body = StaticBody3D.new()
	d.body.name = "Device%d" % d.id
	d.body.collision_layer = _layer
	d.body.collision_mask = 0
	d.body.position = d.pos
	d.body.basis = Basis.looking_at(d.facing)
	var hull := CollisionShape3D.new()
	hull.shape = _shape(d.kind)
	hull.position.y = MINE_HEIGHT * .5
	d.body.add_child(hull)
	_live[d.id] = d
	_by_body[d.body.get_rid()] = d.id
	if _draw:
		d.model = load("res://logic/device_visual.gd").new()
		d.body.add_child(d.model)
	add_child(d.body)
	if d.model:
		d.model.build(d.kind,d.ticks,d.hp,sound if not silent else null)

func _unmount(d: Device) -> void:
	_live.erase(d.id)
	_by_body.erase(d.body.get_rid())
	# Release immediately, including when a reconnect replaces stale state
	# within a single frame. Deferred removal leaves a one-frame ghost wall.
	remove_child(d.body)
	d.body.queue_free()

func _finish(d: Device, op: int) -> void:
	if not _live.has(d.id):
		return
	d.ticks = 0
	if d.model:
		d.model.finish(op,d.id,d.pos,d.hp,sound)
	_unmount(d)
	if d.owner >= 0:
		event.emit(d.record(op))

func _refresh(d: Device) -> void:
	if d.model:
		d.model.update_status(d.ticks,d.hp)
	if d.owner >= 0:
		event.emit(d.record(Gear.FIELD))

func hit(contact: Dictionary, power: int) -> bool:
	var rid: RID = contact.get("rid",RID())
	if power <= 0 or not _by_body.has(rid):
		return false
	var d := _live[_by_body[rid]]
	if d.owner < 0:
		return false
	d.hp = maxi(0,d.hp - power)
	if d.hp == 0:
		_finish(d, Gear.CLEAR)
	else:
		_refresh(d)
	return true

func step(boxes: Dictionary, teams: Dictionary) -> void:
	if not active():
		return
	var space := get_world_3d().direct_space_state
	for d: Device in _live.values():
		if not _live.has(d.id) or d.owner < 0:
			continue
		if d.ticks > 1:
			d.ticks -= 1
			if d.ticks > 1:
				continue
			_refresh(d)
		var sensor := d.pos + Vector3.UP * (MINE_HEIGHT + .02)
		if _mines.trip_mine(space,_mask,d.owner,d.team,d.id,sensor,boxes,teams):
			_finish(d,Gear.END)

static func for_team(row: Dictionary, team: int) -> Dictionary:
	if row.get("kind",0) != MINE or team < 0 or row.get("team",-1) != team:
		return {}
	return {"id":row.id,"kind":row.kind,"op":row.op,"owner":-1,
			"pos":row.pos,"vel":row.vel,"ticks":row.ticks}

func snapshot(team := -1) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for id: int in _live:
		var packet := for_team(_live[id].record(Gear.FIELD),team)
		if not packet.is_empty():
			out.append(packet)
	return out

func _valid(row: Dictionary) -> bool:
	if not _layer or not _coop or row.get("kind",0) != MINE:
		return false
	for key in ["id","op","ticks"]:
		if typeof(row.get(key)) != TYPE_INT:
			return false
	if row.id <= 0 or row.id > 65535 or row.op not in [Gear.FIELD,Gear.CLEAR,Gear.END]:
		return false
	if typeof(row.get("pos")) != TYPE_VECTOR3 or typeof(row.get("vel")) != TYPE_VECTOR3:
		return false
	var at: Vector3 = row.pos
	var vel: Vector3 = row.vel
	if not at.is_finite() or at.length_squared() > 250*250 or not vel.is_finite():
		return false
	if absf(Vector2(vel.x,vel.z).length_squared() - 1) > .04:
		return false
	if vel.y != roundf(vel.y) or vel.y < 0 or vel.y > MINE_HP:
		return false
	if row.op != Gear.FIELD:
		return row.ticks == 0
	return vel.y > 0 and row.ticks > 0 and row.ticks <= MINE_ARM + 1

func _remember(id: int) -> void:
	_retired[id] = true
	if _retired.size() > HISTORY:
		_retired.erase(_retired.keys()[0])

func apply(row: Dictionary) -> bool:
	return _valid(row) and _apply(row,false)

func _same_pose(d: Device, row: Dictionary) -> bool:
	var facing := Vector3(row.vel.x,0,row.vel.z).normalized()
	return d.kind == row.kind and d.pos.distance_squared_to(row.pos) <= .0004 and d.facing.dot(facing) >= .999

func _apply(row: Dictionary, silent: bool) -> bool:
	var id: int = row.id
	if _retired.has(id):
		return false
	var d: Device = _live.get(id)
	if d and (d.owner >= 0 or not _same_pose(d,row)):
		return false
	if row.op != Gear.FIELD:
		_remember(id)
		if d:
			d.hp = int(row.vel.y)
			_finish(d,row.op)
		return true
	if d:
		d.hp = mini(d.hp,int(row.vel.y))
		d.ticks = mini(d.ticks,row.ticks)
		_refresh(d)
		return true
	if count() >= Gear.CAP:
		return false
	d = Device.new()
	d.id = id
	d.kind = row.kind
	d.pos = row.pos
	d.facing = Vector3(row.vel.x,0,row.vel.z).normalized()
	d.hp = int(row.vel.y)
	d.ticks = row.ticks
	_mount(d,silent)
	return true

func sync(rows: Array) -> bool:
	# Validate the complete replacement before touching the current world.
	var seen := {}
	if rows.size() > Gear.CAP:
		return false
	for row in rows:
		if not row is Dictionary or not _valid(row) or row.op != Gear.FIELD or seen.has(row.id):
			return false
		seen[row.id] = true
	for d: Device in _live.values():
		if d.owner >= 0:
			return false
	for d: Device in _live.values():
		if not seen.has(d.id):
			_unmount(d)
			_remember(d.id)
	for row: Dictionary in rows:
		var old: Device = _live.get(row.id)
		if old and not _same_pose(old,row):
			_unmount(old)
		_retired.erase(row.id)
		_apply(row,true)
	return true
