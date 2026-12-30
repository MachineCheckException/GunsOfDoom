extends SceneTree
## Exercise with a real Runner, all guns, mixed keyboard and touch input,
## no match, lobby or network. The host integration has a separate test.
const Session = preload("res://logic/range_session.gd")
const Sheet = preload("res://logic/range_panel.gd")
const Data = preload("res://logic/arena_range.gd")
const Rules = preload("res://logic/ballistics.gd")
const Runner = preload("res://logic/runner.gd")
const Sound = preload("res://logic/sound.gd")
const Zones = preload("res://logic/hit_zones.gd")
const GEOMETRY := "res://art/range/geometry.res"
var session := Session.new()
var interface := CanvasLayer.new()
var desert := Environment.new()
var actor: Runner
var sound := Sound.new()
var hits: Array[Vector4i] = []
var orders := 0
var failures := 0
var step := 0

func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL ", message)

func _initialize() -> void:
	var node := preload("res://scenes/player.tscn").instantiate()
	node.set_script(Runner)
	actor = node
	sound.muted = true
	root.add_child(actor)
	root.add_child(sound)
	root.add_child(interface)
	root.add_child(session)
	session.impact.connect(func(h: int, zone: int, armor: int, kill: bool):
		hits.append(Vector4i(h, zone, armor, int(kill))))
	session.armory_requested.connect(func(): orders += 1)

func _key(code: Key) -> bool:
	var key := InputEventKey.new()
	key.physical_keycode = code
	key.pressed = true
	return session.handle(key)

func _press(pos: Vector2, down: bool, cancel := false, id := 4) -> void:
	var event := InputEventScreenTouch.new()
	event.position = pos
	event.index = id
	event.pressed = down
	event.canceled = cancel
	_check(session.handle(event), "unclaimed pointer %s" % event.position)

func _tap(button: Rect2) -> void:
	var p := session.panel._offset + session.panel._scale * button.get_center()
	_press(p, true)
	_press(p, false)

func _controls() -> void:
	var toolbar := session.panel.toolbar.get_center()
	_press(toolbar, true)
	_press(toolbar, false, true)
	_check(session.playing, "cancel opened the sheet")
	_press(toolbar, true)
	_press(toolbar, false)
	_check(session.panel.detailed and not session.playing, "tap did not open sheet")
	var before := session.drill.elapsed
	session.tick(10)
	_check(session.fire(actor.eye(), actor.shot_directions()).is_empty(), "fired while paused")
	_check(session.drill.elapsed == before, "clock moved while paused")
	for i in Data.DISTANCES.size():
		_tap(Sheet.distance_box(i))
		_check(session.drill.metres == Data.DISTANCES[i], "distance %d" % i)
	for i in Data.SHIELDS.size():
		_tap(Sheet.shield_box(i))
		_check(session.drill.shield == Data.SHIELDS[i] and session.drill.armor == Data.SHIELDS[i], "shield %d" % i)
	var place := session.panel._offset + session.panel._scale * Sheet.SLIDE.get_center()
	_press(place, true)
	_press(place, false, false, 5)
	_check(not session.drill.moving, "wrong pointer released toggle")
	_press(place, false)
	_check(session.drill.moving, "rail not enabled")
	_tap(Sheet.RESUME)
	session.tick(.4)
	_check(session.target.position.x > .8 and session.panel.measured == 40, "not moving")
	_check(_key(KEY_BRACKETRIGHT) and session.drill.metres == 1, "forward wrap")
	_check(_key(KEY_BRACKETLEFT) and session.drill.metres == 40, "reverse wrap")
	_check(_key(KEY_TAB) and session.panel.detailed, "keyboard sheet")
	_tap(Sheet.SLIDE)
	_tap(Sheet.distance_box(3))
	_tap(Sheet.shield_box(0))
	_check(session.drill.report.shots == 5, "lost previous report")
	_tap(Sheet.CLEAR)
	_check(session.drill.report.shots == 0 and session.target.history.is_empty(), "clear missed marks")
	actor.position = Vector3(3, .04, 1)
	actor.velocity = Vector3.ONE
	_tap(Sheet.RETURN)
	_check(actor.position == Data.START and actor.velocity.is_zero_approx(), "return to line")
	_check(session.playing and not session.panel.detailed, "return left paused")
	_check(_key(KEY_B) and orders == 1, "B does not open armory")
	_key(KEY_TAB)
	_tap(Sheet.ARMORY)
	_check(orders == 2 and session.playing, "armory action")
	_key(KEY_TAB)
	_check(_key(KEY_ESCAPE) and session.playing, "escape")
	_check(not _key(KEY_ESCAPE), "blocked host pause")
	session.set_playing(false)
	_check(not session.panel.visible and not _key(KEY_B), "misrouted menu input")
	session.set_playing(true)

func _shoot() -> void:
	_check(session.active and session.playing and session.panel.visible, "session inactive")
	_check(actor.collision_mask == Data.MASK and actor.owned_mask == Rules.ALL_WEAPONS, "setup")
	var origin := actor.eye()
	var front := -actor.camera.global_basis.z
	var dist := session.distance(origin, front, 70)
	_check(dist > 9.5 and dist < 10, "missing rangefinder contact")
	_check(is_equal_approx(session.distance(origin, front, 4), 4), "rangefinder through wall")
	for i in 5:
		var end := session.fire(origin, actor.shot_directions())
		_check(end.size() == 1 and absf(origin.distance_to(end[0]) - dist) < .02, "unclipped shot")
		session.tick(10.0 / 70)
	_check(hits.size() == 5 and hits[0] == Vector4i(22, Zones.BODY, 0, 0), "feedback")
	_check(hits.size() == 5 and hits.back() == Vector4i(12, Zones.BODY, 0, 1), "lethal")
	_check(session.target.history.size() == 5 and session.drill.report.kills == 1, "shot record")
	_controls()
	for id in range(1, Rules.WEAPON_COUNT + 1):
		actor.select(id, sound)
		session.tick(.02)
		_check(session.drill.weapon == id and actor.ammo() == Rules.capacity(id), "armory selection %d" % id)
		_check(session.drill.metres == (1 if id == Rules.BLADE else 10), "blade range at %d" % id)
	session.restart()
	_check(session.playing and session.drill.report.shots == 0 and actor.weapon == Rules.WEAPON_COUNT, "restart")
	_check(actor.position == Data.START and session.panel.measured == 10, "restart point")

func _physics_process(_dt: float) -> bool:
	if session.get_physics_process_delta_time() <= 0:
		return false
	var world := session.get_world_3d()
	match step:
		0:
			_check(not ResourceLoader.has_cached(GEOMETRY), "preloaded range")
			world.environment = desert
			actor.world_mask(9)
			session.start(actor, interface)
			_check(world.environment != desert and ResourceLoader.has_cached(GEOMETRY), "missing gallery")
		1:
			_shoot()
			session.stop()
			_check(world.environment == desert and actor.collision_mask == 9, "environment leak")
			_check(not session.active and not _key(KEY_TAB), "input after stop")
			_check(session.get_child_count() == 0, "collision leak")
		2:
			if interface.get_child_count():
				return false
			_check(not ResourceLoader.has_cached(GEOMETRY), "graphics leak")
			session.start(actor, interface, false)
			_check(world.environment == desert and not ResourceLoader.has_cached(GEOMETRY), "drawing on headless path")
			session.stop()
			session.stop()
			print("FAIL " if failures else "PASS ", "range session, weapons=", Rules.WEAPON_COUNT, ", errors=", failures)
			quit(1 if failures else 0)
			return true
	step += 1
	return false
