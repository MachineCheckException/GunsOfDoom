extends RefCounted
## Only the owner learns the contents of the utility slot. A reliable SLOT
## message may precede the matching movement snapshot at the start of a life.
const Catalog = preload("res://logic/device_catalog.gd")
const Packet = preload("res://logic/device_wire.gd")
const Gear = Catalog.Gear
const PLACEMENT_DENIED := "Здесь нельзя установить"
var field := preload("res://logic/room_field.gd").new()
var view := preload("res://logic/ordnance_view.gd").new()
var roam := Gear.new()
var slot := preload("res://logic/gear_slot.gd").new()
var owner
var kind := 0
var serial := 0
var life := 0
var pending := 0
var deadline := 0

func bind(run, layer: CanvasLayer) -> void:
	owner = run
	run.add_child(view)
	run.add_child(field)
	view.bind(run.sound, run.runner.camera, layer)
	layer.add_child(slot)
	slot.bind(run.mobile, run.touch, view)
	slot.used.connect(use)
	run.armory.device_selected.connect(buy)
	run.arena.device_received.connect(receive)
	roam.event.connect(view.show_event)
	run.assist.obscured = obscured

func clear() -> void:
	roam.reset()
	kind = 0
	serial = 0
	life = 0
	pending = 0
	slot.present(0)
	slot.placement(null, null)
	field.leave(owner.runner)
	slot.bind(owner.mobile, owner.touch, view)
	view.clear()

func practice() -> void:
	slot.bind(owner.mobile, owner.touch, owner.range_session.flight_view())

func obscured(a: Vector3, b: Vector3) -> bool:
	if owner.range_session.active:
		var flight = owner.range_session.drill.ordnance
		return flight.flash_left(0) > 0 or flight.obscured(a, b)
	return view.blinded() or view.obscured(a, b)

func _current() -> bool:
	return owner.range_session.active or (owner.friends and owner.online and life > 0 and life == owner.life and serial > 0)

func menu() -> void:
	var available: Array[int] = []
	if _current():
		available = Catalog.available(owner.arena.room_state.get("rules", {}), owner.range_session.active)
	owner.armory.devices = available
	owner.armory.device = kind if _current() else 0

func _request(op: int, which: int) -> void:
	if not pending and owner.arena.send_room_packet(Packet.request(op, life, serial, which)):
		pending = op
		deadline = owner.ticks + 140

func buy(which: int) -> void:
	if not _current() or which not in owner.armory.devices or which == kind or owner.mode != owner.Mode.ARMORY:
		return
	if owner.range_session.active:
		kind = which
		owner._close_armory()
	else:
		_request(Packet.BUY, which)

func use(which: int) -> void:
	if not _current() or kind != which or owner.mode != owner.Mode.PLAY or owner.runner.hp <= 0:
		return
	if owner.range_session.active:
		owner.range_session.use_gear(which)
	else:
		_request(Packet.USE, which)

func receive(data: Dictionary) -> void:
	match data.op:
		Packet.SLOT:
			var response := pending
			pending = 0
			life = data.life
			kind = data.kind
			serial = data.serial
			if data.reason == Packet.PURCHASED and response == Packet.BUY:
				owner._close_armory()
			if data.reason == Packet.DECLINED and response:
				if response == Packet.USE and kind in [Gear.BARRIER, Gear.MINE]:
					owner.toast(PLACEMENT_DENIED, 70)
				else:
					owner.toast("Сейчас недоступно", 63)
		Packet.BLIND:
			view.flash(data.ticks)
		Packet.SYNC:
			field.restore(data.records, view)
		Packet.EVENT:
			if data.records[0].kind in [Gear.BARRIER, Gear.MINE]:
				field.apply(data.records[0])
			else:
				view.show_event(data.records[0])

func tick(delta: float) -> void:
	if roam.active():
		roam.step(owner.get_world_3d().direct_space_state, owner.runner.collision_mask, {})
	if view.active():
		view.tick(delta)
	if pending and owner.ticks > deadline:
		pending = 0
		owner.toast("Сервер не подтвердил действие", 70)
	if not kind or not _current() or owner.runner.hp <= 0 or owner.mode != owner.Mode.PLAY:
		if slot.kind:
			slot.present(0)
		return
	var body = owner.runner
	var blocked: bool = owner.local_slot >= 0 and owner.arena.room_state.get("objective", {}).get("frozen", 0) & (1 << owner.local_slot)
	slot.present(kind, 1, not (pending or blocked or body.reload_ticks or body.cooldown or body.swap or body.salvo or body.mantle.remaining))

func preview() -> void:
	if not slot.preparing():
		return
	if owner.note == PLACEMENT_DENIED:
		owner.note_time = 0
	var body = owner.runner
	var space: PhysicsDirectSpaceState3D = owner.range_session._world.direct_space_state if owner.range_session.active else owner.world
	slot.preview(body.eye(), -body.camera.global_basis.z, space, body.collision_mask)
