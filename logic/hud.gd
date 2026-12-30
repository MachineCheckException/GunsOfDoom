extends "res://logic/visor.gd"

const Game = preload("res://logic/game.gd")
@onready var game: Game = $"../.."

func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

func _draw() -> void:
	if not game.is_node_ready():
		return
	if game.mobile:
		if game.mode == Game.Mode.MAP:
			draw_rect(Rect2(Vector2.ZERO, size), Color("08141df4"))
		draw_set_transform(((size - Vector2(480, 270)) * 0.5).round())
	var p := game.player
	_weapon(p, game.seconds)
	if p.hurt > 0.025:
		_damage(p)
	_crosshair(p)
	if game.mode == Game.Mode.PLAY and game.mission.online and game.mission.defended():
		_warden()
	if game.mobile:
		if game.mode == Game.Mode.MAP:
			_map(p)
		elif game.mode == Game.Mode.PLAY:
			if not game.mission.prompt.is_empty():
				banner(154, game.mission.prompt.trim_prefix("[E]  "), GOLD)
			if game.note_time > 0:
				banner(46, game.note, PAPER)
		return
	_instruments(p)
	if game.mode == Game.Mode.MAP:
		_map(p)
	elif game.mode != Game.Mode.PLAY:
		_overlay()

func _warden() -> void:
	var boss := game.mission.warden
	var y := 61 if game.mobile else 49
	bar(179, y, 122, 18, Color(DARK, 0.86))
	var warning := boss.charge > 0
	centered(240, y + 2, "DODGE   /   VOLLEY" if warning else "WARDEN   %03d" % boss.hp, GOLD if warning else PAPER)
	bar(182, y + 12, 116, 3, Color("45242c"))
	bar(182, y + 12, ceili(116.0 * boss.hp / boss.WARDEN_HP), 3, CORAL)
	if warning:
		bar(182, y + 12, ceili(116.0 * (1.0 - float(boss.charge) / boss.WINDUP)), 3, GOLD)

func _instruments(p: Player) -> void:
	var gc := game.mission.color()
	var goal := game.mission.objective()
	var w := 28 + goal.length() * 6
	bar(10, 10, w, 17, Color(DARK, 0.84))
	bar(10, 10, 2, 17, gc)
	diamond(21, 18, 4, gc)
	bar(21, 18, 1, 1, gc)
	label(31, 15, goal)
	var offset := game.mission.goal() - p.position
	var bearing := wrapf(atan2(offset.z, offset.x) - p.yaw, -PI, PI)
	var px := clampi(240 + int(bearing * 248.0), w + 30, 386)
	diamond(px, 16, 6, DARK)
	diamond(px, 16, 5, gc)
	if absf(bearing) < 0.6:
		bar(px-1, 16, 3, 1, PAPER)
		bar(px, 15, 1, 3, PAPER)
	else:
		label(px + (9 if bearing > 0.0 else -13), 13, ">" if bearing > 0.0 else "<", gc)
	var tally := "%d/%d" % [game.combat.kills, game.enemies]
	w = tally.length() * 6 + 28
	bar(470-w, 10, w, 17, Color(DARK, 0.82))
	bar(475-w, 16, 12, 5, Color("4c626b"))
	bar(477-w, 15, 8, 7, Color("4c626b"))
	bar(477-w, 17, 8, 2, CORAL)
	label(492-w, 15, tally)
	_gauges(p)
	if not game.mission.prompt.is_empty():
		banner(151, game.mission.prompt, GOLD)
	if game.note_time > 0:
		banner(34, game.note, PAPER)

func _map_pt(x: float, z: float) -> Vector2:
	return (Vector2(240, 137) + (Vector2(x, z) - Vector2(23.5, 16)) * 7.6).floor()

func _map(p: Player) -> void:
	bar(0, 0, 480, 270, Color("08141deb"))
	for i in 30:
		bar(i*16, 0, 1, 270, Color("13252e"))
	for i in 17:
		bar(0, i*16, 480, 1, Color("13252e"))
	var station := game.station
	var doors := {}
	for gate in station.gates:
		doors[gate.tag] = Color("416456") if gate.raised else (AQUA if gate.tag == 2 else GOLD)
	var pos := _map_pt(p.position.x, p.position.z)
	for i in station.survey.size():
		var e := station.survey[i]
		var a := _map_pt(e.x, e.y)
		var b := _map_pt(e.z, e.w)
		var tag := station.survey_tags[i]
		var color := Color("dbdfca") if a.distance_to(pos) < 38 else Color("62747b")
		if tag > 0:
			color = doors[tag]
		elif tag == -1:
			color = Color("3e5558")
		draw_rect(Rect2(a.min(b), (a - b).abs() + Vector2.ONE), color)
	var dest := game.mission.goal()
	var g := _map_pt(dest.x, dest.z)
	diamond(int(g.x), int(g.y), 6, game.mission.color())
	diamond(int(g.x), int(g.y), 3, game.mission.color())
	for actor in game.actors:
		if actor.awake and actor.hp > 0:
			var dot := _map_pt(actor.position.x, actor.position.z)
			draw_rect(Rect2(dot - Vector2.ONE, Vector2(3, 3)), CORAL)
	var face := Vector2.from_angle(p.yaw)
	for side in [-1, 1]:
		var fin: Vector2 = pos - face * 4 + face.orthogonal() * side * 4
		draw_line(pos + face * 8, fin, PAPER, 1)
		draw_line(pos, fin, PAPER, 1)
	bar(0, 0, 480, 22, DARK)
	bar(0, 250, 480, 20, DARK)
	label(12, 8, "%02d  /  %s" % [game.chapter + 1, game.CHAPTERS[game.chapter].title])
	label(12, 257, game.mission.objective(), game.mission.color())
	label(367, 257, "TAP TO CLOSE" if game.mobile else "TAB   CLOSE MAP", MUTED)
	label(338, 8, "SIMULATION PAUSED", GOLD)

func _overlay() -> void:
	var dead := game.mode == Game.Mode.DEAD
	bar(0, 0, 480, 270, Color(DARK, 0.70))
	bar(90, 39, 300, 192, DARK)
	bar(90, 39, 300, 2, CORAL if dead else GOLD)
	if game.mode == Game.Mode.PAUSE:
		centered(240, 58, "PAUSED", PAPER, 3)
		label(115, 97, "WASD    MOVE       SHIFT    RUN", MUTED)
		label(115, 111, "MOUSE   AIM        LMB      FIRE", MUTED)
		label(115, 125, "E       USE        1 / 2    WEAPON", MUTED)
		label(115, 139, "TAB     MAP        F11      FULLSCREEN", MUTED)
		label(115, 153, "M       SOUND OFF  P        PALETTE" if game.sound.muted else "M       SOUND ON   P        PALETTE", MUTED)
		var action := "RESTART" if game.selected == game.chapter else "START"
		var pick := "< %02d   %s >" % [game.selected + 1, game.CHAPTERS[game.selected].title]
		label(115, 167, "R       %s    %s" % [action, pick], GOLD)
		centered(240, 184, "ESC  /  RESUME", AQUA, 2)
		centered(240, 209, "Q  /  RETURN TO TITLE", MUTED)
	else:
		var combat := game.combat
		var clock := int(game.seconds)
		var accuracy := int(combat.hits * 100.0 / maxi(1, combat.shots))
		var more := game.has_next()
		var title := "CHAPTER CLEAR" if more else "CAMPAIGN CLEAR"
		centered(240, 61, "SIGNAL LOST" if dead else title, CORAL if dead else AQUA, 3)
		label(132, 106, "TIME      %d:%02d" % [int(clock / 60.0), clock % 60])
		label(132, 122, "SENTRIES  %d / %d" % [combat.kills, game.enemies])
		label(132, 138, "ACCURACY  %d%%" % accuracy)
		label(132, 154, "SECRET    %d / 1" % int(game.mission.secret), GOLD)
		var action := "NEXT CHAPTER" if more else "START OVER"
		centered(240, 185, "ENTER  /  " + ("RETRY" if dead else action), GOLD, 2)
		centered(240, 210, "R  /  RETRY      ESC  /  TITLE", MUTED)
