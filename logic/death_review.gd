extends RefCounted
## Only confirmed impact amounts count. They include shield absorption and
## exclude overkill. Never expose a moving opponent's position or health.
const Wire = preload("res://logic/net_wire.gd")
const Guns = Wire.Ballistics
const Zones = preload("res://logic/hit_zones.gd")
const Rules = preload("res://logic/party_rules.gd")
var dealt := 0
var taken := 0
var name := ""
var weapon := 0
var zone := Zones.BODY
var distance := -1
var friendly := false
var fall := false
var accidental := false
var confirmed := false
var _source := -1
var _joined_late := false
var _friendly_hits: Dictionary[int, int] = {}

func reset(hp := 100) -> void:
	dealt = 0
	taken = 0
	name = ""
	weapon = 0
	zone = Zones.BODY
	distance = -1
	friendly = false
	fall = false
	accidental = false
	confirmed = false
	_source = -1
	_joined_late = hp < 100
	_friendly_hits.clear()

func hit(run, victim: int, attacker: int, amount: int, source: Vector3, part: int, lethal: bool, relation := -1) -> bool:
	# Teams can change between the lethal hit and the next room snapshot.
	# Prefer the relationship at impact, not the slot's starting team.
	var ally := relation == 1
	if relation < 0 and run.team_mode and victim != attacker:
		var roles: Dictionary = run.arena.room_state.get("objective", {}) if run.friends else {}
		if roles.get("sides", false):
			var sides: int = roles.get("yellow", 0)
			ally = ((sides >> victim) & 1) == ((sides >> attacker) & 1)
		else:
			ally = Wire.side(victim) == Wire.side(attacker)
	if ally and lethal:
		# A team kill carries no credited attacker in the following FRAG.
		_friendly_hits[victim] = attacker
	if victim == run.local_slot:
		taken += amount
		if lethal:
			_source = attacker
			distance = roundi(source.distance_to(run.runner.eye()))
			zone = part
			weapon = run._shot_weapon[attacker]
	elif attacker == run.local_slot and not ally:
		dealt += amount
	return ally

func confirm(event: Dictionary, local: int, player: Callable) -> void:
	var attacker: int = event.attacker
	if attacker < 0 and _friendly_hits.has(event.victim):
		attacker = _friendly_hits[event.victim]
		event.friendly = true
		event.mine = event.mine or attacker == local
	_friendly_hits.erase(event.victim)
	if event.victim != local:
		return
	confirmed = true
	friendly = event.get("friendly", false)
	accidental = attacker == -1 and Wire.own_blast(event.weapon)
	fall = attacker == -1 and not accidental
	if accidental:
		name = "Свой огонь" if event.weapon == preload("res://logic/ordnance.gd").FIRE else "Свой взрыв"
		weapon = event.weapon
		distance = -1
		return
	if fall:
		name = "Падение"
		weapon = 0
		distance = -1
		return
	name = player.call(attacker).name if friendly else event.killer.name
	if attacker != _source:
		distance = -1
	if not friendly:
		weapon = event.weapon
		zone = event.zone

func details() -> String:
	if fall:
		return "Вы вышли за пределы арены"
	var gun: String = Guns.weapon_name(weapon) if Guns.valid_weapon(weapon) else preload("res://logic/gear_icons.gd").NAMES.get(weapon, "Попадание")
	if accidental:
		return gun
	var part := "в голову" if zone == Zones.HEAD else ("в ноги" if zone == Zones.LEGS else "в корпус")
	return "%s   ·   %s" % [gun, part] + ("   ·   %d м" % distance if distance >= 0 else "")

func damage() -> String:
	var scope := "С подключения" if _joined_late else "Урон за жизнь"
	return "%s    %d нанесено    %d получено" % [scope, dealt, taken]

func budget(run) -> int:
	if not confirmed or not run.shop_enabled() or Rules.training(run.arena.room_state.get("rules", {})):
		return -1
	var amount: int = run.runner.credits
	return amount if fall or friendly or accidental else Guns.respawn_credits(amount)
