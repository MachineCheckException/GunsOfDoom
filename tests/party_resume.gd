extends SceneTree
## Three physical ENet connections on loopback. Keep the same slot and body
## across both detected outages and a switch before transport timeout.
const Server = preload("res://logic/arena_server.gd")
const Client = preload("res://logic/arena_link.gd")
const Rules = Client.Rules
const HOST := "127.0.0.1"
const PORT := 31988
var server := Server.new()
var room := server.party
var failed := false
var checked := 0

class Sim extends Client:
	var failure := ""
	var last := {}
	func _ready() -> void:
		super._ready()
		lost.connect(func(error): failure = error)
		snapshot.connect(func(players):
			for row in players:
				if row.slot == _slot:
					last = row)

func _initialize() -> void:
	root.add_child(server)
	_run.call_deferred()

func _wait(n := 24) -> void:
	for i in n:
		await physics_frame

func _link(nick: String, packet := PackedByteArray()) -> Sim:
	var link := Sim.new()
	root.add_child(link)
	var ok := link.join_friends(HOST, PORT, nick) if packet.is_empty() else link.resume_friends(HOST, PORT, nick, packet)
	_check(ok == OK, "socket")
	await _wait()
	return link

func _check(ok: bool, what: String) -> void:
	checked += 1
	if not ok:
		failed = true
		printerr("FAIL resume ", what)
		quit(1)

func _run() -> void:
	_check(server.listen(HOST, PORT) == OK, "bind")
	var a := await _link("Один")
	var b := await _link("Два")
	var setup := Rules.defaults()
	setup.size = 1
	setup.bots = false
	setup.cash = 400
	a.room_action("config", setup)
	await _wait()
	b.room_action("ready", {"ready": true})
	await _wait()
	a.room_action("start")
	await _wait(248)
	var packet := a.return_packet()
	var number := a._member
	var old_id := a._peer.get_unique_id()
	var f := room.fighters[old_id]
	var life := f.life
	f.body.hp = 59
	f.body.credits = 123
	f.kills = 4
	f.body.magazines[4] = 8
	f.body.reload_ticks = 82
	# Force a loss before the transport timeout. Prevent local retry for this test.
	a.set_physics_process(false)
	a._peer.close()
	await _wait()
	_check(room.reservations.size() == 1 and room.host == number and b.room_state.host == number, "hold seat and host during loss")
	var impostor := await _link("Один")
	_check(impostor.failure == "MATCH IN PROGRESS" and room.members.size() == 2, "same nickname is insufficient")
	var bad := packet.duplicate()
	bad[-1] = (bad[-1] + 1) & 255
	var denied := await _link("Один", bad)
	_check(denied.failure == "RETURN EXPIRED" and room.reservations.size() == 1, "invalid proof refused")
	var fresh := await _link("Экран", packet)
	_check(fresh._member == number and fresh.room_state.host == number and fresh._slot == f.slot, "restore exact seat")
	_check(room.fighters[fresh._peer.get_unique_id()] == f and not room.fighters.has(old_id), "same fighter")
	_check(fresh.last.life == life and fresh.last.hp == 59 and fresh.last.credits == 123 and fresh.last.kills == 4, "fresh authoritative state")
	_check(room.members.size() == 2 and room.reservations.is_empty() and fresh.return_packet() != packet, "single rotation")
	var duplicate := await _link("Один", packet)
	_check(duplicate.failure == "RETURN EXPIRED" and room.fighters.size() == 2, "cannot reuse old confirmation")
	var old_active := fresh._peer.get_unique_id()
	fresh.set_physics_process(false)
	var fast := await _link("Сеть", fresh.return_packet())
	_check(fast._member == number and room.fighters.get(fast._peer.get_unique_id()) == f, "transfer before timeout")
	_check(not room.members.has(old_active) and not server._packed.has(old_active), "old controller removed")
	var final_packet := fast.return_packet()
	fast.set_physics_process(false)
	fast._peer.close()
	await _wait()
	room.scores[1] = room.rules.limit
	await _wait()
	var result := await _link("Новое", final_packet)
	_check(result.room_state.phase == Rules.RESULTS and result.room_state.winner == 1, "return to final score")
	var stale := result.return_packet()
	b.room_action("again")
	await _wait()
	result.room_action("again")
	await _wait(250)
	var refused := await _link("Один", stale)
	_check(refused.failure == "RETURN EXPIRED" and result.last.life > life, "round isolation")
	result.leave()
	await _wait()
	_check(room.members.size() == 1 and room.reservations.is_empty(), "deliberate leave")
	b.leave()
	await _wait()
	_check(room.members.is_empty() and room.fighters.is_empty(), "no ghost")
	if not failed:
		print("PASS: ", checked, " real connection returns, stale confirmations, old input ownership, host, results and rematch")
	quit(int(failed))
