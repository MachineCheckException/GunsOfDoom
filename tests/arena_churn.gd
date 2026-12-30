extends SceneTree
## Exercise lobby -> match -> results -> rematch -> lobby with real packets.
## Match duration is compressed by setting the score before the last step.
const Fixture = preload("res://tests/arena_party_fixture.gd")
const Gear = preload("res://logic/ordnance.gd")
const Run = Fixture.Run
const Rules = Fixture.Rules
const Layout = Run.Layout
const HOST := Fixture.HOST
const IDS := [Layout.TERMINAL, Layout.FACTORY, Layout.ROOFS, Layout.MALL, Layout.LAB]
var fixture := Fixture.new()
var room := fixture.room
var game: Run
var records := []
var watched: Array[WeakRef] = []
var output := ""
var level := 0
var link_id := 0
var links := 0
var peak_voices := 0

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if "--touch" not in args or AudioServer.get_driver_name() != "Dummy":
		printerr("FAIL use --audio-driver Dummy and -- --touch")
		quit(2)
		return
	level = 2 if "--high" in args else 0
	var i := args.find("--report")
	if i >= 0 and i + 1 < args.size():
		output = args[i + 1]
	_run.call_deferred()

func _connections(actor: Object) -> int:
	var count := 0
	for event: Dictionary in actor.get_signal_list():
		count += actor.get_signal_connection_list(event.name).size()
	return count

func _handlers() -> int:
	return _connections(game.arena) + _connections(room) + _connections(game.party)

func _rematch() -> void:
	for peer: int in room.members:
		if peer != HOST:
			fixture.check(room.act(peer, "again", {}).is_empty(), "vote rematch")
	fixture.check(room.act(HOST, "again", {}).is_empty(), "rematch")
	room.tick = room.start_tick
	room.step(Fixture.DT)
	fixture.publish()
	fixture.snapshot()

func _live(id: int) -> void:
	fixture.check(room.phase == Rules.LIVE and game.online and game.layout.arena == id
			and room.layout.arena == id, "map integration")
	fixture.check(game.avatars.size() == 3 and game._steps.size() == 3 and room.fighters.size() == 4, "roster")
	for fighter in room.fighters.values():
		watched.append(weakref(fighter.body))
	watched.append(weakref(game.layout._model))
	var weapon := Run.Ballistics.RIVET
	game.sound.muted = false
	for slot: int in game.avatars:
		var avatar := game.avatars[slot]
		watched.append(weakref(avatar))
		var from := avatar.position + Vector3.UP
		game._volley(slot, from, PackedVector3Array([game.runner.position + Vector3.UP]), weapon)
	game.sound.footfall(4.0, false, false, game.runner.position + Vector3.LEFT)
	game.sound.confirm_hit(false, false, false)
	game.equipment.view.show_event({"op": Gear.FIELD, "kind": Gear.SMOKE, "id": room.round_id,
		"pos": game.runner.position + Vector3.UP, "ticks": Gear.SMOKE_TICKS})
	peak_voices = maxi(peak_voices, game.sound.get_child_count())
	fixture.check(not game.sound._shots.is_empty() and not game.sound._steps.is_empty(), "silent round")
	fixture.check(game.equipment.view.count() == 1, "missing smoke")

func _finish() -> void:
	room.scores[0] = room.rules.limit
	room.tick += 1
	room.step(Fixture.DT)
	fixture.publish()
	fixture.check(room.phase == Rules.RESULTS and game.arena.room_state.phase == Rules.RESULTS, "scoreboard")
	await process_frame
	await process_frame
	fixture.check(not game.online and game.avatars.is_empty() and game._steps.is_empty() and game.peers.is_empty(), "client")
	fixture.check(room.fighters.is_empty() and not room.devices and game.equipment.view.count() == 0, "objects")
	fixture.check(game.sound.get_child_count() == 0 and game.sound._shots.is_empty()
			and game.sound._steps.is_empty(), "stale audio")
	fixture.check(game.layout.arena == Layout.FULL and room.layout.arena == Layout.FULL, "stage")
	for ref in watched:
		fixture.check(not ref.get_ref(), "retained model")
	watched.clear()

func _record(id: int) -> void:
	var link := game.arena
	var folder: String = Layout.DATA[id].FOLDER
	for asset in ["deck.res", "deck_low.res", "geometry.res", "wear.res", "sky.tres"]:
		fixture.check(not ResourceLoader.has_cached("res://art/%s/%s" % [folder, asset]), "retained " + asset)
	var samples := {
		"pair": records.size() + 1, "arena": folder, "bytes": OS.get_static_memory_usage(),
		"nodes": get_node_count(), "orphans": int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)),
		"resources": int(Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT)),
		"models": game.find_children("Operator*", "Node3D", true, false).size(),
		"voices": game.sound.get_child_count(), "handlers": _handlers(), "peers": int(link._peer != null),
		"queued": link._frames.size(), "prediction_slots": link._predicted.size() + link._gun_commands.size(),
		"link_count": game.find_children("*", "", true, false).filter(func(n): return n is Run.ArenaLink).size(),
	}
	fixture.check(link_id == link.get_instance_id() and samples.link_count == 1 and samples.peers == 0, "links")
	fixture.check(samples.prediction_slots == 2 * Run.ArenaLink.PREDICTIONS, "prediction rings")
	fixture.check(samples.queued == 0 and link._slot < 0 and link.room_state.phase == Rules.LOBBY, "old stream")
	fixture.check(samples.models == 0 and samples.handlers == links and samples.orphans == 0, "leftover nodes")
	if records.size() >= IDS.size():
		var previous: Dictionary = records[records.size() - IDS.size()]
		fixture.check(samples.nodes == previous.nodes, "node growth")
	records.append(samples)
	print("ARENA_CHURN ", JSON.stringify(samples))

func _run() -> void:
	fixture.setup(root, level, 4)
	game = fixture.game
	await physics_frame
	links = _handlers()
	link_id = game.arena.get_instance_id()
	for i in 10:
		var id: int = IDS[i % IDS.size()]
		var rules := room.rules.duplicate(true)
		Rules.set_arena(rules, id)
		fixture.check(room.act(HOST, "config", rules).is_empty(), "configure %d" % id)
		fixture.start()
		_live(id)
		await _finish()
		_rematch()
		_live(id)
		await _finish()
		fixture.check(room.act(HOST, "lobby", {}).is_empty(), "lobby")
		room.tick += 1
		fixture.publish()
		await process_frame
		await process_frame
		_record(id)
	fixture.dispose()
	# Dummy mixes on a wall clock even in a --fixed-fps run. Give the
	# mixer time to release playback references after the final stop.
	for i in 12:
		OS.delay_msec(12)
		await process_frame
	if not output.is_empty():
		var report := FileAccess.open(output, FileAccess.WRITE)
		fixture.check(report != null, "report")
		if report:
			report.store_line(JSON.stringify({"tier": level, "packets": fixture.packets, "max_packet": fixture.largest,
				"max_voices": peak_voices, "results": records, "errors": fixture.failures}, "\t"))
	print("FAIL " if fixture.failures else "PASS ", "arena churn tier=", level, " pairs=", records.size(),
		" voices=", peak_voices, " packets=", fixture.packets, " errors=", fixture.failures)
	quit(1 if fixture.failures else 0)
