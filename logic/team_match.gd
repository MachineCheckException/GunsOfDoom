extends "res://logic/arena_match.gd"
## Positive keys are ENet clients. Each bot has a unique negative key derived
## from its slot. Replacing the controller never adds another actor.
const Brain = preload("res://logic/team_brain.gd")
const Routes = Brain.Routes
const Board = Routes.Board
const Bases = preload("res://logic/team_spawns.gd")
const Hearing = preload("res://logic/weapon_acoustics.gd")

# Everyone on a side sees the same roster. Rebuild it once per change, then
# let each bot check visibility and spacing from its own point of view.
class Roster:
	var alive: Array[Runner] = []
	var listeners: Array[Fighter] = []

var _sides: Array[Roster] = [Roster.new(), Roster.new()]
var _solo := Roster.new()
var _alone: Array[Runner] = []
var _commands: Array[Command] = []
var _contacts_dirty := true
var pings := preload("res://logic/team_ping.gd").new()
var humans := 0
var _brains: Array[Brain] = []
var _bot_skill := 1
var _bot_arena := 0
var _board: Board
var _routes: Routes

func _ready() -> void:
	super._ready()
	scores = [0, 0]
	for slot in Wire.TEAM_SLOTS:
		_brains.append(Brain.new())
		_commands.append(Command.new())

func configure_bots(skill := 1, arena_id := 0, board: Board = null) -> bool:
	if not fighters.is_empty() or skill < Brain.Skill.PRACTICE or skill > Brain.Skill.EXPERT:
		return false
	if arena_id != Board.FULL:
		if not board:
			for child in get_children():
				if child is Board and child.arena == arena_id:
					board = child
					break
		if not board or board.arena != arena_id or not Board.DATA.has(arena_id):
			return false
	# A smaller room may not reuse all the previous slots. Drop their
	# references to the old graph too, even when only humans are joining.
	if _routes:
		for brain in _brains:
			brain._pilot.routes = null
			brain._pilot._lanes = brain._full_map
	_board = board
	_routes = null
	_bot_skill = skill
	_bot_arena = arena_id
	return true

func set_smoke_test(test: Callable) -> void:
	pings.smoke = test
	# A true result blocks perception and fire, never movement or sound.
	for brain in _brains:
		brain._pilot.smoke_test = test

func _active_bot(slot: int) -> Fighter:
	if slot < 0 or slot >= Wire.TEAM_SLOTS:
		return null
	var f: Fighter = fighters.get(-1 - slot)
	return f if f and f.bot and f.body.hp > 0 and not f.eliminated else null

func bot_order(slot: int, point: Vector3, priority := 50, ttl := 2.0,
		role := &"move", watch := Vector3.INF) -> bool:
	return _active_bot(slot) != null and _brains[slot].order(point, priority, ttl, role, watch)

func bot_clear_order(slot: int) -> void:
	if _active_bot(slot):
		_brains[slot].task.clear()

func bot_at_goal(slot: int) -> bool:
	var f := _active_bot(slot)
	return f != null and _brains[slot].task.arrived(f.body.position)

func bot_has_contact(slot: int) -> bool:
	if not _active_bot(slot):
		return false
	var brain := _brains[slot]
	return brain._focus != null and brain._pilot._aim.is_finite()

func bot_melee(slot: int, enabled := true) -> bool:
	var f := _active_bot(slot)
	if not f or (enabled and not f.body.has_weapon(Ballistics.BLADE)):
		return false
	_brains[slot].melee_only = enabled
	return true

func bot_mark(team: int, at: Vector3, ttl := 4.0, responders := 2) -> int:
	if team < 0 or team > 1 or not at.is_finite() or not is_finite(ttl) or ttl <= 0.0:
		return 0
	_refresh_contacts()
	var choices: Array[Fighter] = []
	for f in _sides[team].listeners:
		var brain := _brains[f.slot]
		if not f.eliminated and brain.task.priority <= Brain.Order.MARK:
			choices.append(f)
	choices.sort_custom(func(a: Fighter, b: Fighter) -> bool:
		return a.body.position.distance_squared_to(at) < b.body.position.distance_squared_to(at))
	var count := clampi(responders, 0, choices.size())
	for i in count:
		_brains[choices[i].slot].mark(at, ttl)
	return count

func bot_avoid(team: int, at: Vector3, radius: float, ttl: float) -> int:
	if team < -1 or team > 1 or not at.is_finite() or not is_finite(radius) or radius <= 0.0:
		return 0
	if not is_finite(ttl) or ttl <= 0.0:
		return 0
	_refresh_contacts()
	var count := 0
	var limit := radius + Runner.RUN * ttl + 1.5
	for side in 2:
		if team >= 0 and team != side:
			continue
		for f in _sides[side].listeners:
			if f.body.position.distance_squared_to(at) <= limit * limit and not f.eliminated:
				count += int(_brains[f.slot].task.avoid(f.body.position, at, radius, ttl))
	return count

func noise(team: int, at: Vector3, radius: float, kind := &"alarm", source: Runner = null) -> void:
	if radius <= 0.0 or not is_finite(radius) or team < -1 or team > 1 or not at.is_finite():
		return
	if _contacts_dirty:
		_refresh_contacts()
	# Cheap broad phase at the feet. Allow for the listener's head height
	# before testing exact distance and cover at the eye.
	var bound := (radius + 2.0) * (radius + 2.0)
	if team < 0:
		for listener in _solo.listeners:
			if listener.body != source and listener.body.position.distance_squared_to(at) < bound:
				_brains[listener.slot].hear(listener.body, at, radius, kind)
	for side in 2:
		if side == team:
			continue
		for listener in _sides[side].listeners:
			if listener.body.position.distance_squared_to(at) < bound:
				_brains[listener.slot].hear(listener.body, at, radius, kind)

func weapon_noise(team: int, at: Vector3, weapon: int, event := &"shot") -> void:
	noise(team, at, Hearing.radius(weapon, event), Hearing.kind(weapon, event))

func _footfall(at: Vector3, speed: float, crouched: bool, landing: bool, team: int,
		source: Runner = null) -> void:
	var radius := 4.5 if crouched else clampf(2.0 + 2.15 * speed, 3.0, 18.0)
	noise(team, at + Vector3.UP * 0.24, 21.0 if landing else radius, &"land" if landing else &"step", source)

func _fire(f: Fighter, active: Array) -> void:
	if not f.body.can_fire():
		return
	var weapon := f.body.weapon
	var origin := f.body.eye()
	super._fire(f, active)
	weapon_noise(f.team, origin, weapon)

func claim(id: int, team: int) -> Fighter:
	if team not in [0, 1] or id <= 0 or fighters.has(id):
		return null
	var first := team * Wire.TEAM_SIZE
	var player: Fighter
	if fighters.is_empty():
		# Use the same slot numbers on all clients regardless of connection order.
		for slot in Wire.TEAM_SLOTS:
			var f := _create_fighter(id if slot == first else -1 - slot, slot)
			if slot == first:
				player = f
	else:
		for slot in range(first, first + Wire.TEAM_SIZE):
			var key := -1 - slot
			if fighters.has(key):
				player = fighters[key]
				_replace(player, id)
				break
	if player:
		humans += 1
		print("TEAMS JOIN team=", team, " slot=", player.slot, " humans=", humans, " bots=", Wire.TEAM_SLOTS - humans)
	return player

func release(id: int) -> void:
	if id <= 0 or not fighters.has(id):
		return
	var f := fighters[id]
	humans -= 1
	print("TEAMS LEAVE team=", f.team, " slot=", f.slot, " humans=", humans)
	if humans > 0:
		_replace(f, -1 - f.slot)
	else:
		# No unattended simulation when both teams consist entirely of bots.
		for member: Fighter in fighters.values():
			member.body.queue_free()
		fighters.clear()
		_invalidate_contacts()
		scores.fill(0)

func _replace(f: Fighter, new_id: int) -> void:
	_detach_fighter(f)
	f.id = new_id
	f.bot = new_id < 0
	f.aim_enabled = false
	f.kills = 0
	f.deaths = 0
	f.damage = 0
	f.assists = 0
	f.body.reset_inventory()
	fighters[new_id] = f
	_spawn(f)

func _spawn(f: Fighter) -> void:
	var occupied: Array[Vector3] = []
	for other: Fighter in fighters.values():
		if other != f and other.body.hp > 0:
			occupied.append(other.body.position)
	var index := Bases.pick(f.team, occupied, _rng, f.last_spawn)
	_start_life(f, index, Bases.feet(f.team, index), Bases.yaw(f.team, index))

func _start_life(f: Fighter, index: int, position_at: Vector3, yaw: float) -> void:
	# Replacing a controller reuses the body. Force observers to reacquire
	# the new life even when replacement happens between two server ticks.
	if f.life:
		_drop_contacts(f.body)
	else:
		_invalidate_contacts()
	super._start_life(f, index, position_at, yaw)
	_setup_brain(f, false)

func _detach_fighter(f: Fighter) -> void:
	_drop_contacts(f.body)
	super._detach_fighter(f)

func _drop_contacts(body: Runner) -> void:
	_invalidate_contacts()
	for observer in _brains:
		observer.drop_contact(body)

func bot_team_changed(f: Fighter) -> void:
	# Team changes can happen without a respawn. Remove stale allies as
	# well as old targets before the next bot receives its command.
	_drop_contacts(f.body)
	_setup_brain(f, true)

func _setup_brain(f: Fighter, joining: bool) -> void:
	f.body.steps.report = _footfall.bind(f.team, f.body)
	var brain := _brains[f.slot]
	var member := f.slot % Wire.TEAM_SIZE
	brain.reset(member + maxi(f.team, 0) * Wire.TEAM_SIZE, f.deaths, _bot_skill, _bot_arena)
	if f.team < 0:
		brain.pair = null
	if _bot_arena != Board.FULL and f.bot:
		if not _routes:
			_routes = Routes.new()
			_routes.build(_board, _space)
		var start := f.last_spawn
		if joining:
			var half := _board.team_spawn_count() >> 1
			start = maxi(0, f.team) * half + member % half
		brain.set_routes(_routes, start, member, f.deaths, joining)
	# Route graphs use the static map. Sight must include room-specific barriers.
	brain._pilot._ray.collision_mask = _shot_ray.collision_mask

func _die(victim: Fighter, attacker: Fighter) -> void:
	var before := victim.deaths
	super._die(victim, attacker)
	if victim.body.hp <= 0:
		if _bot_skill == Brain.Skill.EXPERT and victim.deaths > before:
			var mate := _active_bot(victim.slot ^ 1)
			if mate and mate.team == victim.team:
				var brain := _brains[mate.slot]
				if brain.pair:
					brain.pair.lost(brain, mate.body, victim.body)
		_brains[victim.slot].task.reset()
		_drop_contacts(victim.body)

func _invalidate_contacts() -> void:
	if _contacts_dirty:
		return
	_contacts_dirty = true
	_solo.alive.clear()
	_solo.listeners.clear()
	for side in _sides:
		side.alive.clear()
		side.listeners.clear()

func _is_contact(f: Fighter) -> bool:
	return f.body.hp > 0 and not f.eliminated

func _refresh_contacts() -> void:
	if not _contacts_dirty:
		return
	var pairs: Array[Fighter] = []
	if _bot_skill == Brain.Skill.EXPERT:
		pairs.resize(Wire.TEAM_SLOTS)
	for f: Fighter in fighters.values():
		if _is_contact(f):
			if f.team < 0:
				_solo.alive.append(f.body)
				if f.bot:
					_solo.listeners.append(f)
				continue
			_sides[f.team].alive.append(f.body)
			if f.bot:
				_sides[f.team].listeners.append(f)
			if not pairs.is_empty():
				pairs[f.slot] = f
	if not pairs.is_empty():
		# Slots are stable under reconnects and controller changes. Rebind
		# only when the roster changes, never by scanning each bot per tick.
		for side in _sides:
			for f in side.listeners:
				var pair := _brains[f.slot].pair
				if not pair:
					continue
				var mate := pairs[f.slot ^ 1]
				if mate and mate.team == f.team:
					pair.assign(mate.body, not mate.bot or mate.slot < f.slot)
				else:
					pair.assign(null, false)
	_contacts_dirty = false

func _bot_primary(fighter: Fighter) -> int:
	if _brains[fighter.slot].melee_only:
		return 0
	# The last wave covers the five lanes from behind the first pairs.
	# Save for a box gun only in those slots. Human purchases stay manual.
	var member := fighter.slot % Wire.TEAM_SIZE
	return Ballistics.RIVET if member >= Wire.TEAM_SIZE - Brain.LANES.size() else 1

func _next_command(f: Fighter, delta: float) -> Command:
	if not f.bot:
		return super._next_command(f, delta)
	if _contacts_dirty:
		_refresh_contacts()
	f.view_tick = tick + VISUAL_DELAY
	# ArenaMatch consumes this command synchronously before the next tick.
	if f.team < 0:
		return _brains[f.slot].decide(f.body, _solo.alive, _alone, delta, _commands[f.slot])
	return _brains[f.slot].decide(f.body, _sides[1 - f.team].alive,
			_sides[f.team].alive, delta, _commands[f.slot])
