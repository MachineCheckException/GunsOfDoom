extends SceneTree
## Drive the real armory, trajectory, X/E context and mobile gesture handlers.
## The loopback link queues only room commands. No listeners or discovery.
const Fixture = preload("res://tests/arena_party_fixture.gd")
const Run = Fixture.Run
const Rules = Fixture.Rules
const Packet = preload("res://logic/device_wire.gd")
const Gear = Packet.Gear
const K := Gear.KNIFE
const DT := Fixture.DT

class LoopLink extends Run.ArenaLink:
	var sent: Array[PackedByteArray] = []
	func send_room_packet(data: PackedByteArray) -> bool:
		sent.append(data.duplicate())
		return true

var fixture := Fixture.new()
var game: Run = preload("res://scenes/dust_run.tscn").instantiate()
var link := LoopLink.new()
var photos := ""

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if "--photos" in args:
		photos = ProjectSettings.globalize_path(args[args.find("--photos") + 1])
		DirAccess.make_dir_recursive_absolute(photos)
	game.automated = true
	game.arena.free()
	game.arena = link
	root.add_child(game)
	_run.call_deferred()

func _photo(label: String) -> void:
	if photos.is_empty():
		return
	for i in 2:
		await process_frame
		RenderingServer.force_draw(false)
	fixture.check(root.get_texture().get_image().save_png(photos.path_join(label + ".png")) == OK, "photo")

func _event(point: Vector2, key: Key, pressed: bool) -> void:
	var ev: InputEvent
	if game.mobile:
		ev = InputEventScreenTouch.new()
		ev.index = 4
		ev.position = point
	elif key:
		ev = InputEventKey.new()
		ev.physical_keycode = key
	else:
		ev = InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.position = point
	ev.pressed = pressed
	game._input(ev)

func _tap(at: Vector2, key: Key = KEY_NONE) -> void:
	_event(at,key,true)
	_event(at,key,false)

func _shop() -> void:
	game.open_armory()
	var shop := game.armory
	fixture.check(game.mode == Run.Mode.ARMORY and K in shop.devices, "knife in actual menu")
	var offset := (shop.size * .5).round()
	_tap(offset + shop.control(Run.ArmoryPanel.DEVICES).get_center())
	var rect := shop.device_button(K)
	fixture.check(rect.has_area(), "available on device page")
	await _photo("buy" if game.range_session.active else "paid")
	_tap(offset + rect.get_center())

func _arm() -> void:
	game.equipment.tick(DT)
	var slot := game.equipment.slot
	fixture.check(slot.visible and slot.usable and slot.kind == K, "ready knife")
	_event(slot.center,KEY_X,true)
	game.equipment.preview()
	fixture.check(slot.preparing() and not slot._view.trails.arc.is_empty(), "held preview")
	slot._view.tick(DT)
	await _photo("arc" if game.range_session.active else "room-arc")
	_event(slot.center,KEY_X,false)
	fixture.check(not slot.preparing() and slot._view.trails.arc.is_empty(), "release")

func _grab() -> void:
	game._nearby()
	fixture.check(game.action.visible and game.action.kind == &"knife", "context action")
	await _photo("pickup" if game.range_session.active else "room-pickup")
	_tap(game.action.button.get_center(), KEY_E)
	game._nearby()
	fixture.check(not game.action.visible and not game.action.held, "no lingering hold")

func _practice() -> void:
	game.begin_range()
	await physics_frame
	var session := game.range_session
	var kit := game.equipment
	var body := game.runner
	var sim := session.drill.ordnance
	body.pitch = .04
	game._refresh_camera()
	await _shop()
	fixture.check(game.mode == Run.Mode.PLAY and kit.kind == K, "free practice")
	await _arm()
	fixture.check(not kit.kind and sim.outstanding_knife(0) > 0, "spent one knife")
	for i in 35:
		game.step(Run.Command.new(), DT)
		if i == 5:
			fixture.check(session.projectiles.trails.mesh.get_surface_count() > 0, "visible flight trail")
			await _photo("flight")
	fixture.check(session.drill.report.gear.damage == 75 and session.drill.report.shots == 0, "torso damage on board")
	fixture.check(not game.action.visible and not kit.slot.visible and session.projectiles.count() == 1, "out of reach")
	await _shop()
	fixture.check(not kit.kind and game.mode == Run.Mode.ARMORY, "free tab cannot duplicate knife")
	game._close_armory()
	body.pitch = -.63
	var go := Run.Command.new()
	go.move = Vector2.RIGHT
	for i in 170:
		game.step(go, DT)
		if game.action.visible:
			break
	fixture.check(body.position.z < -8.0 and game.action.visible, "walked to the landed blade")
	await _grab()
	fixture.check(kit.kind == K and not sim.count() and not session.projectiles.count(), "real input collected blade")
	await _arm()
	fixture.check(session.drill.report.gear.throws == 2, "second throw after retrieval")
	game.return_to_title()
	fixture.check(not kit.kind and not session.projectiles and not game.action.visible, "practice cleanup")

func _join() -> void:
	fixture.game = game
	var room := fixture.room
	var world := fixture.world
	world.own_world_3d = true
	world.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.add_child(world)
	var ground := StaticBody3D.new()
	var hull := CollisionShape3D.new()
	hull.shape = Fixture.Match.MAP_SHAPE
	ground.add_child(hull)
	world.add_child(ground)
	world.add_child(room)
	room.tick = 70
	room._rng.seed = 643
	room.device_packet.connect(func(peer,packet):
		if peer == fixture.guest:
			link._receive(packet))
	fixture.check(room.admit(Fixture.HOST,"Хост") > 0, "host")
	var rules := Rules.defaults()
	rules.bots = false
	rules.cash = 400
	rules.size = 1
	rules.devices = true
	fixture.check(room.act(Fixture.HOST,"config",rules).is_empty(), "custom devices")
	fixture.member = room.admit(fixture.guest,"Пилот")
	game.reset()
	fixture.attach()
	await physics_frame
	fixture.start()
	room.devices.sync()
	await physics_frame

func _forward(op: int) -> void:
	var room := fixture.room
	fixture.check(link.sent.size() == 1, "one request")
	if link.sent.is_empty():
		return
	var data: PackedByteArray = link.sent.pop_front()
	fixture.check(data[1] == op and room.devices.accept(room.fighters[fixture.guest],data), "accepted command %d" % op)

func _room_case() -> void:
	await _join()
	var room := fixture.room
	var kit := game.equipment
	var actor := room.fighters[fixture.guest]
	await _shop()
	fixture.check(not kit.kind and kit.pending == Packet.BUY, "no predicted stock")
	_forward(Packet.BUY)
	fixture.check(kit.kind == K and actor.body.credits == 350 and game.mode == Run.Mode.PLAY, "private paid slot")
	for body in [actor.body, game.runner]:
		body.yaw = -PI * .5
		body.pitch = -1.0
		body.cooldown = 0
		body.swap = 0
		body.update_camera()
	await _arm()
	_forward(Packet.USE)
	fixture.check(not kit.kind and kit.view.count() == 1 and not kit.pending, "consumed")
	for i in 12:
		room.tick += 1
		room.devices.step()
		kit.tick(DT)
	var states := room.devices.flight.snapshot()
	fixture.check(states.size() == 1 and states[0].op == Gear.FIELD, "landed")
	var packet := Packet.pack(states)
	for i in 2:
		link._receive(packet)
	fixture.check(kit.view.count() == 1, "idempotent rejoin")
	await _grab()
	fixture.check(kit.pending == Packet.RECLAIM and not kit.kind, "wait for authority")
	_forward(Packet.RECLAIM)
	kit.tick(DT)
	fixture.check(kit.kind == K and kit.slot.visible and kit.view.count() == 0 and not kit.pending, "restored slot")
	fixture.check(not actor.bot and room.devices.slots[actor.slot].kind == K and actor.body.credits == 350, "no repurchase")

func _run() -> void:
	await process_frame
	await _practice()
	await process_frame
	await _room_case()
	var mobile := game.mobile
	fixture.dispose()
	await process_frame
	print("PASS " if not fixture.failures else "FAIL ", "knife controls, touch=",mobile,", errors=",fixture.failures)
	quit(int(fixture.failures > 0))
