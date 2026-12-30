extends RefCounted
## Local lobby, real PartyMatch in its own World3D, and an isolated client
## fed the normal room and player packets. No ENet listeners or discovery.
const Run = preload("res://logic/dust_run.gd")
const Match = preload("res://logic/party_match.gd")
const Frame = preload("res://logic/net_frame.gd")
const Packet = preload("res://logic/party_wire.gd")
const Wire = Match.Wire
const Rules = Match.Rules
const DT := 1.0 / Wire.HZ
const HOST := 100
var guest := 101
var member := 0
var game: Run
var room := Match.new()
var world := SubViewport.new()
var failures := 0
var packets := 0
var largest := 0

func check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		if failures <= 12:
			printerr("FAIL arena party ", why)

func setup(parent: Node, level: int, count := 2) -> void:
	game = load("res://scenes/dust_run.tscn").instantiate()
	game.automated = true
	parent.add_child(game)
	game.reset()
	game.options.change(game, "quality", level)
	world.own_world_3d = true
	world.render_target_update_mode = SubViewport.UPDATE_DISABLED
	parent.add_child(world)
	var floor_body := StaticBody3D.new()
	var floor_shape := CollisionShape3D.new()
	floor_shape.shape = Match.MAP_SHAPE
	floor_body.add_child(floor_shape)
	world.add_child(floor_body)
	world.add_child(room)
	room.tick = 70
	room._rng.seed = 604
	check(room.admit(HOST, "Локальный") > 0, "host")
	var rules := Rules.defaults()
	rules.bots = false
	rules.cash = 400
	rules.size = count / 2
	check(room.act(HOST, "config", rules).is_empty(), "configure")
	member = room.admit(guest, "Пилот")
	check(member > 0, "guest")
	for i in range(2, count):
		check(room.admit(HOST + i, "Резерв%d" % i) > 0, "roster")
	attach()

func attach() -> void:
	# Admission is the boundary of this renderer fixture. Authenticate
	# transport separately in party_resume.gd, here no peer is ever opened.
	game.friends = true
	game.arena._member = member
	game.arena._nickname = "Пилот"
	game.arena.aim_enabled = true
	check(not game.arena._peer and game.get_world_3d() != room.get_world_3d(), "isolation")

func start() -> void:
	for peer: int in room.members:
		if peer != HOST:
			check(room.act(peer, "ready", {"ready": true}).is_empty(), "ready")
	check(room.act(HOST, "start", {}).is_empty(), "start")
	room.tick = room.start_tick
	room.step(DT)
	check(room.phase == Rules.LIVE, "live")
	publish()
	snapshot()
	check(game.online and game.life == room.fighters[guest].life and game.local_slot == room.fighters[guest].slot, "join")

func _deliver(packet: PackedByteArray) -> void:
	packets += 1
	largest = maxi(largest, packet.size())
	check(packet.size() <= Wire.PACKET_LIMIT, "packet limit")
	game.arena._receive(packet)

func publish() -> void:
	for packet in Packet.packets(room.state()):
		_deliver(packet)

func snapshot() -> void:
	var frame := Frame.encode(room.tick, room.fighters.values(), room.scores)
	for packet in Frame.packets(frame):
		_deliver(packet)

func dispose() -> void:
	game.arena.leave(false)
	game._clear_round()
	game.free()
	room._clear_fighters()
	world.free()
