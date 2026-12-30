extends "res://tests/device_client.gd"
## Purchases, held placement, cancellation, denial and damage use actual ENet
## commands. Only the fixture poses and the results transition are staged.
const Field = preload("res://logic/room_field.gd")
const Layout = Field.Layout
const LAYER := Field.PRIVATE_LAYER
const AT := Vector3(-6.35,.005,0)

func _client_room() -> void:
	var space := _space()
	space.add_child(server)
	space.add_child(finder)
	_check(server.listen(HOST,PORT) == OK and finder.advertise(PORT,HOST,DISCOVERY) == OK,"bind")
	a = _client(true)
	b = _client()
	await _wait(5)
	await _enter(a,"Пламя")
	await _enter(b,"Стриж")

func _ready_both() -> void:
	await _lobby(b,"primary")
	await _lobby(a,"primary")
	await _wait(234)
	_check(a.online and b.online and (not server.party.devices or a.equipment.life == a.life),"live clients")

func _choose(which: int) -> void:
	a.open_armory()
	_check(a.mode == Run.Mode.ARMORY and which in a.armory.devices,"offered")
	_key(a,KEY_TAB)
	await _wait(3)
	var box := a.armory.device_button(which)
	box.position += (a.armory.size/2.0).round()
	_tap(a,box)
	await _wait(24)
	_check(a.mode == Run.Mode.PLAY and a.equipment.kind == which and a.equipment.slot.visible,"bought")
	_check(not b.equipment.kind,"private slot")

func _stage(game: Run, point: Vector3, pitch: float, yaw := PI) -> void:
	var f := server.party.fighters[game.arena._peer.get_unique_id()]
	for actor: Run.Runner in [f.body,game.runner]:
		actor.reset(point)
		actor.yaw = yaw
		actor.pitch = pitch
		actor.update_camera()

func _hold(ok: bool, label := "") -> void:
	_press_gear(true)
	await _wait(5)
	var slot := a.equipment.slot
	_check(slot.preparing() and slot._marker and slot._marker.visible,"placement preview")
	_check(slot._marker.valid == ok,"placement validity at %s, feet %s" % [slot._marker.global_position,a.runner.position])
	if not label.is_empty():
		await _capture(label)

func _release() -> void:
	_press_gear(false)
	await _wait(18)

func _return(game: Run) -> void:
	var before := game.arena._peer.get_unique_id()
	game.arena._fail("SERVER TIMED OUT")
	game.arena.leave(false)
	game.recovery.next_try = game.recovery.deadline
	await _wait(10)
	_check(not game.equipment.field.active() and not (game.runner.collision_mask & LAYER),"disconnect clears geometry")
	game.recovery.next_try = 0
	await _wait(57)
	_check(game.online and game.arena._peer.get_unique_id() != before,"reconnected")

func _check_rows(kind: int, hp: int) -> void:
	for game: Run in [a,b]:
		var field := game.equipment.field
		_check(field.count() == 1 and not game.equipment.view.count(),"one static device, no moving duplicate")
		var item := field._live.values()[0] as Field.Device
		_check(item.kind == kind and item.hp == hp and item.owner == -1,"anonymous and accurate replica")
		_check(item.model and field.sound == game.sound and item.model._lamp != null and item.model.has_node("Contact"),"model, sound and light")
		_check(game.runner.collision_mask == server.party._shot_ray.collision_mask,"predictive mask")

func _results() -> void:
	var room := server.party
	room._finish(Rules.TIME,0)
	room.changed.emit()
	await _wait(18)
	for game: Run in [a,b]:
		_check(not game.equipment.field.active() and not (game.runner.collision_mask & LAYER),"cleanup on board")
		_check(not game.equipment.slot._field and not game.equipment.slot.visible,"no preview")
	_check(room._shot_ray.collision_mask == 1 and room.devices == null,"server cleanup")
	await _board(a,"lobby")

func _leave() -> void:
	for game: Run in [a,b]:
		game.leave_match()
	await _wait()
	_check(server.party.members.is_empty(),"empty room")

func _run() -> void:
	await _client_room()
	var r := Rules.defaults()
	r.arena = Layout.LAB
	r.bots = false
	r.size = 1
	r.cash = 400
	r.devices = true
	a.arena.room_action("config",r)
	await _wait()
	await _ready_both()
	var room := server.party
	var mask := Layout.mask(Layout.LAB) | LAYER
	_check(room._shot_ray.collision_mask == mask and server._shot_ray.collision_mask == 1 and server.teams._shot_ray.collision_mask == 1,"shared world isolated")
	await _choose(Gear.BARRIER)
	_check(a.runner.credits == 275 and Gear.MINE not in a.armory.devices,"paid once and no PvP mines")
	await _hold(false)
	await _release()
	_check(a.equipment.kind == Gear.BARRIER and not room.devices.field.active(),"spawn denied, kept item")
	_stage(a,AT,-.58)
	await _wait(24)
	await _hold(true,"preview")
	_check(not a.note_time or a.note != a.equipment.PLACEMENT_DENIED,"no stale warning")
	_key(a,KEY_ESCAPE)
	await _release()
	_check(a.equipment.kind == Gear.BARRIER and not room.devices.field.active(),"cancelled")
	await _hold(true)
	await _release()
	_check(not a.equipment.kind and room.devices.field.count() == 1,"deployed")
	_check_rows(Gear.BARRIER,180)
	var line := AT + Vector3.UP*.68
	_check(not a.trace(line,line+Vector3.LEFT*2).is_empty(),"visible to the local shot")
	await _capture("wall")
	await _return(b)
	_check_rows(Gear.BARRIER,180)
	a._pending.shoot = true
	await _wait(21)
	_check_rows(Gear.BARRIER,171)
	var row := room.devices.field.snapshot()[0]
	var hit := room._space.intersect_ray(PhysicsRayQueryParameters3D.create(line,line+Vector3.LEFT*2,mask))
	_check(hit.get("position",Vector3.INF).distance_to(row.pos) < 1 and room.devices.hit(hit,170),"authoritative hit")
	await _wait(18)
	_check_rows(Gear.BARRIER,1)
	a._pending.shoot = true
	await _wait(16)
	for game: Run in [a,b]:
		_check(not game.equipment.field.active() and game.trace(line,line+Vector3.LEFT*2).is_empty(),"destroyed on both clients")
	await _results()
	r.erase("arena")
	r.erase("devices")
	a.arena.room_action("config",r)
	await _wait()
	await _ready_both()
	_check(not room.devices and a.runner.collision_mask == 1 and b.runner.collision_mask == 1,"plain full map")
	await _leave()
	if not failed:
		print("PASS barrier_client room, two clients, reconnect, destruction, map handoff, touch=",a.mobile)
	quit(int(failed))
