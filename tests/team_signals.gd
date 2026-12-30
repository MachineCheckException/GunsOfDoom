extends SceneTree
## Confirmed public events only. No sockets or hidden player transforms.
const Marks = preload("res://logic/signal_marks.gd")
const Run = preload("res://logic/dust_run.gd")
const Rules = preload("res://logic/party_rules.gd")
const Kind = Marks.Kind
var run: Run
var checks := 0
var failed := false
var captures := ""

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if "--photos" in args:
		captures = ProjectSettings.globalize_path(args[args.find("--photos") + 1])
		DirAccess.make_dir_recursive_absolute(captures)
	_drive.call_deferred()

func _check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		printerr("FAIL team signals: ", message)
		failed = true

func _capture(label: String) -> void:
	if captures.is_empty():
		return
	await RenderingServer.frame_post_draw
	_check(root.get_texture().get_image().save_png(captures.path_join(label + ".png")) == OK, "photo")

func _room() -> void:
	run.online = true
	run.friends = true
	run.local_slot = 0
	run.local_team = 0
	run.arena.room_state = {"phase": Rules.LIVE, "seconds": 126, "rules": Rules.preset(Rules.WEEKEND),
			"players": [{"slot": 0, "name": "Паша"}, {"slot": 1, "name": "ШирокийШрифт"},
					{"slot": 2, "name": "Артур"}, {"slot": 30, "name": "Соперник"}]}
	run.change_mode(Run.Mode.PLAY)

func _history() -> void:
	var board := run.callouts
	for sender in [-1, 3, 29, 30, 59, 60]:
		_check(not board.receive(sender, 0, Kind.HERE, Vector3.ZERO), "invalid or opposing sender")
	for team in [-1, 1, 2]:
		_check(not board.receive(1, team, Kind.HERE, Vector3.ZERO), "wrong side")
	for invalid in [-1, 6, 250]:
		_check(not board.receive(1, 0, invalid, Vector3.ZERO), "invalid command")
	for pos in [Vector3.INF, Vector3(NAN, 1, 1), Vector3(80, 90, 250)]:
		_check(not board.receive(1, 0, Kind.ENEMY, pos), "invalid coordinate")
	_check(not board.visible and board.messages.rows.is_empty(), "invalid events ignored")
	var mark := Vector3(0, 0, -4)
	_check(board.receive(1, 0, Kind.ENEMY, mark), "enemy sighting")
	run.peers.append({"slot": 30, "hp": 100, "team": 1, "bot": false, "position": mark})
	run.peers[0].position = Vector3(6, 2, -11)
	_check(board.messages.rows[0].at == mark, "sighting stays still")
	_check(board.receive(1, 0, Kind.A, mark), "second mark")
	run.ticks += 100
	_check(board.receive(1, 0, Kind.ENEMY, Vector3.LEFT), "update")
	_check(board.messages.rows.size() == 2 and board.messages.rows[0].at == Vector3.LEFT, "replace, not duplicate")
	_check(board.receive(1, 0, Kind.HELP, mark), "third mark")
	_check(board.messages.rows.size() == 2 and board.messages.rows[1].kind == Kind.ENEMY, "oldest evicted")
	_check(board.receive(0, 0, Kind.COVER, mark), "own")
	_check(board.messages.rows.size() == 3 and board.messages.rows[0].author == "Вы", "per-sender limit")
	run.ticks += Marks.TICKS - 1
	board._process(0.01)
	_check(board.messages.rows.size() == 3, "alive until the last tick")
	run.ticks += 1
	board._process(0.01)
	_check(board.messages.rows.is_empty() and not board.is_processing(), "four seconds")
	run.peers.clear()

func _privacy() -> void:
	var board := run.callouts
	_check(board.receive(1, 0, Kind.HELP, Vector3.ZERO), "normal teammate")
	run.local_team = 1
	board.sync()
	_check(board.messages.rows.is_empty(), "side changed")
	_check(not board.receive(30, 1, Kind.HERE, Vector3.ZERO), "slot does not match assigned team")
	run.arena.room_state.players[0].team = 1
	_check(board.receive(30, 1, Kind.HERE, Vector3.ZERO), "objective assigns sides")
	run.arena.room_state.players[3].away = true
	_check(not board.receive(30, 1, Kind.HERE, Vector3.ZERO), "disconnected player")
	run.arena.room_state.rules.mode = Rules.FFA
	board.sync()
	_check(not board.visible and board.messages.rows.is_empty(), "FFA never sees team signals")
	run.arena.room_state.phase = Rules.RESULTS
	_check(not board.receive(30, 1, Kind.HELP, Vector3.ZERO), "results")
	run.friends = false
	run.local_team = 0
	_check(board.receive(29, 0, Kind.HERE, Vector3.ZERO), "30v30")
	_check(not board.receive(30, 0, Kind.HERE, Vector3.ZERO), "other 30v30 side")
	run.online = false
	board.reset()
	_check(not board.receive(1, 0, Kind.HELP, Vector3.ZERO), "offline remote event")
	_room()

func _display() -> void:
	var board := run.callouts
	var camera := run.runner.camera
	var points := [camera.to_global(Vector3(-2, -1, -8)), camera.to_global(Vector3(-6, 0, 12)),
			camera.to_global(Vector3(9, 0, -4))]
	for i in 3:
		_check(board.receive([0, 1, 2][i], 0, [Kind.A, Kind.HELP, Kind.ENEMY][i], points[i]), "visible command")
	var blocked := Rect2(board.size * 0.5 - Vector2(43, 41), Vector2(86, 82))
	for edge: Vector2 in [Vector2(-30, 1), blocked.get_center(), Vector2(1000, 10)]:
		var area := Rect2(Vector2.ZERO, board.size).grow_individual(-8, -45, -8, -45)
		var box := board._place(edge, area)
		_check(box.has_area() and area.encloses(box) and not box.intersects(blocked), "safe label position")
	await _capture("play")
	if not captures.is_empty():
		_check(board._boxes.size() >= 2, "directional labels visible")
		for i in board._boxes.size():
			_check(not blocked.intersects(board._boxes[i]), "reticle free")
			for j in i:
				_check(not board._boxes[j].intersects(board._boxes[i]), "stacked without overlap")
	run.change_mode(Run.Mode.MAP)
	_check(not board.visible, "only projected signals on map")
	await _capture("map")
	run.change_mode(Run.Mode.PAUSE)
	_check(not board.visible, "menu hidden")
	run.change_mode(Run.Mode.PLAY)
	run.runner.hp = 0
	run.ticks += 1
	board._process(0.01)
	_check(not board.visible, "no live markers over elimination")
	run.ticks = 0
	board._process(0.01)
	_check(board.messages.rows.is_empty(), "old round ticks")

func _drive() -> void:
	run = load("res://scenes/dust_run.tscn").instantiate()
	run.automated = true
	root.add_child(run)
	run.reset()
	run.set_physics_process(false)
	_room()
	_history()
	_privacy()
	await _display()
	run.free()
	if not failed:
		print("PASS team signals: ", checks, " checks, teams, privacy, replacement, expiry, touch=", "--touch" in OS.get_cmdline_user_args())
	quit(1 if failed else 0)
