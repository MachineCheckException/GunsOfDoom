extends "res://logic/first_person.gd"
## A fresh station, player and combat state per chapter. The checkpoint stores only progress.
const Station = preload("res://logic/station.gd")
const Actor = preload("res://logic/actor.gd")
const Mission = preload("res://logic/mission.gd")
const Options = preload("res://logic/arena_options.gd")
const CHAPTERS := [
	{"scene": preload("res://scenes/spillway.tscn"), "name": "Водосброс", "action": "ВКЛЮЧИ РЕЛЕ"},
	{"scene": preload("res://scenes/intake.tscn"), "name": "Водозабор", "action": "ЗАПУСТИ НАСОС"},
	{"scene": preload("res://scenes/foundry.tscn"), "name": "Литейная", "action": "ЗАПУСТИ ПЕЧЬ"},
	{"scene": preload("res://scenes/uplink.tscn"), "name": "Передатчик", "action": "ВКЛЮЧИ ПЕРЕДАТЧИК"},
]
const PROGRESS := "user://campaign.cfg"
var chapter := 0
var unlocked := 0
var selected := 0
var checkpoint := ""
var actors: Array[Actor] = []
var enemies := 0
var mission := Mission.new()

var station: Station
@onready var reactor_light: OmniLight3D = $ReactorLight
@onready var fuse_light: OmniLight3D = $FuseLight
@onready var pad: MeshInstance3D = $Extraction

func _ready() -> void:
	configure()
	var local := not automated and DisplayServer.get_name() != "headless"
	if local:
		checkpoint = PROGRESS
		unlocked = read_progress(checkpoint)
		chapter = unlocked
	var options := Options.new()
	options.read(Options.FILE if local else "", mobile)
	options.apply(self, "invert")
	for key: String in options.rows(Options.PAD_TAB):
		options.apply(self, key)
	if mobile:
		for key: String in options.rows(Options.STICKS_TAB):
			options.apply(self, key)
	if not load_chapter(chapter):
		load_chapter(0)

static func read_progress(path: String) -> int:
	var cfg := ConfigFile.new()
	if path.is_empty() or cfg.load(path) != OK:
		return 0
	var value = cfg.get_value("campaign", "unlocked", 0)
	return value if value is int and value >= 0 and value < CHAPTERS.size() else 0

func load_chapter(index: int) -> bool:
	if index < 0 or index >= CHAPTERS.size() or (index > unlocked and not automated):
		return false
	if not station or chapter != index:
		actors.clear()
		if station:
			station.free()
		station = CHAPTERS[index].scene.instantiate()
		add_child(station)
		enemies = 0
		for actor: Actor in station.get_node("Actors").get_children():
			actors.append(actor)
			if actor.enemy:
				enemies += 1
		chapter = index
	selected = chapter
	reset()
	toast("%02d / %02d   %s" % [chapter + 1, CHAPTERS.size(), CHAPTERS[chapter].name], 155)
	return true

func has_next() -> bool:
	return chapter + 1 < CHAPTERS.size()

func choose_chapter(direction: int) -> void:
	selected = posmod(selected + direction, unlocked + 1)
	hud.queue_redraw()
	touch.queue_redraw()

func _route_input(event: InputEvent) -> void:
	if mode == Mode.PAUSE and event is InputEventKey and event.pressed and not event.echo:
		var code: int = event.physical_keycode if event.physical_keycode else event.keycode
		if code in [KEY_LEFT, KEY_RIGHT]:
			choose_chapter(1 if code == KEY_RIGHT else -1)
			return
	super(event)

func change_mode(next: Mode) -> void:
	selected = chapter
	super(next)

func restart_selection() -> void:
	if selected == chapter:
		reset()
	else:
		load_chapter(selected)

func continue_round() -> void:
	if mode == Mode.WON:
		load_chapter(chapter + 1 if has_next() else 0)
	else:
		reset()

func return_to_title() -> void:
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
	mission.reset(station, CHAPTERS[chapter].action)
	reactor_light.position = mission.terminal + Vector3.UP
	fuse_light.position = mission.key_at + Vector3.UP * 0.55
	pad.position = mission.pad + Vector3.UP * 0.009
	change_mode(next)
	refresh_view()

func _physics_process(delta: float) -> void:
	if mode == Mode.PLAY:
		step(take_command(delta), delta)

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
	player.update_camera()
	for actor in actors:
		actor.animate(seconds, player.camera.global_position)
	fuse_light.visible = not mission.fuse or mission.needs_auxiliary()
	if mission.needs_auxiliary():
		fuse_light.position = mission.aux_panel.position + Vector3.UP
	fuse_light.light_energy = 1.3 + sin(seconds * 3.0) * 0.35
	reactor_light.light_color = Color("5bffd7") if mission.online else Color("ff6119")
	reactor_light.light_energy = 1.4 + sin(seconds * 4.0) * 0.24
	pad.visible = mission.online and not mission.defended()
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
	if has_next() and chapter + 1 > unlocked:
		unlocked = chapter + 1
		if not checkpoint.is_empty():
			var cfg := ConfigFile.new()
			cfg.set_value("campaign", "unlocked", unlocked)
			if cfg.save(checkpoint) != OK:
				push_warning("Could not save campaign checkpoint")
	sound.play("item")
	change_mode(Mode.WON)
