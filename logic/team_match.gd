extends "res://logic/arena_match.gd"
## Positive keys are ENet clients. Each bot has a unique negative key derived
## from its slot. Replacing the controller never adds another actor.
const Brain = preload("res://logic/team_brain.gd")
const Bases = preload("res://logic/team_spawns.gd")

# Everyone on a side sees the same roster. Rebuild it once per change, then
# let each bot check visibility and spacing from its own point of view.
class Roster:
	var alive: Array[Runner] = []

var _sides: Array[Roster] = [Roster.new(), Roster.new()]
var _commands: Array[Command] = []
var _contacts_dirty := true
var humans := 0
var _brains: Array[Brain] = []

func _ready() -> void:
	super._ready()
	scores = [0, 0]
	for slot in Wire.TEAM_SLOTS:
		_brains.append(Brain.new())
		_commands.append(Command.new())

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
	_brains[f.slot].reset(f.slot, f.deaths)
	_invalidate_contacts()

func _die(victim: Fighter, attacker: Fighter) -> void:
	super._die(victim, attacker)
	_invalidate_contacts()

func _invalidate_contacts() -> void:
	if _contacts_dirty:
		return
	_contacts_dirty = true
	for side in _sides:
		side.alive.clear()

func _refresh_contacts() -> void:
	for f: Fighter in fighters.values():
		if f.body.hp > 0:
			_sides[f.team].alive.append(f.body)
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
