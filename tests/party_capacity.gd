extends SceneTree
## Fill every seat with a real ENet peer. Exercise both reliable roster
## fragments and motion fragments without sharing their assembly or order.
const Server = preload("res://logic/arena_server.gd")
const Link = preload("res://logic/arena_link.gd")
const Rules = preload("res://logic/party_rules.gd")
const Wire = preload("res://logic/net_wire.gd")
const PORT := 31974
const TOTAL := Wire.TEAM_SLOTS
var server := Server.new()
var clients: Array[Participant] = []
var failed := false

class Participant extends Link:
	var snapshots := 0
	var seen := 0
	var error := ""

	func _ready() -> void:
		super._ready()
		lost.connect(func(msg): error = msg)
		snapshot.connect(func(states):
			snapshots += 1
			seen = states.size())

func _initialize() -> void:
	_run.call_deferred()

func _add() -> Participant:
	var link := Participant.new()
	clients.append(link)
	root.add_child(link)
	link.join_friends("127.0.0.1", PORT, "ЁжикСтрелок")
	return link

func _until(test: Callable, ticks: int, why: String) -> void:
	for i in ticks:
		await physics_frame
		if test.call():
			return
	failed = true
	printerr("FAIL friends capacity ", why, " members=", server.party.members.size(), " tick=", server.tick)
	quit(1)

func _run() -> void:
	root.add_child(server)
	if server.listen("127.0.0.1", PORT) != OK:
		printerr("FAIL friends capacity bind")
		quit(1)
		return
	var host := _add()
	await _until(func(): return host._member > 0 and not host.room_state.is_empty(), 80, "admit")
	var r := Rules.defaults()
	r.bots = false
	r.size = 30
	host.room_action("config", r)
	await _until(func(): return host.room_state.rules == r, 80, "room rules")
	for i in TOTAL - 1:
		_add()
	await _until(func(): return clients.all(func(p): return p.room_state.get("players", []).size() == TOTAL), 180, "room list")
	var slots := {}
	var names := {}
	for p in clients:
		var me := Rules.player(p.room_state, p._member)
		slots[me.slot] = p
		names[me.name] = p
		if p != host:
			p.room_action("ready", {"ready": true})
	if slots.size() != TOTAL or names.size() != TOTAL:
		printerr("FAIL duplicate name or slot")
		quit(1)
		return
	await _until(func(): return host.room_state.can_start, 90, "ready votes")
	host.room_action("start")
	await _until(func(): return clients.all(func(p): return p.seen == TOTAL and p.snapshots >= 4), 310, "live motion")
	server.party.scores[1] = r.limit
	await _until(func(): return clients.all(func(p): return p.room_state.phase == Rules.RESULTS and p.room_state.winner == 1 \
			and p.room_state.players.size() == TOTAL and p.error.is_empty()), 90, "results")
	for p in clients:
		p.leave()
	await _until(func(): return server.party.members.is_empty() and server._packed.is_empty(), 160, "disconnect")
	if not failed:
		print("PASS: 60 friends, unique Unicode names, votes, multi-part lobby, live snapshots and frozen results")
	quit(int(failed))
