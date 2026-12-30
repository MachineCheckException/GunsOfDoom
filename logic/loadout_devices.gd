extends RefCounted
## Only the owner learns the contents of the utility slot. A reliable SLOT
## message may precede the matching movement snapshot at the start of a life.
const Catalog = preload("res://logic/device_catalog.gd")
const Packet = preload("res://logic/device_wire.gd")
const Gear = Catalog.Gear
const Medkit = preload("res://logic/medkit.gd")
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
var _healing_end := 0
var _practice_wound := false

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
	reset_treatment()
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

func reset_treatment() -> void:
	if _practice_wound and owner.range_session.active:
		owner.runner.hp = 100
		owner.note_time = 0
	_practice_wound = false
	_healing_end = 0
	owner.runner.medkit_until = 0
	if kind == Gear.MEDKIT:
		kind = 0
		slot.present(0)

func blocks_trigger() -> bool:
	return slot.preparing() or ((_healing_end > 0 or (pending == Packet.USE and kind == Gear.MEDKIT)) and _current())

func obscured(a: Vector3, b: Vector3) -> bool:
	if owner.range_session.active:
		var flight = owner.range_session.drill.ordnance
		return flight.flash_left(0) > 0 or flight.obscured(a, b)
	return view.blinded() or view.obscured(a, b)

func _current() -> bool:
	return owner.range_session.active or (owner.friends and owner.online and life > 0 and life == owner.life and serial > 0)

func menu() -> void:
	var available: Array[int] = []
	if _current() and not _healing_end:
		available = Catalog.available(owner.arena.room_state.get("rules", {}), owner.range_session.active)
	owner.armory.devices = available
	owner.armory.device = kind if _current() else 0

func _request(op: int, which: int, item := 0) -> void:
	var data := Packet.knife_request(life, serial, item) if op == Packet.RECLAIM else Packet.request(op, life, serial, which)
	if not pending and not data.is_empty() and owner.arena.send_room_packet(data):
		pending = op
		deadline = owner.ticks + 140

func buy(which: int) -> void:
	if not _current() or _healing_end or which not in owner.armory.devices or which == kind or owner.mode != owner.Mode.ARMORY:
		return
	if which == Gear.KNIFE:
		var active: int = owner.range_session.drill.ordnance.outstanding_knife(0) if owner.range_session.active else view.outstanding_knife(owner.local_slot)
		if active:
			owner.toast("Сначала подберите брошенный нож", 90)
			return
	if owner.range_session.active:
		if _practice_wound:
			reset_treatment()
		kind = which
		owner._close_armory()
		if which == Gear.MEDKIT:
			# There is no incoming damage at the private range. This drill
			# is opt-in and never edits an online character's health.
			_practice_wound = true
			owner.runner.hp = 100 - Medkit.AMOUNT
			owner.toast("Тир · учебное ранение · %d HP" % owner.runner.hp, Medkit.TICKS)
	else:
		_request(Packet.BUY, which)

func use(which: int) -> void:
	if not _current() or kind != which or owner.mode != owner.Mode.PLAY or owner.runner.hp <= 0:
		return
	if which == Gear.MEDKIT:
		if owner.runner.hp >= 100:
			owner.toast("Здоровье полное", 63)
			return
		if owner.range_session.active:
			if Medkit.begin(owner.runner, owner.ticks):
				kind = 0
				_heal_status(Packet.HEALING, Medkit.TICKS)
			return
	if owner.range_session.active:
		if owner.range_session.use_gear(which) and which == Gear.KNIFE:
			kind = 0
			slot.present(0)
	else:
		_request(Packet.USE, which)

func _can_collect() -> bool:
	if kind or pending or _healing_end or not _current() or owner.mode != owner.Mode.PLAY or owner.connecting:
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

func _heal_status(reason: int, ticks: int) -> void:
	if reason == Packet.HEALING and ticks > 0:
		_healing_end = owner.ticks + ticks
		owner.toast("Лечение · без стрельбы", ticks)
	elif reason != Packet.DECLINED:
		if _healing_end:
			var complete := "Лечение завершено · 100 HP" if _practice_wound else "Лечение завершено"
			owner.toast("Лечение прервано" if reason == Packet.INTERRUPTED else complete, 63)
		_healing_end = 0
		if reason == Packet.CURRENT:
			_practice_wound = false
	if _current():
		owner.runner.medkit_until = _healing_end

func receive(data: Dictionary) -> void:
	match data.op:
		Packet.SLOT:
			var response := pending
			pending = 0
			if life != data.life:
				_healing_end = 0
			life = data.life
			kind = data.kind
			serial = data.serial
			_heal_status(data.reason, data.ticks)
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
	if _healing_end and _current():
		if owner.range_session.active:
			var result := Medkit.advance(owner.runner, owner.ticks)
			if result != Packet.HEALING:
				_heal_status(result, 0)
		if _healing_end and owner.runner.hp > 0 and owner.mode == owner.Mode.PLAY:
			# SLOT can beat the first movement snapshot on a return. Reapply
			# the local firing restriction once the life matches. The client
			# never grants health when this display timer expires.
			owner.runner.medkit_until = _healing_end
			slot.present(Gear.MEDKIT, 0, false, 1.0 - float(_healing_end - owner.ticks) / Medkit.TICKS)
			return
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
