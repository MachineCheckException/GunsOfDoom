extends SceneTree
## The route test fights him normally. Here pin down the telegraph, fan and reset.
const Game = preload("res://logic/game.gd")
const Actor = preload("res://logic/actor.gd")
var game: Game
var failed := false

func _initialize() -> void:
	game = load("res://scenes/main.tscn").instantiate()
	game.automated = true
	game.chapter = 3
	root.add_child(game)
	_run.call_deferred()

func check(ok: bool, subject: String) -> void:
	if not ok:
		failed = true
		printerr("FAIL Warden ", subject)

func _run() -> void:
	await physics_frame
	var boss := game.mission.warden
	var face := boss.sprite.texture.get_image()
	check(boss.hp == Actor.WARDEN_HP and boss.is_warden, "role")
	check(face.get_size() == Vector2i(80, 80) and face.get_pixel(10, 23).a > 0.9 and face.get_pixel(68, 23).a > 0.9, "armoured silhouette")
	game.player.position = boss.position + Vector3.LEFT * 2.0
	check(game.sight(boss.center(), game.player.eye()), "firing line")
	game.mission.online = true
	game.refresh_view()
	check(not game.pad.visible and game.mission.goal() == boss.position, "guarded pad")
	boss.delay = 0
	boss.awake = true
	boss.tick(game, 1)
	check(boss.charge == Actor.WINDUP, "telegraph")
	for i in Actor.WINDUP - 1:
		boss.tick(game, 1)
	check(game.combat.bolts.is_empty(), "premature volley")
	boss.tick(game, 1)
	var bolts := game.combat.bolts
	check(bolts.size() == 3, "fan")
	if bolts.size() == 3:
		check(bolts[0].velocity.z * bolts[2].velocity.z < 0 and is_zero_approx(bolts[1].velocity.z), "angles")
		check(is_equal_approx(bolts[0].velocity.length(), bolts[1].velocity.length()), "speed")
	game.combat.hit(boss, Actor.WARDEN_HP)
	game.refresh_view()
	check(game.pad.visible and game.mission.goal() == game.mission.pad, "pad available")
	game.reset()
	check(boss.hp == Actor.WARDEN_HP and game.combat.bolts.is_empty() and not game.pad.visible, "restart")
	game.load_chapter(0)
	check(game.mission.warden == null and game.mission.aux_panel == null, "chapter references")
	if not failed:
		print("PASS Warden telegraph, three projectiles, extraction and restart")
	quit(int(failed))
