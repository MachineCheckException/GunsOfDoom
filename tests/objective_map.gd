extends SceneTree
## The map receives role metadata and static checkpoints independently from
## movement snapshots. An enemy slot must never substitute for a missing mark.
const Run = preload("res://logic/dust_run.gd")
const Rules = preload("res://logic/party_rules.gd")
const Wire = preload("res://logic/objective_wire.gd")
var run: Run
var failed := false
var captures := ""

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if "--photos" in args:
		captures = ProjectSettings.globalize_path(args[args.find("--photos") + 1])
		DirAccess.make_dir_recursive_absolute(captures)
	_drive.call_deferred()

func _check(ok: bool, message: String) -> void:
	if not ok:
		printerr("FAIL objective map: ", message)
		failed = true

func _capture(label: String) -> void:
	if captures.is_empty():
		return
	await RenderingServer.frame_post_draw
	_check(root.get_texture().get_image().save_png(captures.path_join(label + ".png")) == OK, "photo")

func _room(scenario: int, status: Dictionary) -> void:
	var room := Wire.unpack(Wire.pack({"objective": status}))
	room.phase = Rules.LIVE
	room.rules = {"scenario": scenario}
	room.players = run.peers
	run.arena.room_state = room
	run.callouts.sync()

func _drive() -> void:
	run = load("res://scenes/dust_run.tscn").instantiate()
	run.automated = true
	root.add_child(run)
	run.reset()
	run.set_physics_process(false)
	run.online = true
	run.friends = true
	run.local_slot = 0
	run.local_team = -1
	run.peers.append({"slot": 1, "team": 0, "position": Vector3(-32, 0, -55), "bot": false, "hp": 100})
	run.peers.append({"slot": 30, "team": 1, "position": Vector3(15, 0, -40), "bot": false, "hp": 100})
	var signals := run.callouts
	var last := Vector3(-8, 0, -32)
	_room(Rules.HUNT, {"star": 30, "marks": [last], "until": 210})
	run.change_mode(Run.Mode.MAP)
	_check(signals.objectives() == PackedVector3Array([last]), "last sighting")
	run.peers[1].position += Vector3(12, 0, 7)
	_check(signals.objectives()[0] == last and run.hud._ally_points().is_empty(), "movement is private")
	await _capture("hunt")
	run.arena._server_tick = 210
	signals._process(0.01)
	_check(signals.objectives().is_empty(), "sighting expires before next status")
	_room(Rules.HUNT, {"star": 30})
	_check(signals.objectives().is_empty(), "no mark means no location")
	_room(Rules.HUNT, {"star": -1, "marks": [last]})
	_check(signals.objectives().is_empty(), "no leader")
	run.local_team = 0
	_room(Rules.RELAY, {"star": 1, "carrier": 30})
	_check(signals.objectives() == PackedVector3Array([run.peers[0].position]), "red role only")
	run.peers[0].position += Vector3.RIGHT
	_check(signals.objectives()[0] == run.peers[0].position, "follow living ally")
	await _capture("relay")
	run.peers[0].hp = 0
	_check(signals.objectives().is_empty(), "dead role removed")
	run.local_team = 1
	signals.sync()
	_check(signals.objectives() == PackedVector3Array([run.peers[1].position]), "yellow role only")
	run.peers[1].team = 0
	_check(signals.objectives().is_empty(), "stale side rejected")
	run.local_team = 0
	run.layout.configure(Run.Layout.TERMINAL, true)
	run.runner.position = Vector3(-17, 0, 1)
	run.peers.clear()
	var positions := [Vector3(-12, 0, 9), Vector3(-2, 0, 3), Vector3(10, 0, 9),
		Vector3(13, 0, -8), Vector3(4, 0, -1), Vector3(-11, 0, -6)]
	_room(Rules.CLASSIC, {"marks": positions})
	_check(signals.objectives() == PackedVector3Array(positions), "six published checkpoints")
	await _capture("sites")
	run.arena.room_state.phase = Rules.RESULTS
	signals.sync()
	_check(signals.objectives().is_empty(), "results clear status")
	_room(Rules.HUNT, {"star": 30, "marks": [last]})
	signals.reset()
	_check(signals.objectives().is_empty(), "leave clears status")
	run.friends = false
	run.online = false
	signals.sync()
	_check(signals.objectives().is_empty(), "offline does not expose a stale room")
	run.free()
	if not failed:
		print("PASS objective map: static leader, allied relay, six sites, cleanup, touch=", "--touch" in OS.get_cmdline_user_args())
	quit(1 if failed else 0)
