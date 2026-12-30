extends "res://tests/party_lobby.gd"
## Exercise the real catalogue, read-only rules page and table. Wire limits
## are intentionally reused for kills, capture count, points and rounds.
const Labels = preload("res://logic/party_labels.gd")
const Watch = preload("res://logic/spectator.gd")
const Charge = preload("res://logic/charge_match.gd")
const Waves = preload("res://logic/survival_match.gd")
const Mission = preload("res://logic/mission_match.gd")
const Cup = preload("res://logic/tournament_match.gd")

class Table extends "res://logic/party_board.gd":
	var reading := false
	var captions: Array[String] = []

	func caption(x: float, y: float, text: String, px: int, ink := CHALK,
			anchor := LEFT, bold := false, outline := false) -> void:
		if reading:
			captions.append(text)
		else:
			super.caption(x, y, text, px, ink, anchor, bold, outline)

	func labels() -> Array[String]:
		captions.clear()
		reading = true
		_header()
		_summary()
		reading = false
		return captions

var table := Table.new()

func _expected(id: int) -> String:
	match id:
		Rules.GUN_GAME, Rules.QUICK_RACE, Rules.TRIO: return "Пройти 6 этапов"
		Rules.CHAMBER, Rules.CHAMBER_MID, Rules.ROYALE: return "Один выживший"
		Rules.HUNT: return "До 20 очков"
		Rules.JUGGER, Rules.HEAVY_BOTS: return "До 12 очков"
		Rules.RELAY: return "Пройти 2 круга"
		Rules.INFECTION, Rules.INFECTED_BOTS: return "Выжить до конца"
		Rules.SURVIVAL: return "Отбить 5 волн"
		Rules.POINT, Rules.MOVING: return "До 90 очков"
		Rules.FLAGS: return "До 3 доставок"
		Rules.PAYLOAD: return "Пройти 3 рубежа"
		Rules.CHARGE_ONE, Rules.CHARGE, Rules.CHARGE_FIVE: return "Выиграть 4 раунда"
		Rules.TOURNAMENT: return "Финал до 2 побед"
		Rules.MISSION: return "Выйти вдвоём"
		Rules.ESCAPE: return "Вывезти кейс"
		Rules.BARRAGE: return "До 6 убийств"
		Rules.CLASSIC, Rules.SHIFT, Rules.PAIRS, Rules.MIRROR: return "До 25 убийств"
		Rules.WARMUP, Rules.TERMINAL_BRAWL: return "До 20 убийств"
		Rules.WEEKEND, Rules.WEEKEND_FIVE: return "До 50 убийств"
		Rules.LONG_DUEL, Rules.SNIPERS, Rules.SNIPER_PAIRS, Rules.ROOF_KNIVES, Rules.HEADS, Rules.PRECISION:
			return "До 10 убийств"
	return ""

func _save(label: String) -> void:
	if photos.is_empty():
		return
	await process_frame
	RenderingServer.force_draw(false)
	var frame := root.get_texture().get_image()
	_check(frame.save_png(photos.path_join(label + ".png")) == OK, "capture " + label)

func _card(id: int, guest: bool, capture: bool) -> void:
	var r := Rules.preset(id)
	var state := _fixture(2, 2 if guest else 1, Rules.co_op(r) or r.mode == Rules.FFA)
	state.rules = r
	state.round_id = id + 1
	var label := Rules.title(id) + (" guest" if guest else " host")
	var goal := _expected(id)
	_check(not goal.is_empty(), label + " missing expectation")
	_check(Rules.valid(r), label + " rules")
	table.hide()
	panel.show()
	panel.update_state(state)
	var line := panel._details(r)
	_check(panel.measure(panel._summary(r), 12) + panel.measure(line, 12) <= 386, label + " catalogue width")
	_check(panel.measure(Labels.note(r), 10) <= Lobby.COLUMN - 20, label + " footnote width")
	if id:
		_check(panel._value("limit") == goal, label + " goal")
		_check(panel.measure(goal, 13, true) <= 155, label + " goal width")
	if not goal.contains("убийств"):
		_check(not line.contains("убийств"), label + " wrong unit")
	if Rules.co_op(r):
		_check(not panel._value("size").contains(" на ") and panel._value("bots") == "Противники", label + " co-op")
	if id in [Rules.POINT, Rules.FLAGS, Rules.MOVING, Rules.HUNT, Rules.JUGGER, Rules.HEAVY_BOTS,
			Rules.CHARGE, Rules.CHARGE_ONE, Rules.CHARGE_FIVE, Rules.RELAY, Rules.ESCAPE]:
		_check(line.contains(goal.to_lower()), label + " picker goal")
	if capture:
		await _save("card_%02d" % id)
	_tap("options")
	var page := panel.options
	_check(page.visible and page._editing == (not guest and not id), label + " access")
	if id:
		_check(page._field_title("limit") == "Цель" and page._value("limit") == goal, label + " inspection")
		_check(page._value("minutes") == panel._value("minutes"), label + " duration")
		_check(page._value("size") == panel._value("size"), label + " participants")
		_check(not page._value("arsenal").contains("DART + DART"), label + " duplicate pistol")
		_check(page._get_value("headshots") == (id in [Rules.HEADS, Rules.PRECISION]), label + " headshots")
		_check(page._get_value("devices") == (Rules.charge(r) or id == Rules.SURVIVAL), label + " devices")
	if Rules.charge(r):
		_check(page._value("cash") == "250" and page._value("minutes") == "%d с" % int(Charge.BATTLE / Wire.HZ), label + " budget/time")
	if id == Rules.SURVIVAL:
		_check(page._value("minutes") == "%d с" % int(Waves.BUY / Wire.HZ), label + " buy time")
	if id == Rules.MISSION:
		_check(page._value("minutes") == "%d мин" % int(Mission.LIMIT / Wire.HZ / 60), label + " deadline")
	if id == Rules.TOURNAMENT:
		_check(page._value("minutes") == "%d с" % int(Cup.PLAY / Wire.HZ), label + " round time")
	if capture:
		await _save("rules_%02d" % id)
		if id == Rules.CHARGE:
			for tab in ["guns", "combat"]:
				var point := page.button(tab).get_center()
				_press(point, true)
				_press(point, false)
				_check(page._page == tab, tab + " page")
				await _save(tab)
	_key(KEY_ESCAPE)
	_check(not page.visible and not panel._choosing, label + " close")
	panel.hide()
	state.phase = Rules.LIVE
	state.objective = {"stage": 1, "points": {}}
	state.seconds = 62
	table.show()
	table.update_state(state)
	var captions := table.labels()
	_check(goal in captions, label + " table " + str(captions))
	_check("01:02" in captions, label + " clock")
	if capture:
		await _save("table_%02d" % id)

func _sides() -> void:
	var state := _fixture(4)
	state.phase = Rules.LIVE
	state.seconds = 51
	state.rules = Rules.preset(Rules.CHARGE)
	state.objective = {"stage": 1}
	for round_number in 7:
		state.red = round_number / 2
		state.yellow = round_number - state.red
		var red := "Атака" if round_number < 3 else "Защита"
		var yellow := "Защита" if round_number < 3 else "Атака"
		table.update_state(state)
		_check("Красные — %s     Жёлтые — %s" % [red.to_lower(), yellow.to_lower()] in table.labels(), "table side")
		var before := Watch._observer_clock(state, 1)
		_check(before.contains(yellow) and before.ends_with("00:51"), "yellow observer")
		_check(Watch._observer_clock(state, 0).contains(red), "red observer")
		state.objective.stage = 2
		state.objective.title = "Установка на B"
		_check(Watch._observer_clock(state, 1) == before, "hidden plant")
		state.objective.stage = 3
		var armed := Watch._observer_clock(state, 1)
		_check(armed.contains("Заряд") and panel.measure(armed, 10, true) + 28 <= 236, "public charge clock")
		state.objective.stage = 1
	state.red = 2
	state.yellow = 1
	state.objective.stage = 5
	_check(Labels.role(state, 0) == "Атака", "third round still shows previous attackers")
	state.rules = Rules.preset(Rules.PAYLOAD)
	for i in 2:
		state.objective.stage = i + 1
		_check(Labels.role(state, i) == "Атака" and Labels.role(state, 1 - i) == "Защита", "escort role")
	state.rules = Rules.preset(Rules.SURVIVAL)
	_check(Watch._observer_clock(state, 0) == "Волна 2 из 5", "wave instead of team score")
	state.rules = Rules.preset(Rules.CHAMBER)
	_check(Watch._observer_clock(state, -1).contains("Один патрон"), "last life")

func _maps_and_limits() -> void:
	for id in [Rules.POINT, Rules.MOVING, Rules.FLAGS]:
		for arena: int in Rules.objective_arenas(id):
			for count: int in Rules.squad_sizes(id):
				var r := Rules.preset(id)
				Rules.set_arena(r, arena)
				r.size = count
				if Rules.valid(r):
					_check(Rules.arena_title(arena) in panel._summary(r), "voted map")
					_check("%d×%d" % [count, count] in panel._details(r), "current size")
	var custom := Rules.defaults()
	custom.limit = 0
	custom.bot_limit = 2
	_check(Labels.goal(custom) == "По времени" and Labels.bot_status(custom) == "До 2", "custom limits")
	custom.limit = 100
	custom.minutes = 0
	_check(Labels.duration(custom) == "Без лимита" and Labels.goal(custom) == "До 100 убийств", "untimed")
	custom.arsenal = 1
	custom.kit = 5
	_check(Labels.loadout(custom) == "DART", "single pistol")
	_check(Labels.loadout(Rules.preset(Rules.CHAMBER)) == "DART + нож", "chamber kit")
	_check(Labels.loadout(Rules.preset(Rules.BARRAGE)) == "HAMMER", "barrage kit")

func _run() -> void:
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	root.content_scale_size = Vector2i(480, 270)
	var view := Control.new()
	root.add_child(view)
	view.add_child(panel)
	view.add_child(table)
	panel.action.connect(func(what, args): events.append({"what": what, "args": args}))
	var cards := Rules.presets()
	_check(cards.size() >= 38 and Rules.BARRAGE in cards, "published set")
	for extent: Vector2 in [Vector2(420, 240), Vector2(585, 270), Vector2(480, 270)]:
		view.size = extent
		for id: int in cards:
			await _card(id, false, false)
			var capture := extent == Vector2(480, 270) and id in [Rules.FLAGS, Rules.RELAY, Rules.MOVING,
					Rules.SURVIVAL, Rules.CHARGE, Rules.BARRAGE, Rules.MISSION, Rules.INFECTION]
			await _card(id, true, capture)
	_sides()
	_maps_and_limits()
	_check(events.is_empty(), "inspection changed the room")
	if not failed:
		print("PASS party labels checks=", checks, " cards=", cards.size(), " touch=", mobile)
	quit(1 if failed else 0)
