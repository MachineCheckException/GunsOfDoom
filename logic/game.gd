extends "res://logic/first_person.gd"
## The Spillway campaign.
const Station = preload("res://logic/station.gd")
const Actor = preload("res://logic/actor.gd")
const Mission = preload("res://logic/mission.gd")
var actors: Array[Actor] = []
var enemies := 0
var mission := Mission.new()

@onready var station: Station = $Spillway
@onready var reactor_light: OmniLight3D = $ReactorLight
@onready var fuse_light: OmniLight3D = $FuseLight
@onready var pad: MeshInstance3D = $Extraction

func _ready() -> void:
	for actor: Actor in station.get_node("Actors").get_children():
		actors.append(actor)
		if actor.enemy:
			enemies += 1
	configure()
	var args := OS.get_cmdline_user_args()
	var direct_dust := mobile or "--dust" in args or "--connect" in args or "--bot" in args or "--team" in args
	if direct_dust and not automated and not get_tree().has_meta("dust_started"):
		get_tree().set_meta("dust_started", true)
		get_tree().set_meta("bot_dust", "--bot" in args)
		get_tree().set_meta("deploy_dust", mobile)
		hud.hide()
		set_physics_process(false)
		switch_scene("res://scenes/dust_run.tscn")
		return
	reset(Mode.PLAY if "--play" in args and not get_tree().has_meta("dust_started") else Mode.TITLE)

func title_input(key: int, left: bool, accept: bool, event: InputEvent) -> void:
	if key == KEY_5 or (left and hud.teams_button.has_point(event.position)):
		start_teams()
	elif key == KEY_4 or (left and hud.bot_button.has_point(event.position)):
		start_bot()
	elif key == KEY_3 or (left and hud.duel_button.has_point(event.position)):
		start_dust(true)
	elif key == KEY_2 or (left and hud.dust_button.has_point(event.position)):
		start_dust(false)
	elif accept or left or key in [KEY_1, KEY_SPACE]:
		reset(Mode.PLAY)
	elif key == KEY_ESCAPE:
		_request_exit()

func start_bot() -> void:
	get_tree().set_meta("bot_dust", true)
	start_dust(false)

func start_teams() -> void:
	get_tree().set_meta("teams_dust", true)
	start_dust(false)

func start_dust(duel: bool) -> void:
	get_tree().set_meta("deploy_dust", true)
	get_tree().set_meta("join_dust", duel)
	switch_scene("res://scenes/dust_run.tscn")

func play_key(key: int) -> void:
	if key in [KEY_SPACE, KEY_E]:
		_pending.interact = true

func reset(next := Mode.PLAY) -> void:
	seconds = 0.0
	ticks = 0
	note = ""
	note_time = 0
	rng.seed = 124679
	sound.stop_all()
	combat.reset()
	station.reset()
	player.reset(station.get_node("Start").position)
	for actor in actors:
		var zone := station.room_at(actor.home)
		var lux := zone.brightness if zone else 200
		actor.reset(rng, clampf((lux + 35.0) / 255.0, 0.79, 1.0))
	mission.reset(station)
	reactor_light.position = mission.terminal + Vector3.UP
	fuse_light.position = mission.key_at + Vector3.UP * 0.55
	pad.position = mission.pad + Vector3.UP * 0.009
	change_mode(next)
	refresh_view()

func _physics_process(delta: float) -> void:
	if mode == Mode.TITLE:
		seconds += delta
		station.animate(seconds, delta)
		refresh_view()
	elif mode == Mode.PLAY:
		step(take_command(), delta)

func step(cmd: Command, delta: float) -> void:
	if mode != Mode.PLAY:
		return
	ticks += 1
	seconds = ticks / 70.0
	note_time = maxi(0, note_time - 1)
	station.animate(seconds, delta)
	player.tick(cmd, station, sound)
	if cmd.shoot and player.cooldown == 0:
		combat.shoot()
	if mode == Mode.PLAY:
		mission.interact(self, cmd.interact)
	if mode == Mode.PLAY:
		for i in actors.size():
			var actor := actors[i]
			if not actor.visible:
				continue
			if actor.collectible:
				mission.collect(self, actor)
			else:
				actor.tick(self, i)
		combat.tick(delta)
	refresh_view()

func refresh_view() -> void:
	if mode == Mode.TITLE:
		player.camera.global_position = Vector3(9.55, 0.66, 17.35)
		player.camera.rotation = Vector3(0.06, -PI / 2.0 + 0.17 - sin(seconds * 0.24) * 0.065, 0)
	else:
		player.update_camera()
	for actor in actors:
		actor.animate(seconds, player.camera.global_position)
	fuse_light.visible = not mission.fuse
	fuse_light.light_energy = 1.3 + sin(seconds * 3.0) * 0.35
	reactor_light.light_color = Color("5bffd7") if mission.online else Color("ff6119")
	reactor_light.light_energy = 1.4 + sin(seconds * 4.0) * 0.24
	pad.visible = mission.online
	palette.visible = indexed
	hud.queue_redraw()

func hurt(amount: int, from: Vector3) -> void:
	if mode != Mode.PLAY:
		return
	player.damage(amount, from)
	sound.play("hurt")
	if player.hp == 0:
		change_mode(Mode.DEAD)

func victory() -> void:
	sound.play("item")
	change_mode(Mode.WON)
