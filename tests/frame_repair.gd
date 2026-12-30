extends SceneTree
## Simulate a burst of lost snapshots without modifying ENet or the live server.
const Server = preload("res://logic/arena_server.gd")
const Link = preload("res://logic/arena_link.gd")
const PORT := 31987

class Impaired extends Link:
	var drop := false
	var dropped := 0
	var repairs := 0
	var updates := 0
	var last_count := 0

	func _receive(data: PackedByteArray) -> void:
		if drop and data[0] in [Wire.Kind.FRAME, Wire.Kind.PART, Wire.Kind.STATE]:
			dropped += 1
			return
		if data[0] == Wire.Kind.REPAIR:
			repairs += 1
		super._receive(data)

	func received(actors: Array) -> void:
		updates += 1
		last_count = actors.size()

var host := Server.new()
var a := Impaired.new()
var b := Impaired.new()
var failed := false

func _initialize() -> void:
	root.add_child(host)
	root.add_child(a)
	root.add_child(b)
	a.snapshot.connect(a.received)
	b.snapshot.connect(b.received)
	_run.call_deferred()

func check(ok: bool, why: String) -> void:
	if not ok:
		printerr("FAIL recovery: ", why)
		failed = true

func _wait(n: int) -> void:
	for i in n:
		await physics_frame

func _run() -> void:
	check(host.listen("127.0.0.1", PORT) == OK, "bind")
	for link: Impaired in [a, b]:
		check(link.join_server("127.0.0.1", PORT, 0) == OK, "connect")
	await _wait(35)
	check(a._packed and a.last_count == 60 and b.last_count == 60, "start")
	# Wide counters guarantee two parts even when all actors are idle.
	for f: Server.Fighter in host.teams.fighters.values():
		f.kills = 300
		f.life += 65536
	var initial := a.updates
	var good := b.updates
	var tick := a._server_tick
	a.drop = true
	await _wait(15)
	check(a.dropped >= 4 and a.repairs >= 2 and a.updates > initial and a._server_tick > tick, "recovery within 15 ticks")
	check(a.last_count == 60 and a._life > 65536, "new life and entire roster")
	check(b.updates - good >= 5 and not b.repairs, "healthy clients keep using ordinary state")
	var first := a.repairs
	var id := a._peer.get_unique_id()
	for i in 12:
		var request := Link.Wire.packet(Link.Wire.Kind.REFRESH, 5)
		Link.Wire.send(a._peer, 1, request)
	a._peer.host.flush()
	await _wait(4)
	check(a.repairs == first, "rate limit")
	a.drop = false
	var after := a.updates
	await _wait(12)
	check(a.updates >= after + 4 and a._server_tick + 6 >= host.tick, "ordinary stream resumed")
	a.leave()
	b.leave()
	await _wait(12)
	check(not host._repairs.has(id), "disconnect cleanup")
	if not failed:
		print("PASS: bounded state repair after ", a.dropped, " dropped datagrams, fresh life, peer isolation and cooldown")
	quit(int(failed))
