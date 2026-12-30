extends "res://logic/team_match.gd"
## One private lobby. Peer IDs only address connections, member IDs survive
## seat changes, and only the seat number appears in combat snapshots.
signal changed
signal disconnected_member(reason: String)
signal private_hint(peer: int, message: String)
var _missed_head := false
var _struck_head := false
var _previous_hint := {}
const RETURN_MS := 20000
const RESERVED_BASE := -1000
const Rules = preload("res://logic/party_rules.gd")
const Series = preload("res://logic/room_series.gd")
const Race = preload("res://logic/gun_race.gd")
const Layout = preload("res://logic/arena_layout.gd")
const COUNTDOWN_TICKS := 3 * int(Wire.HZ)

var members: Dictionary[int, Dictionary] = {}
var rules := Rules.defaults()
var phase := Rules.LOBBY
var host := 0
var reservations: Dictionary[int, int] = {}
var round_id := 0
var start_tick := 0
var _seconds := 0
var _winner := -1
var _reason := Rules.NONE
var _results: Array[Dictionary] = []

var trade := preload("res://logic/weapon_trade.gd").new()
const VariantRules = preload("res://logic/match_variant.gd")
const Tournament = preload("res://logic/tournament_match.gd")
var variant: VariantRules
signal device_packet(peer: int, data: PackedByteArray)
var role_starts := {}
# Member identity survives seat changes and a reserved reconnect. A later
# entrant must never inherit the previous race winner's opening turn.
var race_champion := 0
var race := Race.new()
var series := Series.new()
var layout := Layout.new()

func _ready() -> void:
	super._ready()
	add_child(layout)

func admit(peer: int, nickname: String) -> int:
	if phase != Rules.LOBBY or peer <= 0 or members.has(peer) or members.size() >= Rules.capacity(rules):
		return 0
	var base := Rules.clean(nickname)
	if base.is_empty():
		return 0
	var used := 0
	var names := {}
	for member: Dictionary in members.values():
		used |= 1 << member.id
		names[member.name.to_lower()] = true
	var id := 1
	while used & (1 << id):
		id += 1
	var nick := base
	var number := 1
	while names.has(nick.to_lower()):
		number += 1
		var ending := "-%d" % number
		nick = base.left(Rules.MAX_NAME - ending.length()).strip_edges() + ending
	if members.is_empty():
		host = id
	members[peer] = {"id": id, "name": nick, "slot": _free_slot(), "ready": id == host, "away": false}
	series.roster_changed()
	humans = members.size()
	changed.emit()
	return id

func _free_slot(side := -1) -> int:
	var taken := 0
	var counts := [0, 0]
	for member: Dictionary in members.values():
		if member.slot >= 0:
			taken |= 1 << member.slot
			counts[Wire.side(member.slot)] += 1
	if Rules.co_op(rules):
		if side > 0:
			return -1
		side = 0
	if side < 0:
		side = 1 if rules.mode == Rules.TEAMS and counts[0] > counts[1] else 0
	var first := side * Wire.TEAM_SIZE
	for slot in range(first, first + rules.size):
		if not (taken & (1 << slot)):
			return slot
	return -1

func _configure(next: Dictionary) -> void:
	var moved: Array[Dictionary] = []
	for member: Dictionary in members.values():
		member.ready = member.id == host and not member.away
		if rules.mode != next.mode or member.slot % Wire.TEAM_SIZE >= next.size \
				or (Rules.co_op(next) and Wire.side(member.slot) != 0):
			moved.append(member)
	# Reserve valid seats before reassigning overflow. A capacity change
	# should never move a player whose old seat is still legal.
	var rebalanced: bool = rules.mode != next.mode or next.mode == Rules.FFA or Rules.co_op(next)
	rules = next.duplicate()
	series.configure(rules)
	for member in moved:
		var side := -1 if rebalanced else Wire.side(member.slot)
		member.slot = -1
		if side >= 0:
			member.slot = _free_slot(side)
	for member in moved:
		if member.slot < 0:
			member.slot = _free_slot()

func _has_opponents() -> bool:
	if Rules.co_op(rules):
		return not members.is_empty()
	if rules.mode == Rules.FFA:
		return rules.bots or members.size() >= 2
	if rules.bots:
		return true
	var present := 0
	for member: Dictionary in members.values():
		present |= 1 << Wire.side(member.slot)
	return present == 3

func _start_hint() -> String:
	if not Rules.valid(rules) or Rules.capacity(rules) < members.size():
		return "Проверьте размер команд и правила"
	if not reservations.is_empty():
		return "Ждём возврата игроков"
	if members.is_empty():
		return "Нет игроков"
	if members.size() < Rules.minimum(rules):
		return "Нужно игроков: %d" % Rules.minimum(rules)
	if Rules.scenario(rules) == Rules.RELAY:
		var counts := [0, 0]
		for member: Dictionary in members.values():
			counts[Wire.side(member.slot)] += 1
		if mini(counts[0], counts[1]) < 2:
			return "Нужно по два игрока в команде"
	var series_hint := series.start_hint(members.size())
	if not series_hint.is_empty():
		return series_hint
	if not _has_opponents():
		return "Нужны два игрока" if rules.mode == Rules.FFA else "Нужен игрок в каждой команде"
	for member: Dictionary in members.values():
		if not member.ready:
			return "Ждём готовности игроков"
	return ""

func act(peer: int, what: String, args: Dictionary) -> String:
	if peer <= 0 or not members.has(peer):
		return "Вы не в комнате"
	var member := members[peer]
	var owner: bool = member.id == host
	if what in ["config", "start", "lobby", "move", "poll", "series"] and not owner:
		return "Только для ведущего"
	if what == "series":
		if phase not in [Rules.LOBBY, Rules.RESULTS]:
			return "Действие недоступно"
	elif what != "leave":
		var required := Rules.RESULTS if what in ["again", "lobby", "poll", "vote"] else Rules.LOBBY
		if phase != required:
			return "Действие недоступно"
	if series.voting() and what not in ["vote", "leave"]:
		return "Идёт выбор карты"
	if what not in ["config", "team", "ready", "move", "series", "vote"] and not args.is_empty():
		return "Неверная команда"
	if what in ["team", "move"] and Rules.co_op(rules):
		return "Одна команда"
	match what:
		"config":
			if not Rules.valid(args):
				return "Неверные правила"
			if Rules.capacity(args) < members.size():
				return "Не хватает мест"
			if args == rules:
				return ""
			_configure(args)
		"series":
			if args.size() != 1 or not (args.get("keep") is bool):
				return "Выберите действие с серией"
			var error := series.decision(args.keep)
			if not error.is_empty():
				return error
			_reset_votes()
		"poll":
			var error := series.open_poll(rules, tick)
			if not error.is_empty():
				return error
			_reset_votes()
		"vote":
			if args.size() != 1 or not (args.get("arena") is int):
				return "Неверная карта"
			var error := series.vote(member.id, args.arena, tick)
			if not error.is_empty():
				return error
		"move":
			if rules.mode != Rules.TEAMS or args.size() != 2 or not (args.get("id") is int) \
					or not (args.get("team") is int) or args.team not in [0, 1] or args.id == host:
				return "Выберите игрока"
			var target := {}
			for row: Dictionary in members.values():
				if row.id == args.id and not row.away:
					target = row
					break
			if target.is_empty():
				return "Игрок вышел"
			if Wire.side(target.slot) == args.team:
				return ""
			var seat := _free_slot(args.team)
			if seat < 0:
				return "Команда заполнена"
			target.slot = seat
			target.ready = false
			series.roster_changed()
		"team":
			if rules.mode != Rules.TEAMS or args.size() != 1 or not (args.get("team") is int) or args.team not in [0, 1]:
				return "Неверная команда"
			if Wire.side(member.slot) == args.team:
				return ""
			var seat := _free_slot(args.team)
			if seat < 0:
				return "Команда заполнена"
			member.slot = seat
			member.ready = owner
			series.roster_changed()
		"ready":
			if owner or args.size() != 1 or not (args.get("ready") is bool):
				return "Не удалось изменить готовность"
			if member.ready == args.ready:
				return ""
			member.ready = args.ready
		"start", "again":
			if owner:
				var hint := _start_hint()
				if not hint.is_empty():
					return hint
				_begin()
			elif member.ready:
				return ""
			else:
				member.ready = true
		"lobby":
			_lobby()
		"leave":
			depart(peer)
			return ""
		_:
			return "Неверная команда"
	changed.emit()
	return ""

func _elect_host() -> void:
	for peer in members:
		if peer > 0:
			host = members[peer].id
			members[peer].ready = true
			return
	# Nobody is online. Hold the oldest remaining seat until its own expiry.
	host = members.values()[0].id if not members.is_empty() else 0

func _move_connection(old_peer: int, new_peer: int) -> void:
	var member := members[old_peer]
	members.erase(old_peer)
	member.away = new_peer < 0
	member.ready = false
	members[new_peer] = member
	if fighters.has(old_peer):
		var f := fighters[old_peer]
		fighters.erase(old_peer)
		fighters[new_peer] = f
		f.id = new_peer
		if devices:
			devices._known.erase(f.slot)
		if variant:
			variant.press(f, false)
			# Resuming before ENet has timed out the former connection is
			# also a break in contact. Reclaiming a reserved slot isn't one.
			if old_peer > 0:
				variant.disconnected(f)
		# Keep the body, inventory, life, lag history and combat accounting.
		# Only the input sequence belongs to the old connection.
		f.held_aim = false
		f.body.clear_aim()
		f.body.velocity.x = 0.0
		f.body.velocity.z = 0.0
		f.queue.clear()
		f.ack = 0
		f.received = 0
		f.skipped = 0
		f.idle = 10
		f.recover_until = tick
		f.last_packet = Time.get_ticks_msec()
		f.view_tick = tick

func suspend(peer: int, now: int) -> int:
	if peer <= 0 or not members.has(peer):
		return 0
	var number: int = members[peer].id
	var reserved := RESERVED_BASE - number
	reservations[reserved] = now + RETURN_MS
	_move_connection(peer, reserved)
	# Authority belongs to the seat, not the transient socket. An explicit
	# leave or an expired reservation goes through depart() and elects once.
	disconnected_member.emit("lost")
	changed.emit()
	return reserved

func reclaim(reserved: int, peer: int, now: int) -> bool:
	if peer <= 0 or members.has(peer) or not reservations.has(reserved) or now >= reservations[reserved]:
		return false
	reservations.erase(reserved)
	_move_connection(reserved, peer)
	members[peer].ready = members[peer].id == host
	disconnected_member.emit("rejoin")
	changed.emit()
	return true

func expire_reservations(now: int) -> void:
	if reservations.is_empty():
		return
	for reserved: int in reservations.keys():
		if now >= reservations[reserved]:
			depart(reserved)
			disconnected_member.emit("timeout")

func depart(peer: int) -> void:
	if not members.has(peer):
		return
	var member := members[peer]
	reservations.erase(peer)
	if race_champion == member.id:
		race_champion = 0
	for previous: Dictionary in role_starts.values():
		previous.erase(member.id)
	members.erase(peer)
	series.roster_changed(member.id, phase == Rules.LIVE)
	humans = members.size()
	if members.is_empty():
		host = 0
		role_starts.clear()
		round_id = 0
		rules = Rules.defaults()
		series = Series.new()
		_lobby()
	else:
		if member.id == host:
			_elect_host()
		if phase == Rules.COUNTDOWN and not _start_hint().is_empty():
			_lobby()
		elif phase == Rules.LIVE:
			_depart_live(peer, member)
	changed.emit()

func _depart_live(peer: int, member: Dictionary) -> void:
	var f := fighters[peer]
	if devices:
		devices.forget(f)
	if variant:
		variant.press(f, false)
		variant.leave(f, member)
	if race.needed:
		race.leave(f.slot, tick)
	if (variant and variant.done) or (not _has_opponents() and not (variant and variant.own_departures)):
		var survivor: Dictionary = members.values()[0]
		var victor: int = survivor.slot if rules.mode == Rules.FFA else Wire.side(survivor.slot)
		var departed := _row(member, f)
		_finish(Rules.LEFT, variant.winner if variant and variant.done else victor)
		_results.append(departed)
		return
	# In a one-life battle an empty seat stays empty until the rematch.
	var refill: bool = rules.bots and Rules.scenario(rules) != Rules.ROYALE
	if refill and not rules.get("bot_limit", 0):
		_replace(f, -1 - f.slot)
	else:
		_detach_fighter(f)
		f.body.queue_free()
		_invalidate_contacts()
		if refill:
			_fill_vacancies()

func _fill_vacancies() -> void:
	if rules.mode == Rules.FFA:
		var taken := 0
		for fighter: Fighter in fighters.values():
			taken |= 1 << fighter.slot
		for id in rules.size:
			if not (taken & (1 << id)):
				_create_fighter(-1 - id, id)
		return
	var budget: int = rules.get("bot_limit", 0) if rules.get("bot_limit", 0) else Rules.capacity(rules)
	var occupied := 0
	var counts := [0, 0]
	var reserve: Array[Fighter] = []
	for f: Fighter in fighters.values():
		counts[f.team] += 1
		occupied |= 1 << f.slot
		if f.bot:
			reserve.append(f)
	# If the last human on one side leaves with the cap already reached,
	# transfer a bot instead of abandoning the other side without an opponent.
	if 0 in counts and reserve.size() == budget:
		var retire: Fighter = reserve.pop_back()
		counts[retire.team] -= 1
		occupied &= ~(1 << retire.slot)
		_detach_fighter(retire)
		retire.body.queue_free()
		_invalidate_contacts()
	while reserve.size() < budget and counts[0] + counts[1] < Rules.capacity(rules):
		var side := 1 if counts[0] > counts[1] else 0
		var slot := side * Wire.TEAM_SIZE
		while occupied & (1 << slot):
			slot += 1
		occupied |= 1 << slot
		counts[side] += 1
		var bot := _create_fighter(-1 - slot, slot)
		bot.body.credits = rules.cash
		reserve.append(bot)

func keep_devices(enabled: bool) -> void:
	if devices:
		devices._keep = enabled

func _clear_fighters() -> void:
	if devices:
		devices.clear()
		devices = null
	trade.pending.clear()
	_previous_hint.clear()
	ground.clear()
	if layout.arena != Layout.FULL:
		layout.configure(Layout.FULL, false)
		_shot_ray.collision_mask = Layout.mask(Layout.FULL)
	for f: Fighter in fighters.values():
		f.body.queue_free()
	fighters.clear()
	_invalidate_contacts()

func _reset_round() -> void:
	variant = null
	_clear_fighters()
	race.reset({})
	_results.clear()
	scores.fill(0)
	_winner = -1
	_reason = Rules.NONE

func _reset_votes() -> void:
	for member: Dictionary in members.values():
		member.ready = member.id == host and not member.away

func _lobby() -> void:
	_reset_round()
	_reset_votes()
	phase = Rules.LOBBY
	start_tick = 0
	_seconds = 0

func _begin() -> void:
	# Leave the frozen scoreboard untouched until the host actually starts.
	series.begin(members)
	if phase == Rules.RESULTS and Rules.swap_sides(rules):
		series.swap_sides(members)
	_reset_round()
	phase = Rules.COUNTDOWN
	round_id = (round_id + 1) & 0xffffffff
	start_tick = tick + COUNTDOWN_TICKS
	_seconds = ceili(COUNTDOWN_TICKS / Wire.HZ)

func _launch() -> void:
	friendly_fire = rules.get("friendly_fire", false)
	race.reset(rules)
	ground.enabled = Rules.shop_enabled(rules) and Rules.single_primary(rules)
	layout.configure(Rules.arena(rules), false)
	_shot_ray.collision_mask = Layout.mask(layout.arena)
	configure_bots(rules.get("skill", 1), layout.arena)
	phase = Rules.LIVE
	if not MatchDevices.Catalog.available(rules).is_empty():
		devices = MatchDevices.new(self)
	match Rules.scenario(rules):
		Rules.TOURNAMENT: variant = Tournament.new(self)
		Rules.MIRROR: variant = preload("res://logic/mirror_match.gd").new(self)
		Rules.CHARGE, Rules.CHARGE_FIVE, Rules.CHARGE_ONE: variant = preload("res://logic/charge_match.gd").new(self)
		Rules.ESCAPE: variant = preload("res://logic/escape_match.gd").new(self)
		Rules.PAYLOAD: variant = preload("res://logic/payload_match.gd").new(self)
		Rules.FLAGS: variant = preload("res://logic/flag_match.gd").new(self)
		Rules.POINT, Rules.MOVING: variant = preload("res://logic/point_match.gd").new(self)
		Rules.SURVIVAL: variant = preload("res://logic/survival_match.gd").new(self)
		Rules.MISSION: variant = preload("res://logic/mission_match.gd").new(self)
		Rules.ROYALE: variant = preload("res://logic/royale_match.gd").new(self)
		Rules.JUGGER, Rules.HEAVY_BOTS: variant = preload("res://logic/jugger_match.gd").new(self)
		Rules.INFECTION, Rules.INFECTED_BOTS: variant = preload("res://logic/infection_match.gd").new(self)
		Rules.RELAY: variant = preload("res://logic/relay_match.gd").new(self)
		Rules.HUNT: variant = preload("res://logic/hunt_match.gd").new(self)
	if variant:
		variant.begin()
	race_champion = 0
	score_on_kill = not (variant and variant.custom_score)
	for peer in members:
		var slot: int = members[peer].slot
		var f := _create_fighter(peer, slot)
		f.bot = false
		f.aim_enabled = true
		f.body.credits = rules.cash
	if rules.bots:
		_fill_vacancies()
	_seconds = rules.minutes * 60
	if variant:
		variant.joined()

func _finish(reason: int, winner: int) -> void:
	series.record(Rules.arena(rules), winner, members)
	if race.needed:
		race.finish(tick)
		if reason in [Rules.TIME, Rules.LIMIT] and winner >= 0:
			for member: Dictionary in members.values():
				if member.slot == winner:
					race_champion = member.id
					break
	_results = _rows()
	_reset_votes()
	_clear_fighters()
	phase = Rules.RESULTS
	_reason = reason
	_winner = winner
	_seconds = 0

func step(delta: float) -> void:
	if phase == Rules.RESULTS and series.voting():
		var chosen := series.step(tick)
		if chosen >= 0 and chosen in Rules.poll_arenas(rules):
			Rules.set_arena(rules, chosen)
		if chosen >= -1:
			changed.emit()
		return
	if phase != Rules.LIVE and phase != Rules.COUNTDOWN:
		return
	var previous := _seconds
	if phase == Rules.COUNTDOWN:
		if tick < start_tick:
			_seconds = ceili((start_tick - tick) / Wire.HZ)
			if _seconds != previous:
				changed.emit()
			return
		_launch()
		previous = -1
	if rules.minutes > 0 and not (variant and variant.custom_clock):
		var left: int = start_tick + rules.minutes * 60 * int(Wire.HZ) - tick
		if left <= 0:
			_finish(Rules.TIME, _leader())
			changed.emit()
			return
		_seconds = ceili(left / Wire.HZ)
	if variant:
		variant.before()
	if not variant or not variant.done:
		_advance(delta)
	if devices and (not variant or not variant.done):
		devices.step()
	if variant and not variant.done:
		variant.after()
	if variant and variant.done:
		_finish(Rules.LIMIT, variant.winner)
		changed.emit()
	elif not (variant and variant.custom_score) and (rules.limit > 0 or Rules.chamber(rules)) and _at_limit():
		_finish(Rules.LIMIT, _leader())
		changed.emit()
	elif _seconds != previous or (rules.minutes == 0 and (tick - start_tick) % int(Wire.HZ) == 0):
		changed.emit()

func _at_limit() -> bool:
	if Rules.chamber(rules):
		var remaining := 0
		for f: Fighter in fighters.values():
			remaining += int(not f.eliminated)
		return remaining < 2
	if race.needed:
		return race.winner >= 0
	if rules.mode == Rules.TEAMS:
		return scores[0] >= rules.limit or scores[1] >= rules.limit
	for f: Fighter in fighters.values():
		if f.kills >= rules.limit:
			return true
	return false

func _leader() -> int:
	if rules.mode == Rules.TEAMS:
		if scores[0] == scores[1]:
			return -1
		return 0 if scores[0] > scores[1] else 1
	if race.winner >= 0:
		return race.winner
	var best := -1
	var leader := -1
	for f: Fighter in fighters.values():
		var value: int = race.points.get(f.slot, 0) if race.needed else f.kills
		if variant and variant.custom_score and variant.status.has("points"):
			value = variant.status.points.get(f.slot, 0)
		if Rules.chamber(rules):
			if f.eliminated:
				continue
			value = (Rules.LIVES - f.deaths) * 65536 + f.kills
		if value > best:
			best = value
			leader = f.slot
		elif value == best:
			leader = -1
	return leader

func _start_life(f: Fighter, index: int, position_at: Vector3, yaw: float) -> void:
	super._start_life(f, index, position_at, yaw)
	if devices:
		devices.start(f)
	if variant:
		variant.press(f, false)
	if variant and variant.kit(f):
		return
	var issued := Rules.fixed_weapon(rules)
	if race.needed:
		race.spawn(f.slot, tick)
		issued = race.weapon(f.slot)
	if Rules.chamber(rules):
		f.body.equip_chamber()
	elif issued:
		f.body.equip_fixed(issued, not Rules.single_weapon(rules))
	else:
		var body := f.body
		if Rules.group_mask(rules):
			var balance := body.credits
			body.equip_fixed(Rules.starter(rules), false)
			body.credits = balance
			if Rules.group_mask(rules) & Ballistics.BLADE_MASK:
				body.owned_mask |= Ballistics.BLADE_MASK
		body.shop_mask = Rules.available(rules)
		body.shields = rules.get("shields", true)
		body.training = Rules.training(rules)
		if Rules.single_primary(rules):
			body.equip_slots()

func _fire(f: Fighter, active: Array) -> void:
	if race.winner < 0:
		# Most rooms never need projectiles. Prepare the shared live flight
		# stream on the first such shot so a returning client can resync.
		if not devices and Ballistics.in_flight(f.body.weapon) and f.body.can_fire():
			devices = MatchDevices.new(self)
			for player: Fighter in active:
				devices.start(player)
		_missed_head = false
		_struck_head = false
		super._fire(f, active)
		if _missed_head and not _struck_head and f.id > 0 and tick >= _previous_hint.get(f.slot, 0):
			private_hint.emit(f.id, "Здесь нужен выстрел в голову")
			_previous_hint[f.slot] = tick + int(Wire.HZ)

func _direct_damage(attacker: Fighter, target: Fighter, _zone: int, power: int) -> int:
	if friendly_fire and attacker.team >= 0 and target.team == attacker.team and attacker.id > 0 \
			and tick >= _previous_hint.get(attacker.slot, 0):
		private_hint.emit(attacker.id, "Осторожно, это союзник")
		_previous_hint[attacker.slot] = tick + int(Wire.HZ)
	if Rules.heads(rules):
		if _zone != HitZones.HEAD:
			_missed_head = true
			return 0
		_struck_head = true
	return 100 if Rules.chamber(rules) and power > 0 else power

func _is_contact(f: Fighter) -> bool:
	return super._is_contact(f) and not (variant and variant.frozen(f))

func _apply_hit(f: Fighter, enemy: Fighter, power: int, zone: int, start: Vector3) -> void:
	if not variant or variant.vulnerable(enemy):
		super._apply_hit(f, enemy, power, zone, start)

func _record_damage(attacker: Fighter, victim: Fighter, amount: int) -> void:
	super._record_damage(attacker, victim, amount)
	if variant and amount > 0:
		variant.struck(attacker, victim, amount)

func _die(victim: Fighter, attacker: Fighter) -> void:
	if variant and not victim.eliminated and victim.respawn <= 0 and fighters.get(victim.id) == victim:
		variant.release(victim)
		if variant.down(victim, attacker):
			_drop_contacts(victim.body)
			return
	var before := victim.deaths
	super._die(victim, attacker)
	if before == victim.deaths:
		return
	if variant:
		variant.death(victim, attacker)
	if Rules.chamber(rules):
		if attacker and attacker.body.hp > 0:
			attacker.body.magazines[Ballistics.PISTOL - 1] = 1
		if victim.deaths >= Rules.LIVES:
			victim.eliminated = true
			victim.respawn = 0
		changed.emit()
	if not race.needed:
		return
	race.died(victim.slot)
	if attacker and race.credit(attacker.slot, attacker.body.weapon, tick):
		attacker.body.equip_fixed(race.weapon(attacker.slot), false)
		attacker.held_aim = false
	changed.emit()

func _move(f: Fighter, delta: float) -> bool:
	if variant and f.body.hp > 0 and variant.frozen(f):
		# Acknowledge every held command without deferring any movement,
		# reload or shot until the freeze wears off.
		if not f.queue.is_empty():
			f.ack = f.queue.back().seq
			f.queue.clear()
		f.skipped = 0
		f.held_aim = false
		f.body.velocity = Vector3.ZERO
		f.body.clear_aim()
		return false
	return super._move(f, delta)

func _next_command(f: Fighter, delta: float) -> Command:
	var received := not f.queue.is_empty()
	if f.bot:
		# The pilot keeps navigating from memory but cannot acquire a new
		# target through a flash, even with the last focus still cached.
		_brains[f.slot]._pilot.flash_blind = devices != null and devices.flight.flash_left(f.slot) > 0
	var cmd := super._next_command(f, delta)
	if cmd and variant:
		variant.command(f, cmd)
	if cmd and f.bot and devices and devices.field:
		devices.field.steer(f.body, cmd)
	if cmd and race.needed:
		race.filter_trigger(f.slot, cmd, received)
	return cmd

func _reward(f: Fighter, reason: int) -> void:
	if variant and variant.reward(f, reason):
		return
	if Rules.shop_enabled(rules) and not Rules.training(rules):
		super._reward(f, reason)

func buy(f: Fighter, data: PackedByteArray) -> bool:
	if phase != Rules.LIVE or not Rules.shop_enabled(rules) or (variant and not variant.shop(f)):
		return false
	if data.size() < 6 or (not rules.get("shields", true) and Ballistics.shield_capacity(data[5])):
		return false
	if not Rules.single_primary(rules):
		return super.buy(f, data)
	# A delayed confirmation can never donate the replacement bought
	# since the original card was shown, even if the life is unchanged.
	if f.bot or f.id <= 0 or data.size() != 7 or data[0] != Wire.Kind.BUY or data.decode_u32(1) != f.life:
		return false
	if data[6] != f.body.replacement(data[5]):
		return false
	return f.body.purchase(data[5])

func _spawn(f: Fighter) -> void:
	if variant and variant.spawn(f):
		return
	if layout.arena != Layout.FULL:
		if rules.mode == Rules.FFA:
			f.team = -1
		f.body.world_mask(Layout.mask(layout.arena))
		var spot := layout.pick(_space, f, fighters, _rng, tick)
		if spot < 0:
			# Wait for a clear landing instead of overlapping an occupant.
			f.body.hp = 0
			f.respawn = 0.2
			return
		_start_life(f, spot, layout.feet(spot), layout.yaw(spot))
		_invalidate_contacts()
		return
	if rules.mode == Rules.TEAMS:
		super._spawn(f)
		return
	f.team = -1
	var index := _ffa_spawn(f)
	_start_life(f, index, Spawns.feet(index), Spawns.POINTS[index].w)

func _ffa_spawn(f: Fighter) -> int:
	var enemies: Array[Runner] = []
	for other: Fighter in fighters.values():
		if other != f and other.body.hp > 0:
			enemies.append(other.body)
	if enemies.size() < 2:
		return _spawn_index(f, null if enemies.is_empty() else enemies[0])
	# Maximize distance to the closest threat, penalizing visible spawn
	# points. Only test sight lines for plausible, unoccupied candidates.
	var best := -INF
	var choice := 0
	for i in Spawns.POINTS.size():
		if i == f.last_spawn:
			continue
		var point := Spawns.feet(i)
		var clearance := INF
		for enemy in enemies:
			clearance = minf(clearance, point.distance_to(enemy.position))
		if clearance < 3.0:
			continue
		var weight := clearance + _rng.randf_range(0.0, 4.0)
		if f.last_spawn >= 0 and point.distance_to(f.body.position) < 10:
			weight -= 12.0
		if weight <= best:
			continue
		for enemy in enemies:
			if Spawns.exposed(_space, enemy.eye(), point):
				weight -= 12.0
				break
		if weight > best:
			best = weight
			choice = i
	return choice

func _row(member: Dictionary, f: Fighter) -> Dictionary:
	var row := {"id": member.id, "name": member.name, "slot": member.slot, "ready": member.ready,
			"left": false, "kills": f.kills if f else 0, "deaths": f.deaths if f else 0,
			"damage": f.damage if f else 0, "assists": f.assists if f else 0}
	row.away = member.get("away", false)
	if race.needed:
		row.progress = race.points.get(member.slot, 0)
	return row

func _rows() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	if phase == Rules.RESULTS:
		# Match data is final. Only votes and presence can change now.
		rows = _results.duplicate(true)
		var votes := {}
		for member: Dictionary in members.values():
			votes[member.id] = member
		for row in rows:
			if row.id > 0:
				row.left = not votes.has(row.id)
				row.ready = votes.get(row.id, {}).get("ready", false)
				row.away = votes.get(row.id, {}).get("away", false)
		return rows
	for peer in members:
		rows.append(_row(members[peer], fighters.get(peer)))
	if phase == Rules.LIVE and rules.bots:
		for f: Fighter in fighters.values():
			if f.bot:
				var nick := Rules.clean("БОТ-%02d" % (f.slot + 1))
				rows.append(_row({"id": 0, "name": nick, "slot": f.slot, "ready": false}, f))
	return rows

func state() -> Dictionary:
	var waiting := phase == Rules.LOBBY or phase == Rules.RESULTS
	var hint := _start_hint() if waiting else ""
	var result := {"phase": phase, "round_id": round_id, "tick": tick, "host": host,
			"rules": rules.duplicate(), "seconds": _seconds, "red": scores[0], "yellow": scores[1],
			"winner": _winner, "reason": _reason, "players": _rows(), "can_start": waiting and hint.is_empty(),
			"hint": hint, "start_tick": start_tick}
	if variant and phase in [Rules.LIVE, Rules.RESULTS] and not variant.status.is_empty():
		result.objective = variant.summary()
		if variant is Tournament:
			result.bracket = variant.bracket.snapshot()
	if waiting:
		series.add_snapshot(result)
	return result
