extends "res://tests/party_client.gd"
## Fixture positions and a short phase clock exercise a real pistol death,
## observation and the next buy window with 4, 6 (--full) or 10 (--factory) clients.
const Charge = preload("res://logic/charge_match.gd")
var mode: Charge
var card := Rules.CHARGE_ONE
var origin := Vector3.ZERO
var direction := 0.0
var clients: Array[Run] = []

func _stage(game: Run, point: Vector3, yaw: float) -> void:
	var f := server.party.fighters[game.arena._peer.get_unique_id()]
	for actor: Run.Runner in [f.body, game.runner]:
		actor.reset(point)
		actor.yaw = yaw
		actor.pitch = -0.07
		actor.hp = 8

func _advance(phase: int, frames := 16) -> void:
	mode.status.until = server.party.tick + 3
	await _wait(frames)
	_check(mode.status.stage == phase and a.arena.room_state.objective.stage == phase, "phase " + str(phase))

func _fight(enabled := true) -> void:
	await _advance(Charge.Phase.FIGHT)
	var axis := Vector3(cos(direction), 0.0, sin(direction))
	_stage(a, origin - axis * 3.2, direction)
	_stage(b, origin + axis * 3.2, direction - PI)
	await _wait(96)
	b._pending.shoot = true
	await _wait(18)
	var view := a.last_duel
	_check(a.runner.hp == 0 and a.review.confirmed and a.review.weapon == Run.Ballistics.PISTOL, "authoritative shot")
	_check(a.spectator.active and a.spectator.camera.current and a.spectator.target == c.local_slot, "ally only")
	_check(not view.active and not view.camera.current and view._clip.is_empty() and not view.is_processing(), "private until result")
	_check(view._pending.is_empty() != enabled, "opt-in track")
	_check(b.last_duel._pending.is_empty() and c.last_duel._pending.is_empty(), "victim only")

func _run() -> void:
	var space := _space()
	space.add_child(server)
	space.add_child(finder)
	_check(server.listen(HOST, PORT) == OK and finder.advertise(PORT, HOST, DISCOVERY) == OK, "bind")
	a = _client(true)
	b = _client()
	c = _client()
	var d := _client()
	await _wait(5)
	await _enter(a, "Пламя")
	await _enter(b, "Стриж")
	await _enter(c, "Беркут")
	await _enter(d, "Грач")
	clients = [b, c, d]
	if "--full" in OS.get_cmdline_user_args():
		card = Rules.CHARGE
		origin = Vector3(36.5, 0.005, -29)
		direction = PI / 2.0
	elif "--factory" in OS.get_cmdline_user_args():
		card = Rules.CHARGE_FIVE
		origin = Vector3(0, 0.005, -12.6)
	else:
		origin = Vector3(0, 0.005, 10.35)
	await _card(a, card)
	while clients.size() < Rules.capacity(Rules.preset(card)) - 1:
		var extra := _client()
		await _enter(extra, "Гость %d" % clients.size())
		clients.append(extra)
	clients.append(a)
	for game in clients:
		await _lobby(game, "primary")
	await _wait(233)
	mode = server.party.variant
	var view := a.last_duel
	await _fight()
	if failed:
		return
	await _capture("teammate")
	# Let the rolling recorder expire. The kill should still play once.
	await _wait(220)
	_check(not view.active and a.spectator.target == c.local_slot, "no early release")
	await _advance(Charge.Phase.RESULT)
	_check(view.active and view.camera.current and not a.spectator.active and not b.last_duel.active, "result only")
	if failed:
		return
	var geometry: MeshInstance3D = a.get_node("DustII/Courtyards") if card == Rules.CHARGE \
			else a.layout._model.get_node(a.layout._model.geometry)
	_check(geometry.layers & view.LAYER and not (view.camera.cull_mask & 1), "only static scene")
	for actor in a.avatars.values():
		for model: VisualInstance3D in actor.find_children("*", "VisualInstance3D", true, false):
			_check(not (model.layers & view.LAYER), "live models excluded")
	var eyes := view.camera.global_position
	var axis := Vector3(cos(direction), 0.0, sin(direction))
	_check(eyes.distance_to(origin + axis * 3.2 + Vector3.UP * Run.Runner.EYE) < 0.2 \
			and view._target.global_position.distance_to(origin - axis * 3.2) < 0.2, "recorded positions")
	_stage(b, origin + axis * 6.7, 0)
	await _wait(12)
	_check(view.camera.global_position.distance_to(eyes) < 0.18, "no following live attacker")
	await _capture("recording")
	if a.mobile:
		_tap(a, Rect2(a.touch.fire - Vector2.ONE, Vector2(2, 2)))
	else:
		_key(a, KEY_SPACE)
	_check(not view.active and a.spectator.active and a.spectator.camera.current and not a.take_command().shoot, "skip")
	await _wait(16)
	_check(view._pending.is_empty() and view._clip.is_empty() and not view.active, "no repeat")
	await _advance(Charge.Phase.BUY)
	if card != Rules.CHARGE_ONE:
		await _exit_match()
		return
	await _fight()
	await _advance(Charge.Phase.RESULT)
	_check(view.active, "second replay")
	await _advance(Charge.Phase.BUY)
	_check(not view.active and not view.camera.current and not view._target.visible and view._clip.is_empty(), "buy erases playback")
	_check(a.runner.camera.current and not a.spectator.active and a.runner.hp > 0, "back to new life")
	await _capture("next")
	await _fight()
	a.options.change(a, "replay", 0)
	_check(view._pending.is_empty(), "disabled while waiting")
	await _advance(Charge.Phase.RESULT)
	_check(not view.active and a.spectator.active, "disabled at result")
	await _advance(Charge.Phase.BUY)
	await _fight(false)
	a.options.change(a, "replay", 1)
	await _advance(Charge.Phase.RESULT)
	_check(not view.active and view._pending.is_empty(), "no retroactive capture")
	await _exit_match()

func _exit_match() -> void:
	var view := a.last_duel
	for game in clients:
		game.leave_match()
	await _wait()
	_check(not view.active and not view.camera.current and not view.is_processing(), "exit")
	if not failed:
		print("PASS tactical replay, ", clients.size(), " clients, visibility, skip, buy, exit, touch=", a.mobile)
	quit(int(failed))
