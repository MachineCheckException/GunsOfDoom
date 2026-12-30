extends SceneTree
## Navigation and progression use an isolated checkpoint. Each chapter also
## has an independent route test that reaches the exit with regular input.
const Game = preload("res://logic/game.gd")
var game: Game
var failed := false

func _initialize() -> void:
	game = load("res://scenes/main.tscn").instantiate()
	game.automated = true
	root.add_child(game)
	_run.call_deferred()

func check(ok: bool, subject: String) -> void:
	if not ok:
		failed = true
		printerr("FAIL campaign ", subject, " at ", game.chapter, " ", game.mode)

func key(code: int) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = true
	game._input(event)

func accept() -> void:
	if game.mobile:
		game.touch._menu_touch(game.touch._area(1).get_center())
	else:
		key(KEY_ENTER)

func _run() -> void:
	await physics_frame
	var file := "user://test-campaign-%d.cfg" % OS.get_process_id()
	game.checkpoint = file
	check(game.chapter == 0 and game.unlocked == 0, "fresh")
	check(not game.load_chapter(-1) and not game.load_chapter(Game.CHAPTERS.size()), "bad index")
	for index in Game.CHAPTERS.size():
		check(game.chapter == index and game.mode == game.Mode.PLAY, "advanced")
		check(game.actors.size() == game.station.get_node("Actors").get_child_count(), "actor count")
		check(game.unlocked == index and game.selected == index, "selection")
		check(game.ticks == 0 and game.player.hp == 100 and not game.player.shotgun, "fresh player")
		check(not game.mission.online and not game.mission.fuse and game.combat.kills == 0, "fresh mission")
		game.hurt(999, game.player.position)
		check(game.mode == game.Mode.DEAD, "death")
		accept()
		check(game.chapter == index and game.player.hp == 100 and game.mode == game.Mode.PLAY, "retry")
		var station: WeakRef = weakref(game.station)
		game.victory()
		check(game.read_progress(file) == mini(index + 1, Game.CHAPTERS.size() - 1), "checkpoint")
		await process_frame
		accept()
		await physics_frame
		check(station.get_ref() == null, "last chapter removed")
	check(game.chapter == 0 and game.unlocked == Game.CHAPTERS.size() - 1, "finale")
	key(KEY_ESCAPE)
	if game.mobile:
		game.touch._menu_touch(game.touch._chapter_arrow(-1).get_center())
	else:
		key(KEY_LEFT)
	check(game.mode == game.Mode.PAUSE and game.selected == game.unlocked, "choose last chapter")
	await process_frame
	if game.mobile:
		accept()
	else:
		key(KEY_R)
	check(game.chapter == game.unlocked and game.mode == game.Mode.PLAY, "launch selection")
	var cfg := ConfigFile.new()
	cfg.set_value("campaign", "unlocked", 999)
	cfg.save(file)
	check(game.read_progress(file) == 0, "unavailable chapters")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(file))
	if not failed:
		print("PASS campaign transitions, restart, pause selector and save ", Game.CHAPTERS.size(), " touch=", game.mobile)
	quit(int(failed))
