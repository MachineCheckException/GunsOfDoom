extends "res://tests/party_client.gd"
## Real quick-room peers. A replay must never become a camera on the live killer.
const Guns = Run.Ballistics
const Wire = Server.Wire
const Clip = preload("res://logic/skirmish.gd")

func _stage(game: Run, z: float, heading: float) -> void:
	var player := server.fighters[game.arena._peer.get_unique_id()]
	for actor: Run.Runner in [player.body, game.runner]:
		actor.reset(Vector3(36.5, 0.005, z))
		actor.yaw = heading
		actor.pitch = -0.06
		actor.hp = 8

func _duel() -> void:
	_stage(a, -33, PI / 2)
	_stage(b, -25, -PI / 2)
	await _wait(96)
	b._pending.shoot = true
	await _wait(18)
	_check(a.runner.hp == 0 and a.review.confirmed and a.review.weapon == Guns.PISTOL, "authoritative shot and cause")

func _limits() -> void:
	var clip := Clip.new()
	var event := {"victim": 0, "attacker": 1, "tick": 100, "weapon": 1}
	for i in range(0, 100, 6):
		clip.sample_quick([{"slot": 0, "hp": 100, "life": 4, "tick": i, "yaw": PI, "position": Vector3.ZERO},
			{"slot": 1, "hp": 80, "life": 5, "tick": i, "yaw": 0.0, "position": Vector3.LEFT}])
	_check(clip.last_duel(event, 0, 4).is_empty(), "missing resolving shot")
	clip.shot(99, 1, Vector3.LEFT + Vector3.UP * 1.6, PackedVector3Array([Vector3.ZERO]), 1)
	_check(not clip.last_duel(event, 0, 4).is_empty(), "coherent story")
	_check(clip.last_duel(event, 0, 6).is_empty() and clip.last_duel(event, 1, 5).is_empty(), "other life or not victim")
	clip._frames.back().life[1] = 9
	_check(clip.last_duel(event, 0, 4).is_empty(), "reused enemy slot")
	clip._frames.back().life[1] = 5
	clip._frames.back().pose[0] = Vector4(0, 0, -20.0, 0)
	_check(clip.last_duel(event, 0, 4).is_empty(), "teleport gap")
	clip.reset()
	_check(clip._frames.is_empty() and clip._volleys.is_empty(), "cleared history")

func _run() -> void:
	_limits()
	var space := _space()
	space.add_child(server)
	space.add_child(finder)
	_check(server.listen(HOST, PORT) == OK, "bind")
	a = _client(true)
	b = _client()
	await _wait(6)
	_check(a.begin_match(HOST, PORT) == OK and b.begin_match(HOST, PORT) == OK, "duel")
	await _wait(24)
	var view := a.last_duel
	await _duel()
	_check(view.active and view.camera.current and not b.last_duel.active and not a.spectator.active, "private replay")
	if not view.active:
		quit(1)
		return
	_check(view._target.alive and view._target._fall == 0.0 and view._target._hips.position.y > 0.75, "upright before hit")
	var eye := view.camera.global_position
	var actor := view._target.global_position
	_check(absf(eye.z + 25) < 0.15 and absf(actor.z + 33) < 0.15, "recorded positions")
	_check(not (view.camera.cull_mask & 1) and view.camera.cull_mask & a.get_node("DustII/Courtyards").layers, "map only")
	for model: VisualInstance3D in view._target.find_children("*", "VisualInstance3D", true, false):
		_check(model.layers == view.LAYER, "isolate recorded body")
	_stage(b, -22, PI / 2)
	await _wait(12)
	_check(view.camera.global_position.distance_to(eye) < 0.10, "live changes hidden")
	await _capture("recorded")
	if a.mobile:
		_tap(a, Rect2(a.touch.fire - Vector2.ONE, Vector2(2, 2)))
	else:
		_key(a, KEY_SPACE)
	_check(not view.active and a.runner.camera.current and not a.take_command().shoot and a.review.confirmed, "skip keeps summary")
	await _capture("summary")
	await _wait(170)
	_check(a.runner.hp == 100 and not a.review.confirmed, "respawn on time")
	await _duel()
	_check(view.active, "second replay")
	await _wait(107)
	_check(not view.active and a.runner.camera.current and a.runner.hp == 0 and a.review.confirmed, "auto-stop before respawn")
	await _wait(65)
	a.options.change(a, "replay", 0)
	await _duel()
	_check(not view.active and a.runner.camera.current and a.highlights._replay._frames.is_empty(), "privacy option")
	a.leave_match()
	b.leave_match()
	await _wait()
	_check(not view.active and view._clip.is_empty(), "cleanup")
	if not failed:
		print("PASS last encounter reconstruction, skip, clock, isolation, touch=", a.mobile)
	quit(int(failed))
