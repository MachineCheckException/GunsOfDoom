extends "res://logic/arena_canvas.gd"
## Compact single-elimination tree, read directly from the room snapshot.
## This overlay cannot vote, switch seats or send a room command.
const Draw = preload("res://logic/tournament_bracket.gd")
const Match = preload("res://logic/tournament_match.gd")
const Rules = Match.Rules
const Mode = preload("res://logic/first_person.gd").Mode
const Front = preload("res://logic/front_menu.gd")
const PANEL := Vector2(464,252)
const BACK := Rect2(349,211,103,37)
const DRAW := ["Четвертьфиналы", "Полуфиналы", "Финал до двух побед"]
var _state := {}
var _buttons := Front.Buttons.new()
var _automatic := false
var _seen := Vector2i(-1,-1)
var _me := -1

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	size = PANEL
	hide()

func place(center: Vector2, factor: float) -> void:
	var start := (center - PANEL * factor * .5).round()
	if start != position or scale.x != factor:
		position = start
		scale = Vector2.ONE * factor
		_buttons.reset()
		queue_redraw()

func button() -> Rect2:
	return get_global_transform() * BACK

func _hit(pos: Vector2) -> int:
	return 0 if button().has_point(pos) else Front.Buttons.NONE

func watch(run, state: Dictionary) -> void:
	# Enter an intermission once, even if the player immediately dismisses
	# it. Don't interrupt an open menu or leave a new duellist in the table.
	if state.objective.stage == Match.Phase.BREAK:
		var marker := Vector2i(state.round_id, state.objective.until)
		if marker != _seen:
			_seen = marker
			if run.mode == Mode.PLAY:
				run.standings()
				open(true)
	elif run.mode == Mode.STANDINGS and run._board_from == Mode.PLAY:
		var called: bool = state.objective.stage == Match.Phase.READY and run.local_slot >= 0 \
				and not (state.objective.out & (1 << run.local_slot)) \
				and _state.get("objective", {}).get("stage") != Match.Phase.READY
		if _automatic or called:
			close()
			run.change_mode(Mode.PLAY)

func sync(state: Dictionary) -> void:
	if not state.has("bracket"):
		close()
		_state = {}
		_seen = Vector2i(-1,-1)
		return
	_state = state
	_me = Rules.player(state,state.you).get("slot",-1)
	if visible:
		queue_redraw()

func open(automatic := false) -> void:
	if _state.is_empty():
		return
	_automatic = automatic
	_buttons.reset()
	show()
	queue_redraw()

func close() -> bool:
	_automatic = false
	if not visible:
		return false
	_buttons.reset()
	hide()
	return true

func handle(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var code: int = event.physical_keycode if event.physical_keycode else event.keycode
		if code in [KEY_ESCAPE,KEY_T,KEY_SPACE,KEY_ENTER,KEY_KP_ENTER]:
			close()
			return
		if code not in [KEY_TAB, KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN]:
			return
	if _buttons.handle(event,self,_hit,1) == 0:
		close()

func _slot_name(slot: int) -> String:
	var row := Rules.by_slot(_state,slot)
	return row.name if row else _state.bracket.labels.get(slot,"Вышел")

static func _column(count: int, game: int) -> int:
	var remaining := count - game
	return 2 if remaining == 1 else (1 if remaining <= 3 else 0)

static func card(count: int, game: int) -> Rect2:
	var level := _column(count,game)
	var at := game - (count - (7 >> level))
	if count == 1:
		return Rect2(104,82,256,84)
	if count == 3:
		return Rect2(26 + (level-1)*223, (63 + at*75) if level == 1 else 100.5, 189, 57)
	return Rect2(12 + level*152, 55 + (1 << level)*38*at + ((1 << level)-1)*19, 136, 35)

func _links(games: Array) -> void:
	var early := int((games.size()+1)/2)
	for i in games.size()-1:
		var source := card(games.size(),i)
		var parent := card(games.size(),early + int(i/2))
		var a := Vector2(source.end.x,source.get_center().y)
		var b := Vector2(parent.position.x,parent.get_center().y)
		var bend := (a.x+b.x)*.5
		var winner: int = games[i].winner
		var ink := BLUE if winner == _me and _me >= 0 else (ORANGE if winner >= 0 else PRESSED)
		draw_polyline(PackedVector2Array([a,Vector2(bend,a.y),Vector2(bend,b.y),b]),ink,1.3,true)

func _fit(text: String, px: int, width: float, ink := false) -> String:
	if measure(text, px, ink) <= width:
		return text
	while text and measure(text+"…",px,ink) > width:
		text = text.left(-1)
	return text + "…"

func _pair(i: int, game: Dictionary) -> void:
	var draw: Dictionary = _state.bracket
	var count: int = draw.games.size()
	var box := card(count,i)
	var active: bool = draw.index == i
	var decided: bool = i < draw.index
	var px := 12 if count == 7 else (15 if count == 3 else 18)
	draw_rect(box, Color("433526") if active else PLATE)
	if active:
		draw_rect(box.grow(-.5),ORANGE,false,1)
	var y := box.position.y
	for side in 2:
		var slot: int = game.second if side else game.first
		var name := "Ждём пару" if slot < 0 else _slot_name(slot)
		var score := ""
		var won: bool = game.winner == slot and slot >= 0
		var bold := won or active
		var ink := CHALK if bold else LIGHT
		if slot < 0:
			name = "Без соперника" if i < int((count+1)/2) else ("Нет игрока" if decided else "Ждём пару")
			ink = Color("99a2aa")
		else:
			if slot == _me:
				ink = BLUE
				draw_rect(Rect2(box.position.x + 2,y+2,2,box.size.y*.5-4),BLUE)
			var row := Rules.by_slot(_state,slot)
			var gone: bool = row.is_empty() or row.get("left",false)
			if gone or row.get("away",false):
				ink = Color("a6adb0")
				if not decided or not won:
					score = "ушёл" if gone else "ждём"
			if score.is_empty() and (active or decided):
				if decided and won and game.left + game.right == 0:
					score = "далее"
				else:
					score = str(game.right if side else game.left)
		var h := box.size.y*.5
		var sy := y+h*.5
		var small := px-2 if score.length()>1 else px
		var width := box.size.x-19-measure(score,small,true)
		var fit := px
		while fit > 10 and measure(name,fit,bold)>width:
			fit -= 1
		caption(box.position.x+7,sy,_fit(name,fit,width,bold),fit,ink,LEFT,bold)
		caption(box.end.x-7,sy,score,small,ORANGE if won else ink,RIGHT,true)
		y += h

func _draw() -> void:
	if _state.is_empty():
		return
	var draw: Dictionary = _state.bracket
	var games: Array = draw.games
	var result: bool = _state.phase == Rules.RESULTS
	var paused: bool = _state.objective.stage == Match.Phase.WAIT
	var interval: bool = _state.objective.stage == Match.Phase.BREAK
	draw_rect(Rect2(Vector2.ZERO, PANEL), Color("15191cfc"))
	caption(12,17,"Турнир на вечер",20,CHALK,LEFT,true)
	var line := str(_state.objective.title)
	if result:
		line = _state.objective.reason
	elif paused:
		line = "Пауза  ·  ждём игрока"
	elif interval:
		line = "До следующей дуэли  ·  %d с" % _state.seconds
	else:
		line += "   ·   " + Rules.clock(_state.seconds)
	caption(451,17,_fit(line,15,275,true),15,ORANGE,RIGHT,true)
	draw_line(Vector2(12,34),Vector2(452,34),DIVIDER)
	_links(games)
	var last := -1
	for i in games.size():
		var level := _column(games.size(),i)
		if level != last:
			var x := card(games.size(),i).get_center().x
			caption(x,45,DRAW[level],11,LIGHT,MID,true)
			last = level
		_pair(i,games[i])
	var footer: String = _state.objective.detail
	if result:
		var last_game: Dictionary = games[-1]
		footer = "Счёт в финале   %d : %d" % [last_game.left,last_game.right]
		if _state.winner < 0:
			footer = "Турнир завершён"
		elif maxi(last_game.left,last_game.right) < 2:
			footer = "Техническая победа в финале"
	elif _state.objective.stage == Match.Phase.READY:
		footer = "На старт  ·  одна жизнь  ·  PULSE"
	caption(13,229,_fit(footer,13,328),13,CHALK)
	panel_button(BACK,"К итогам" if result else "К таблице",false,_buttons.held == 0,13)
	if _buttons.focus == 0:
		draw_rect(BACK.grow(-1),ORANGE,false,1)
