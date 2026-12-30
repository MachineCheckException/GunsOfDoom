extends "res://logic/arena_match.gd"
## Positive keys are ENet clients. Each bot has a unique negative key derived
## from its slot. Replacing the controller never adds another actor.
const Brain = preload("res://logic/team_brain.gd")
const Bases = preload("res://logic/team_spawns.gd")
const Hearing = preload("res://logic/weapon_acoustics.gd")

# Everyone on a side sees the same roster. Rebuild it once per change, then
# let each bot check visibility and spacing from its own point of view.
class Roster:
	var alive: Array[Runner] = []
	var listeners: Array[Fighter] = []

var _sides: Array[Roster] = [Roster.new(), Roster.new()]
var _commands: Array[Command] = []
var _contacts_dirty := true
var humans := 0
var _brains: Array[Brain] = []
var _bot_skill := 1
var _bot_arena := 0

func _ready() -> void:
	super._ready()
	scores = [0, 0]
	for slot in Wire.TEAM_SLOTS:
		_brains.append(Brain.new())
		_commands.append(Command.new())

func configure_bots(skill := 1, arena_id := 0) -> bool:
	if not fighters.is_empty() or skill < Brain.Skill.PRACTICE or skill > Brain.Skill.EXPERT:
		return false
	_bot_skill = skill
	_bot_arena = arena_id
	return true

func set_smoke_test(test: Callable) -> void:
	# A true result blocks perception and fire, never movement or sound.
	for brain in _brains:
		brain._pilot.smoke_test = test

func noise(team: int, at: Vector3, radius: float, kind := &"alarm") -> void:
	if radius <= 0.0 or not is_finite(radius) or team < -1 or team > 1 or not at.is_finite():
		return
	if _contacts_dirty:
		_refresh_contacts()
	# Cheap broad phase at the feet. Allow for the listener's head height
	# before testing exact distance and cover at the eye.
	var bound := (radius + 2.0) * (radius + 2.0)
	for side in 2:
		if side == team:
			continue
		for listener in _sides[side].listeners:
			if listener.body.position.distance_squared_to(at) < bound:
				_brains[listener.slot].hear(listener.body, at, radius, kind)

func weapon_noise(team: int, at: Vector3, weapon: int, event := &"shot") -> void:
	noise(team, at, Hearing.radius(weapon, event), Hearing.kind(weapon, event))

func _footfall(at: Vector3, speed: float, crouched: bool, landing: bool, team: int) -> void:
	var radius := 4.5 if crouched else clampf(2.0 + 2.15 * speed, 3.0, 18.0)
	noise(team, at + Vector3.UP * 0.24, 21.0 if landing else radius, &"land" if landing else &"step")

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
	_invalidate_contacts()

func _start_life(f: Fighter, index: int, position_at: Vector3, yaw: float) -> void:
	# Replacing a controller reuses the body. Force observers to reacquire
	# the new life even when replacement happens between two server ticks.
	if f.life:
		for brain in _brains:
			brain.forget(f.body)
	super._start_life(f, index, position_at, yaw)
	f.body.steps.report = _footfall.bind(f.team) if f.team >= 0 else Callable()
	var brain := _brains[f.slot]
	brain.reset(f.slot, f.deaths, _bot_skill, _bot_arena)
	brain._pilot._ray.collision_mask = _shot_ray.collision_mask

func _die(victim: Fighter, attacker: Fighter) -> void:
	super._die(victim, attacker)
	for brain in _brains:
		brain.forget(victim.body)
	_invalidate_contacts()

func _invalidate_contacts() -> void:
	if _contacts_dirty:
		return
	_contacts_dirty = true
	for side in _sides:
		side.alive.clear()
		side.listeners.clear()

func _refresh_contacts() -> void:
	if not _contacts_dirty:
		return
	for f: Fighter in fighters.values():
		if f.body.hp > 0 and f.team >= 0:
			_sides[f.team].alive.append(f.body)
			if f.bot:
				_sides[f.team].listeners.append(f)
	_contacts_dirty = false

func _bot_primary(fighter: Fighter) -> int:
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
	return _brains[f.slot].decide(f.body, _sides[1 - f.team].alive,
			_sides[f.team].alive, delta, _commands[f.slot])
