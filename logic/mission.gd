extends RefCounted
## Mission state, proximity prompts and inventory upgrades.
const Actor = preload("res://logic/actor.gd")
const Player = preload("res://logic/player.gd")
const Station = preload("res://logic/station.gd")
const Sound = preload("res://logic/sound.gd")
const Gate = preload("res://logic/lift_gate.gd")
const Combat = preload("res://logic/combat.gd")
var action := "RESTART RELAY"
var fuse := false
var online := false
var warden: Actor
var auxiliary := false
var aux_panel: Marker3D
var secret := false
var prompt := ""
var key_at: Vector3
var terminal: Vector3
var pad: Vector3

func reset(station: Station, task := "RESTART RELAY") -> void:
	action = task
	fuse = false
	online = false
	auxiliary = false
	aux_panel = station.get_node_or_null("AuxTerminal")
	warden = station.get_node_or_null("Actors/Warden")
	secret = false
	prompt = ""
	key_at = station.get_node("Actors/Fuse").position
	terminal = station.get_node("Terminal").position
	pad = station.get_node("Pad").position

func needs_auxiliary() -> bool:
	return fuse and aux_panel != null and not auxiliary

func defended() -> bool:
	return warden != null and warden.hp > 0

func goal() -> Vector3:
	if online and defended():
		return warden.position
	if needs_auxiliary():
		return aux_panel.position
	return pad if online else (terminal if fuse else key_at)

func objective() -> String:
	if online and defended():
		return "STOP THE WARDEN"
	if needs_auxiliary():
		return "START AUX FEED"
	return "REACH EXTRACTION" if online else (action if fuse else "FIND THE FUSE")

func color() -> Color:
	if online and defended():
		return Color("ff7458")
	return Color("9fe879") if online else (Color("ffad43") if fuse else Color("58f3e5"))

func collect(game, item: Actor) -> void:
	var p: Player = game.player
	if Combat.flat_distance(p.position, item.position) >= 0.63:
		return
	if not game.sight(p.eye(), item.center()):
		return
	match item.kind:
		"cells":
			if p.cells >= 150:
				return
			game.toast("PULSE CELLS  +%d" % mini(30, 150 - p.cells))
			p.cells = mini(150, p.cells + 30)
		"medkit":
			if p.hp >= 100:
				return
			game.toast("MED KIT  +%d" % mini(35, 100 - p.hp))
			p.hp = mini(100, p.hp + 35)
		"shells":
			if p.shells >= 40:
				return
			game.toast("SHELLS  +%d" % mini(8, 40 - p.shells))
			p.shells = mini(40, p.shells + 8)
		"scatter":
			p.shotgun = true
			p.shells = mini(40, p.shells + 12)
			p.select(2, game.sound)
			game.toast("SCATTERGUN  /  TAP WEAPON TO SWITCH" if game.mobile else "SCATTERGUN  /  1  2  TO SWITCH")
		"shield":
			if p.armor >= 100:
				return
			game.toast("ARMOR  +%d" % mini(60, 100 - p.armor))
			p.armor = mini(100, p.armor + 60)
		"fuse":
			fuse = true
			game.toast("FUSE ACQUIRED  /  GATE UNLOCKED", 185)
		_:
			return
	item.hide()
	game.sound.play("item")

func _within_reach(game, box: Rect2) -> bool:
	var player: Player = game.player
	var here := Vector2(player.position.x, player.position.z)
	var near := here.clamp(box.position, box.end)
	var offset := near - here
	var dist := offset.length()
	if dist >= 1.72:
		return false
	var look := Vector2.from_angle(player.yaw)
	if dist > 0.65 and offset.normalized().dot(look) < 0.08:
		return false
	near -= offset.normalized() * 0.035
	return game.sight(player.eye(), Vector3(near.x, player.eye().y, near.y))

func _panel(game, at: Vector3) -> bool:
	return _within_reach(game, Rect2(Vector2(at.x, at.z) - Vector2.ONE * 0.5, Vector2.ONE))

func interact(game, use: bool) -> void:
	prompt = ""
	var station: Station = game.station
	if online and Combat.flat_distance(game.player.position, pad) < 1.02:
		if defended():
			prompt = "EXIT LOCKED  /  STOP THE WARDEN"
		else:
			game.victory()
		return
	if needs_auxiliary() and _panel(game, aux_panel.position):
		prompt = "[E]  START AUX FEED"
		if use:
			auxiliary = true
			prompt = ""
			game.toast("AUX ONLINE  /  START FURNACE", 155)
			game.sound.play("switch")
		return
	if fuse and not online and _panel(game, terminal):
		if needs_auxiliary():
			prompt = "LOCKED  /  AUX POWER REQUIRED"
			return
		prompt = "[E]  " + action
		if use:
			online = true
			prompt = ""
			station.paints["core"].set_shader_parameter("online", true)
			game.toast("ONLINE  /  " + objective(), 180)
			game.sound.play("switch")
		return
	for door: Gate in station.gates:
		if door.raised or not _within_reach(game, door.box):
			continue
		if door.tag == 2 and not fuse:
			prompt = "LOCKED  /  FIND CYAN FUSE"
		elif door.tag == 3 and not online:
			prompt = "LOCKED  /  " + objective()
		else:
			prompt = "[E]  REMOVE GRILLE" if door.tag == 4 else "[E]  OPEN DOOR"
			if use:
				door.raised = true
				prompt = ""
				game.sound.play_at("hatch", door.position)
				if door.tag == 4:
					secret = true
					game.toast("SECRET  /  MAINTENANCE VAULT")
		return
