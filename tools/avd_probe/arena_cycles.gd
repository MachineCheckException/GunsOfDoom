extends RefCounted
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
var tree: SceneTree
var tier := ""
var link_id := 0
var links := 0
var peak_voices := 0
var orphans := 0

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
	# Master bus of this offline app remains muted. Exercise actual voice lifetime.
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
	await tree.process_frame
	await tree.process_frame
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
		"pair": records.size() + 1, "arena": folder, "tier":tier, "static_bytes": OS.get_static_memory_usage(),
		"texture_bytes": int(Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED)),
		"video_bytes": int(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)),
		"nodes": tree.get_node_count(), "orphans": int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)),
		"resources": int(Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT)),
		"models": game.find_children("Operator*", "Node3D", true, false).size(),
		"voices": game.sound.get_child_count(), "handlers": _handlers(), "peers": int(link._peer != null),
		"queued": link._frames.size(), "prediction_slots": link._predicted.size() + link._gun_commands.size(),
		"link_count": game.find_children("*", "", true, false).filter(func(n): return n is Run.ArenaLink).size(),
	}
	fixture.check(link_id == link.get_instance_id() and samples.link_count == 1 and samples.peers == 0, "links")
	fixture.check(samples.prediction_slots == 2 * Run.ArenaLink.PREDICTIONS, "prediction rings")
	fixture.check(samples.queued == 0 and link._slot < 0 and link.room_state.phase == Rules.LOBBY, "old stream")
	fixture.check(samples.models == 0 and samples.handlers == links and samples.orphans <= orphans, "leftover nodes")
	if records.size() >= IDS.size():
		var previous: Dictionary = records[records.size() - IDS.size()]
		fixture.check(samples.nodes == previous.nodes, "node growth")
	records.append(samples)
	print("AVD_PROBE PAIR ", JSON.stringify(samples))

func run(parent: Node, level: int, profile: String) -> Dictionary:
	tree = parent.get_tree()
	tier = profile
	orphans = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var mute := AudioServer.is_bus_mute(0)
	AudioServer.set_bus_mute(0, true)
	fixture.setup(parent, level, 4)
	game = fixture.game
	await tree.physics_frame
	links = _handlers()
	link_id = game.arena.get_instance_id()
	for i in 10:
		var id: int = IDS[i % IDS.size()]
		var rules := room.rules.duplicate(true)
		Rules.set_arena(rules, id)
		fixture.check(room.act(HOST, "config", rules).is_empty(), "configure %d" % id)
		fixture.start()
		_live(id)
		await tree.process_frame
		await tree.process_frame
		await _finish()
		_rematch()
		_live(id)
		await tree.process_frame
		await tree.process_frame
		await _finish()
		fixture.check(room.act(HOST, "lobby", {}).is_empty(), "lobby")
		room.tick += 1
		fixture.publish()
		await tree.process_frame
		await tree.process_frame
		_record(id)
	fixture.dispose()
	# Give the local mixer a chance to release stopped voices without
	# changing application focus or touching the system volume.
	for i in 12:
		if AudioServer.get_driver_name() == "Dummy":
			OS.delay_msec(12)
		await tree.process_frame
	AudioServer.set_bus_mute(0, mute)
	return {"pairs": records, "errors": fixture.failures, "packets": fixture.packets,
		"largest_packet": fixture.largest, "peak_voices": peak_voices}
