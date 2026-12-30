extends "res://tests/barrier_client.gd"
const Packet = preload("res://logic/device_wire.gd")
var sizes: Array[int] = []
var applied: Array[int] = []

func _run() -> void:
	await _client_room()
	var r := Rules.defaults()
	r.bots = false
	r.size = 1
	r.cash = 400
	r.devices = true
	a.arena.room_action("config", r)
	await _wait()
	await _ready_both()
	var room := server.party
	var source := room.devices.flight
	# Keep every round in flight for three seconds above the arena.
	for i in Gear.CAP:
		var origin := Vector3(0, 64, i * 0.1)
		_check(source.launch(Gear.BOLT, i % 60, origin, Vector3.RIGHT) != 0, "full flight")
	_check(not source.can_launch(Gear.SMOKE, 4), "limit enforced")
	await _wait(14)
	_check(a.equipment.view.count() == Gear.CAP and b.equipment.view.count() == Gear.CAP, "initial replicas")
	room.device_packet.connect(func(_peer: int, data: PackedByteArray):
		if data[0] == Packet.Net.Kind.DEVICE_PART:
			sizes.append(data.size()))
	for game: Run in [a,b]:
		game.arena.device_received.connect(func(message: Dictionary):
			if message.op == Packet.SYNC:
				applied.append(message.records.size()))
		await _return(game)
		_check(game.equipment.view.count() == Gear.CAP, "full replica on return")
	_check(applied == [Gear.CAP, Gear.CAP], "exactly one sync on each client")
	_check(sizes.size() == 4 and sizes.max() == Packet.Net.PACKET_LIMIT, "two bounded parts per reliable sync")
	await _wait(90)
	_check(not source.count() and not a.equipment.view.count() and not b.equipment.view.count(), "all rounds retire")
	a.leave_match()
	b.leave_match()
	await _wait()
	if not failed:
		print("PASS device_rejoin ENet active=", Gear.CAP, " parts=", sizes, " applied=", applied)
	quit(int(failed))
