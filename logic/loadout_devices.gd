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

func _request(op: int, which: int, item := 0) -> void:
	var data := Packet.knife_request(life, serial, item) if op == Packet.RECLAIM else Packet.request(op, life, serial, which)
	if not pending and not data.is_empty() and owner.arena.send_room_packet(data):
		pending = op
		deadline = owner.ticks + 140

func buy(which: int) -> void:
	if not _current() or which not in owner.armory.devices or which == kind or owner.mode != owner.Mode.ARMORY:
		return
	if which == Gear.KNIFE:
		var active: int = owner.range_session.drill.ordnance.outstanding_knife(0) if owner.range_session.active else view.outstanding_knife(owner.local_slot)
		if active:
			owner.toast("Сначала подберите брошенный нож", 90)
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
		if owner.range_session.use_gear(which) and which == Gear.KNIFE:
			kind = 0
			slot.present(0)
	else:
		_request(Packet.USE, which)

func _can_collect() -> bool:
	if kind or pending or not _current() or owner.mode != owner.Mode.PLAY or owner.connecting:
		return false
	if owner.runner.hp <= 0 or owner.runner.mantle.remaining:
		return false
	return owner.range_session.active or (owner.local_slot >= 0 and
			not (owner.arena.room_state.get("objective", {}).get("frozen", 0) & (1 << owner.local_slot)))

func knife_prompt(action) -> bool:
	if not _can_collect():
		return false
	var practice: bool = owner.range_session.active
	var scene = owner.range_session.projectiles if practice else view
	if not scene or not scene.count():
		return false
	var body = owner.runner
	var id: int = scene.nearest_knife(0 if practice else owner.local_slot, body.position, body.eye(), body.collision_mask)
	if not id:
		return false
	action.present(&"knife", id, "Поднять нож", "Один бросок без доплаты")
	return true

func collect_knife(id: int) -> void:
	if not _can_collect() or id <= 0:
		return
	if owner.range_session.active:
		var range_play = owner.range_session
		var body = owner.runner
		if range_play.drill.ordnance.take_knife(id, 0, body.position, body.eye(),
				range_play._world.direct_space_state, body.collision_mask):
			kind = Gear.KNIFE
			owner.toast("Метательный нож подобран", 63)
	else:
		_request(Packet.RECLAIM, Gear.KNIFE, id)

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
			if data.reason == Packet.RECOVERED and kind == Gear.KNIFE:
				owner.toast("Метательный нож подобран", 63)
			if data.reason == Packet.DECLINED and response:
				if response == Packet.RECLAIM:
					owner.toast("Нож уже забрали или он слишком далеко", 70)
				elif response == Packet.USE and kind in [Gear.BARRIER, Gear.MINE]:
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
