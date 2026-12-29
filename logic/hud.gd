extends "res://logic/visor.gd"

const Game = preload("res://logic/game.gd")
const TeamPanel = preload("res://logic/duel_panel.gd")
const LOGO := preload("res://art/ui/title.png")
@onready var game: Game = $"../.."
var _shade: GradientTexture2D
var dust_button := Rect2(24, 144, 192, 20)
var duel_button := Rect2(24, 167, 192, 20)
var bot_button := Rect2(24, 190, 192, 20)
var teams_button := Rect2(24, 213, 192, 20)

func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_shade = GradientTexture2D.new()
	_shade.width = 480
	_shade.height = 270
	_shade.fill_from = Vector2(0.17, 0.0)
	_shade.fill_to = Vector2(0.67, 0.036)
	_shade.gradient = Gradient.new()
	_shade.gradient.colors = PackedColorArray([Color("091623ed"), Color("09162300")])

func _draw() -> void:
	if not game.is_node_ready():
		return
	if game.mobile:
		if game.mode == Game.Mode.TITLE:
			return
		if game.mode == Game.Mode.MAP:
			draw_rect(Rect2(Vector2.ZERO, size), Color("08141df4"))
		draw_set_transform(((size - Vector2(480, 270)) * 0.5).round())
	if game.mode == Game.Mode.TITLE:
		_title()
		return
	var p := game.player
	_weapon(p, game.seconds)
	if p.hurt > 0.025:
		_damage(p)
	_crosshair(p)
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

func _title() -> void:
	draw_texture(_shade, Vector2.ZERO)
	bar(24, 10, 27, 3, GOLD)
	label(60, 8, "STATION  /  09")
	draw_texture(LOGO, Vector2(24, 21))
	var pulse := 0.078 * sin(game.seconds * 3.0)
	_choice(121, "ENTER   /   THE SPILLWAY", Color(1.0, GOLD.g + pulse, GOLD.b + pulse))
	_choice(int(dust_button.position.y), "2       /   DUST II  ROAM", PAPER)
	_choice(int(duel_button.position.y), "3       /   DEATHMATCH  1V1", AQUA)
	_choice(int(bot_button.position.y), "4       /   VS BOT  OFFLINE", GOLD)
	var teams_y := int(teams_button.position.y)
	_choice(teams_y, "5       /   TEAMS  " + TeamPanel.TEAM_FORMAT, TeamPanel.TEAM_COLORS[1])
	slant(185, 215, teams_y, 179, 209, teams_y + 19, TeamPanel.TEAM_COLORS[0])
	bar(24, 237, 186, 27, Color(DARK, 0.78))
	label(26, 241, "WASD   MOVE     MOUSE   AIM")
	label(26, 253, "LMB    FIRE     ESC     QUIT", MUTED)

func _choice(y: int, text: String, accent: Color) -> void:
	slant(24, 215, y, 24, 209, y + 19, accent)
	label(34, y + 7, text, DARK)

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
	label(12, 8, "09  /  SITE MAP")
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
		label(115, 153, "M       SOUND OFF  R        RESTART" if game.sound.muted else "M       SOUND ON   R        RESTART", MUTED)
		label(115, 167, "P       256 COLORS" if game.indexed else "P       TRUE COLOR", MUTED)
		centered(240, 184, "ESC  /  RESUME", AQUA, 2)
		centered(240, 209, "Q  /  RETURN TO TITLE", MUTED)
	else:
		var combat := game.combat
		var clock := int(game.seconds)
		var accuracy := int(combat.hits * 100.0 / maxi(1, combat.shots))
		centered(240, 61, "SIGNAL LOST" if dead else "RELAY ONLINE", CORAL if dead else AQUA, 3)
		label(132, 106, "TIME      %d:%02d" % [int(clock / 60.0), clock % 60])
		label(132, 122, "SENTRIES  %d / %d" % [combat.kills, game.enemies])
		label(132, 138, "ACCURACY  %d%%" % accuracy)
		label(132, 154, "SECRET    %d / 1" % int(game.mission.secret), GOLD)
		centered(240, 185, "ENTER  /  RETRY", GOLD, 2)
		centered(240, 210, "ESC  /  TITLE", MUTED)
