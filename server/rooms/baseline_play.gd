extends "res://server/rooms/meetings.gd"
## One two-seat match. The driver releases both rooms only after seeing
## concurrent live matches, confirmed inputs, damage and an elimination.
func _run() -> void:
	var gate := OS.get_environment("DUSK_TEST_GATE")
	_check(scenario == "duel" and bridge.is_empty() and FileAccess.file_exists(gate), "local driver")
	for i in 2:
		await _add()
		if failed:
			return
	var rules := Rules.preset(Rules.LONG_DUEL)
	var host := _host()
	_check(host.room_action("config", rules), "select duel")
	await _until(func(): return seats.all(func(c): return c.room_state.rules == rules), "shared rules")
	layout.configure(Rules.arena(rules), false)
	_check(seats[1].room_action("ready", {"ready": true}), "guest ready")
	await _until(func(): return host.room_state.can_start, "votes")
	_check(host.room_action("start"), "start")
	await _until(func(): return seats.all(func(c): return c.phase() == Rules.LIVE and c.frames >= 7), "live")
	for seat in seats:
		seat.playing = true
	await _until(_scored, "first elimination", 50)
	if failed:
		return
	for seat in seats:
		_check(seat.distance >= 0.5 and seat.acknowledged, "movement and input ACK")
	_check(seats.any(func(c): return c.shots > 0 and c.hits > 0), "weapon events")
	var before := seats[0].frames
	print("BASELINE READY")
	await _until(func(): return not FileAccess.file_exists(gate), "release", 70)
	_check(seats[0].frames > before and seats.all(func(c): return c.phase() == Rules.LIVE), "still playing")
	for seat in seats:
		seat.playing = false
		seat.leave()
	for i in 48:
		await physics_frame
	print("BASELINE PASS")
	quit()
