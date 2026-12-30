extends "res://tests/party_client.gd"
## Authoritative events through a real ENet room and both HUD layouts.
const Feed = preload("res://logic/highlights.gd")
const Wire = Feed.Wire
const Zones = Feed.History.Zones
const NICK := "ПерехватчикА"
const NAME := "Штурмовик-ТТ"
var draws := 0

func _hit(target: int, zone: int) -> void:
	var room := server.party
	var shooter := room.fighters[a.arena._peer.get_unique_id()]
	var enemy := room.fighters[target]
	# Spawns on Full can be over 80 m apart. Keep the staged hit within
	# actual DART range so it cannot invalidate the whole reliable batch.
	enemy.body.position = shooter.body.position + Vector3.FORWARD * 4.0
	var start := shooter.body.eye()
	var shot := Wire.shot(shooter.slot, start, PackedVector3Array([enemy.body.eye()]), shooter.body.weapon)
	_check(Wire.endpoints(shot).size() == 1, "valid staged DART shot")
	room._broadcast(shot)
	room._apply_hit(shooter, enemy, 100, zone, start)

func _run() -> void:
	var space := _space()
	space.add_child(server)
	space.add_child(finder)
	_check(server.listen(HOST, PORT) == OK and finder.advertise(PORT, HOST, DISCOVERY) == OK, "bind")
	a = _client(true)
	b = _client()
	await _wait(5)
	await _enter(a, NICK)
	await _enter(b, NAME)
	await _lobby(b, "primary")
	await _lobby(a, "primary")
	await _wait(225)
	var room := server.party
	var feed: Feed = a.highlights
	_check(a.online and a.team_mode and room.fighters.size() == 6 and not feed.visible, "team match")
	var slot := b.local_slot
	var start := room.tick
	_hit(-1 - slot - 1, Zones.BODY)
	_hit(-1 - slot - 2, Zones.LEGS)
	await _wait(6)
	_check(feed._rows.size() == 2 and feed._rows[0].rapid == 2, "server double")
	_check(feed._awards == PackedStringArray(["Двойное убийство"]) and b.highlights._awards.is_empty(), "personal double")
	if failed:
		return
	_check(feed._rows[1].tick == start, "exact tick")
	_hit(b.arena._peer.get_unique_id(), Zones.HEAD)
	await _wait(8)
	var last := feed._rows.front() as Dictionary
	_check(feed.visible and feed._rows.size() == 3 and b.highlights._rows.size() == 3, "three rows per client")
	_check(last.killer.name == NICK and last.down.name == NAME and last.zone == Zones.HEAD, "names and headshot")
	_check(last.mine and b.highlights._rows[0].mine and not b.highlights._rows[1].mine, "personal highlight")
	_check(last.killer.team == 0 and last.down.team == 1 and last.weapon == Wire.Ballistics.PISTOL, "team and weapon")
	_check(feed._awards == PackedStringArray(["Тройное убийство", "Серия из 3"]), "combined badge")
	_check(a.kills == 3 and a.income_ticks > 0 and b.deaths == 1, "existing combat feedback")
	feed._layout()
	_check(feed._boxes.size() == 3 and feed._badge.has_area(), "badges and full feed")
	if failed:
		return
	await _capture("triple")
	feed.draw.connect(func(): draws += 1)
	await process_frame
	draws = 0
	await _wait(8)
	_check(draws == 0, "static feed costs no redraws")
	var initial := feed._rows.duplicate(true)
	a.arena.elimination.emit(last.tick, slot, a.local_slot, last.weapon, Zones.HEAD)
	_check(feed._rows == initial and a.kills == 3, "ignore duplicate")
	_key(a, KEY_G)
	_check(not feed.visible and a.mode == Run.Mode.MAP, "hidden over map")
	a.navigate_back()
	_check(feed.visible, "back to game")
	if a.mobile:
		var layout = a.touch.touch_layout
		layout._hidden.jump = true
		layout.points.fire = feed._boxes[0].get_center()
		a.touch.sync_controls()
		feed._layout()
		_check(not feed._boxes.is_empty(), "moved trigger leaves space")
		for box: Rect2 in feed._boxes:
			_check(not feed._blocked(box) and not box.intersects(feed._badge), "no overlap")
		feed.queue_redraw()
		await _capture("custom")
		layout.reset()
		a.touch.sync_controls()
	var actor := room.fighters[a.arena._peer.get_unique_id()]
	room._die(actor, null)
	await _wait(6)
	_check(feed._awards.is_empty() and feed._rows.size() == 3 and feed._rows.front().attacker == -1, "fall and three-row limit")
	await _capture("fall")
	# The server no longer needs to move the bots for the presentation timer.
	server.set_physics_process(false)
	await _wait(Feed.ROW_TICKS + 4)
	_check(not feed.visible and not feed.is_processing() and feed._rows.is_empty(), "idle after expiry")
	server.set_physics_process(true)
	a.arena.elimination.emit(room.tick, slot, a.local_slot, 1, Zones.BODY)
	_check(feed._rows.front().streak == 1, "fall reset streak")
	room.scores[0] = room.rules.limit
	await _wait(22)
	_check(not feed.visible and feed._rows.is_empty() and feed._history._last == -1, "rematch starts clean")
	a.leave_match()
	b.leave_match()
	await _wait()
	a.begin_bot()
	await _wait(5)
	a.bot_match._die(a.bot_match.fighters[2], a.bot_match.fighters[1])
	_check(feed._rows.size() == 1 and feed._rows[0].killer.name == a.CALLSIGNS[0], "offline callsign")
	_check(feed._rows[0].down.id == 0 and feed._rows[0].down.name == "Бот", "bot identity")
	await _capture("practice")
	a.leave_match()
	await _wait(2)
	if not failed:
		print("PASS three HUD rows, nicknames, personal streaks, no idle redraws, touch=", a.mobile)
	quit(int(failed))
