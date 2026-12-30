extends RefCounted
## Mission state, proximity prompts and inventory upgrades.
const Actor = preload("res://logic/actor.gd")
const Player = preload("res://logic/player.gd")
const Station = preload("res://logic/station.gd")
const Sound = preload("res://logic/sound.gd")
const Gate = preload("res://logic/lift_gate.gd")
const Combat = preload("res://logic/combat.gd")
var action := "ВКЛЮЧИ РЕЛЕ"
var fuse := false
var online := false
var warden: Actor
var auxiliary := false
var aux_panel: Marker3D
var secret := false
enum Hint { NONE, LOCKED, SWITCH, DOOR, GRATE }
var hint := Hint.NONE
var prompt := ""

var key_at: Vector3
var terminal: Vector3
var pad: Vector3

func _hint(kind := Hint.NONE, text := "") -> void:
	hint = kind
	prompt = text

func reset(station: Station, task := "ВКЛЮЧИ РЕЛЕ") -> void:
	action = task
	fuse = false
	online = false
	auxiliary = false
	aux_panel = station.get_node_or_null("AuxTerminal")
	warden = station.get_node_or_null("Actors/Warden")
	secret = false
	_hint()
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
		return "УНИЧТОЖЬ СТРАЖА"
	if needs_auxiliary():
		return "ПОДАЙ ПИТАНИЕ"
	return "ДОЙДИ ДО ВЫХОДА" if online else (action if fuse else "НАЙДИ ПРЕДОХРАНИТЕЛЬ")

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
			game.toast("ПАТРОНЫ PULSE  +%d" % mini(30, 150 - p.cells))
			p.cells = mini(150, p.cells + 30)
		"medkit":
			if p.hp >= 100:
				return
			game.toast("ЗДОРОВЬЕ  +%d" % mini(35, 100 - p.hp))
			p.hp = mini(100, p.hp + 35)
		"shells":
			if p.shells >= 40:
				return
			game.toast("ДРОБЬ  +%d" % mini(8, 40 - p.shells))
			p.shells = mini(40, p.shells + 8)
		"scatter":
			p.shotgun = true
			p.shells = mini(40, p.shells + 12)
			p.select(2, game.sound)
			game.toast("ДРОБОВИК  /  НАЖМИ НА ОРУЖИЕ ДЛЯ СМЕНЫ" if game.mobile else "ДРОБОВИК  /  СМЕНИ ОРУЖИЕ КЛАВИШАМИ 1 И 2")
		"shield":
			if p.armor >= 100:
				return
			game.toast("ЩИТ  +%d" % mini(60, 100 - p.armor))
			p.armor = mini(100, p.armor + 60)
		"fuse":
			fuse = true
			game.toast("ПРЕДОХРАНИТЕЛЬ ВЗЯТ  /  ВОРОТА ОТКРЫТЫ", 185)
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
	_hint()
	var station: Station = game.station
	if online and Combat.flat_distance(game.player.position, pad) < 1.02:
		if defended():
			_hint(Hint.LOCKED, "ВЫХОД ЗАКРЫТ  /  УНИЧТОЖЬ СТРАЖА")
		else:
			game.victory()
		return
	if needs_auxiliary() and _panel(game, aux_panel.position):
		_hint(Hint.SWITCH, "[E]  ПОДАТЬ ПИТАНИЕ")
		if use:
			auxiliary = true
			_hint()
			game.toast("ЕСТЬ ПИТАНИЕ  /  ЗАПУСТИ ПЕЧЬ", 155)
			game.sound.play("switch")
		return
	if fuse and not online and _panel(game, terminal):
		if needs_auxiliary():
			_hint(Hint.LOCKED, "НУЖНО ПИТАНИЕ ОТ ВТОРОГО ПУЛЬТА")
			return
		_hint(Hint.SWITCH, "[E]  " + action)
		if use:
			online = true
			_hint()
			station.paints["core"].set_shader_parameter("online", true)
			game.toast("ГОТОВО  /  " + objective(), 180)
			game.sound.play("switch")
		return
	for door: Gate in station.gates:
		if door.raised or not _within_reach(game, door.box):
			continue
		if door.tag == 2 and not fuse:
			_hint(Hint.LOCKED, "ЗАКРЫТО  /  НАЙДИ ГОЛУБОЙ ПРЕДОХРАНИТЕЛЬ")
		elif door.tag == 3 and not online:
			_hint(Hint.LOCKED, "ЗАКРЫТО  /  " + objective())
		else:
			if door.tag == 4:
				_hint(Hint.GRATE, "[E]  СНЯТЬ РЕШЁТКУ")
			else:
				_hint(Hint.DOOR, "[E]  ОТКРЫТЬ ДВЕРЬ")
			if use:
				door.raised = true
				_hint()
				game.sound.play_at("hatch", door.position)
				if door.tag == 4:
					secret = true
					game.toast("СЕКРЕТ  /  ТЕХНИЧЕСКИЙ ОТСЕК")
		return
