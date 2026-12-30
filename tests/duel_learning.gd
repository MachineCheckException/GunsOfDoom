extends "res://tests/bot_routes.gd"
## Real Dust collision, real solo deaths and the same pilot used for the
## full route suite. West spawn can reach lower tunnels from either end.
const Solo = preload("res://logic/bot_match.gd")
var room := Solo.new()
var checks := 0

func _initialize() -> void:
	super()
	root.add_child(room)

func _check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL duel learning ", why)

func _route(nav: Solo.DuelPilot, start: int, end: int) -> PackedInt64Array:
	var space := actor.get_world_3d().direct_space_state
	return nav._lanes.get_id_path(nav._anchor(space, Spawns.feet(start)), nav._anchor(space, Spawns.feet(end)))

func _navigation(delta: float) -> void:
	var nav := room._brain
	var other := Solo.DuelPilot.new()
	var human: Solo.Fighter = room.fighters[1]
	var bot: Solo.Fighter = room.fighters[2]
	var normal := _route(nav, 0, 4)
	var ambush := Spawns.feet(2)
	var doorway := nav._anchor(room._space, ambush)
	_check(doorway in normal, "first route crosses the exposed entrance")
	for attempt in 2:
		bot.body.position = ambush + Vector3.RIGHT * attempt * 0.35
		room._apply_hit(human, bot, 200, 0, human.body.eye())
		room._die(bot, human)
		_check(bot.deaths == attempt + 1 and human.kills == attempt + 1, "one loss per life")
		room._spawn(bot)
		if not attempt:
			_check(_route(nav, 0, 4) == normal and nav.exposed.is_empty(), "single loss is not a pattern")
	var detour := _route(nav, 0, 4)
	_check(doorway in nav.exposed and doorway not in detour and not detour.is_empty(), "second loss changes lane")
	_check(normal[1] != detour[1] and _route(other, 0, 4) == normal, "different exit, private memory")
	_check(not _route(nav, 0, 2).is_empty(), "ambushed destination still accessible")
	# Walking the alternative route tests the corners as well as the graph.
	brain = nav
	_duel(0, 4, delta)
	_check(doorway not in nav._path and not nav._path.is_empty(), "pilot followed the alternative")
	# A fresh enemy life cannot inherit the last aim or an unfinished burst.
	room._apply_hit(bot, human, 200, 0, bot.body.eye())
	room._spawn(human)
	_check(nav.exposed.is_empty() and _route(nav, 0, 4) == normal, "win clears the penalty")
	_check(not nav._aim.is_finite() and nav._rounds == 0, "fresh reacquisition")
	actor.reset(Spawns.feet(0))
	target.reset(Spawns.feet(4))
	_check(not nav.decide(actor, target, delta).shoot and not _exposed(), "no fire through a wall")
	nav.lost(room._space, ambush)
	nav.lost(room._space, Spawns.feet(7))
	_check(nav.exposed.is_empty(), "unrelated loss")
	nav.lost(room._space, Spawns.feet(7) + Vector3.UP * 1.5)
	_check(nav.exposed.is_empty(), "different floor")
	nav.lost(room._space, ambush)
	nav.lost(room._space, ambush)
	room._die(bot, null)
	_check(nav.exposed.is_empty() and not nav.last_loss.is_finite(), "fall is not an ambush")

func _physics_process(delta: float) -> bool:
	if actor.get_physics_process_delta_time() <= 0:
		return false
	room.start()
	room._rng.seed = 1234
	_navigation(delta)
	if not failures:
		print("PASS duel learning, ", checks, " checks, alternate exit, real duel in ", ticks, " ticks")
	quit(int(failures > 0))
	return false
