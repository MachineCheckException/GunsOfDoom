extends "res://tests/objective_targets.gd"
## Real viewport, weapons, HUD and room events, without sockets.
const Income = Run.Ballistics.Income
const Zones = Run.HitZones
const HZ = Run.ArenaLink.Wire.HZ

func _capture(label: String) -> void:
	run.hud._sync_state(false)
	run.highlights._layout()
	var feed := run.highlights
	_check(feed._boxes.size() == 3, label + ": three visible rows")
	_check(feed._badge.has_area(), label + ": streak still visible")
	for box in feed._boxes:
		_check(not feed._blocked(box) and not feed._badge.intersects(box), label + ": feed and controls")
	_check(not feed._blocked(feed._badge), label + ": badge and controls")
	_check(run.hud._reload_width > 0, label + ": reload gauge")
	_clear_labels()
	if captures.is_empty():
		return
	run.hud.queue_redraw()
	run.highlights.queue_redraw()
	run.callouts.queue_redraw()
	await process_frame
	await process_frame
	RenderingServer.force_draw(false)
	_check(run.callouts._boxes.size() >= run.callouts.targets.rows.size(), "all world goals visible")
	_check(root.get_texture().get_image().save_png(captures.path_join(label + ".png")) == OK, "photo")

func _clear_labels() -> void:
	var marks := run.callouts
	var area := Rect2(Vector2.ZERO, marks.size)
	if run.mobile:
		area = run.touch.touch_layout.safe
	area = area.grow_individual(-8, -45, -8, -45)
	marks._boxes.clear()
	for i in marks.targets.rows.size():
		var row := marks.targets.rows[i]
		var point := row.at as Vector3
		var text := "%s   %d м" % [row.name, roundi(point.distance_to(run.runner.position))]
		var aim := run.runner.camera.unproject_position(point + Vector3.UP*1.12)
		var box := marks._place(aim, area, Vector2(23 + ceili(marks.measure(text, 10, true)), 18))
		_check(box.has_area(), "objective fits " + row.name)
		if box.has_area():
			_check(not box.intersects(Rect2(marks.size * .5 + Vector2(-40,27),Vector2(80,18))), "clear reload")
			marks._boxes.append(box)
	marks._boxes.clear()

func _exercise() -> void:
	var state := run.arena.room_state
	for player: Dictionary in state.players:
		player.id = player.slot + 1
		player.team = int(player.slot >= 30)
	state.players[0].name = "ПерехватчикА"
	for i in 3:
		if i != 0:
			state.players.append({"id": 31+i, "slot": 30+i, "name": "Штурмовик-ТТ", "team": 1})
		run.arena.elimination.emit(101+i,30+i,0,1,Zones.HEAD)
	run.runner.equip_fixed(1)
	run.runner.swap = 0.0
	run.runner.magazines[0] = 9
	run.runner.tick_reload(true)
	run.runner.reload_ticks >>= 1
	run._refresh_camera()
	run.team_scores = [83,88]
	run.frag_label = "В голову    Штурмовик-ТТ"
	run.toast(run.frag_label,91)
	run._income(Income.KILL,100)
	run.arena._server_tick = 120
	var goals := Layout.objectives(Layout.FACTORY)
	state.rules = Rules.preset(Rules.MOVING)
	_status(Rules.MOVING, {"title": "КРАСНЫЕ", "detail": "Скоро смена · смотрите 2",
			"marks": [goals.center,goals.b], "until": 120+5*HZ})
	run.callouts.receive(1,0,Kind.HELP,goals.a)
	await _capture("goals")
	var lines: PackedStringArray = run.hud._status_lines()
	_check(lines[0] == "Точка 2 через 5 с" and lines[1] == run.frag_label + "    +100 очк.", "timer and combined personal credit")
	for t in range(5,0,-1):
		_check(run.hud._point_seconds() == t, "whole seconds")
		run.arena._server_tick += HZ - 1
		_check(run.hud._point_seconds() == t, "no early switch")
		run.arena._server_tick += 1
	_check(run.hud._point_seconds() == 0, "expired point")
	run.arena._server_tick = 120 + 3*HZ
	run._income(Income.ASSIST,75)
	run.toast("Щит пробит",65)
	await _capture("assist")
	lines = run.hud._status_lines()
	_check(lines[0] == "Точка 2 через 2 с" and lines[1] == "Помощь    +75 очк.", "deadline before incidental notice")
	if run.mobile:
		var layout = run.touch.touch_layout
		layout.toggle("jump")
		var fire: Vector2 = layout.clamp_center("fire", Vector2(layout.toolbar.end.x + 37, 76))
		layout.move("fire", fire)
		_check(layout.points.fire == fire and not layout.enabled("jump"), "changed layout")
		run.touch.sync_controls()
		run.highlights._layout()
		await _capture("custom")
		run.equipment.slot.present(preload("res://logic/ordnance.gd").FRAG)
		_check(run.equipment.slot.visible, "grenade on screen")
		await _capture("gear")
		_check(layout.points.fire == fire and not layout.enabled("jump"), "saved layout untouched")
	state.rules = Rules.preset(Rules.CHARGE)
	state.seconds = 5
	_status(Rules.CHARGE, {"stage": 4, "title": "Снятие", "detail": "Красные · обезвредьте заряд на B",
			"marks":[goals.a,goals.b,goals.b], "progress":67,"total":5*HZ,"until":120+5*HZ})
	await _capture("defuse")
	lines = run.hud._status_lines()
	_check(lines[0] == state.objective.detail and lines[1] == "Помощь    +75 очк.", "tactical instructions and credit")
	_check(run.hud._point_seconds() == -1, "discard stale point timer")
	var long_label := "В голову    " + "Ш".repeat(12) + "    +100 очк."
	var cropped: String = run.hud._fit_note(long_label, 10, 104)
	_check(cropped.ends_with("+100 очк.") and run.hud.measure(cropped,10,true) <= 104, "crop nickname first")
	state.objective = {"wounded": 2}
	run.hud._sync_state(false)
	_check(run.hud._status_lines()[0].begins_with("Союзник ранен"), "priority for wounded player")
	state.objective = {"wounded": 1}
	_check(run.hud._status_lines()[0].begins_with("Вы ранены"), "priority for local injury")
	state.objective = {}
	run.runner.hp = 0
	_check(run.hud._status_lines() == PackedStringArray(["","Помощь    +75 очк."]), "posthumous assist")
	run.runner.hp = 100
	run.income_ticks = 0
	run.hud._sync_state(false)
	_check(run.hud._status_lines()[0] == "Щит пробит", "normal notices return")
