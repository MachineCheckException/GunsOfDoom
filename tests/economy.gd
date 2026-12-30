extends SceneTree
## Exercise real hits, deaths, slot transfers and income without a socket.
const Arena = preload("res://logic/arena_match.gd")
const Teams = preload("res://logic/team_match.gd")
const Local = preload("res://logic/bot_match.gd")
const Guns = preload("res://logic/ballistics.gd")
const Wire = preload("res://logic/net_wire.gd")
const DT := 1.0 / Wire.HZ
var events: Array[Vector3i] = []
var checks := 0
var failed := false

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failed = true
		printerr("FAIL economy ", label)

func _attach(room: Arena) -> void:
	root.add_child(room)
	room.tick = 100
	room._rng.seed = 713
	room.income.connect(_income)
	events.clear()

func _income(peer: int, reason: int, amount: int) -> void:
	events.append(Vector3i(peer, reason, amount))

func _shot(room: Arena, shooter: Arena.Fighter, target: Arena.Fighter) -> void:
	var gun := shooter.body
	gun.position = Vector3.ZERO
	gun.yaw = 0.0
	gun.pitch = atan((1.1 - Arena.Runner.EYE) / 5.0)
	gun.cooldown = 0
	gun.ballistics.reset()
	target.body.position = Vector3.RIGHT * 5.0
	target.history.record(room.tick, target.body.position, false)
	shooter.view_tick = room.tick + Wire.VIEW_TICKS
	room._fire(shooter, [shooter, target])

func _respawn(room: Arena, victim: Arena.Fighter) -> void:
	var old_life := victim.life
	var before := victim.body.credits
	var delay := roundi(Arena.RESPAWN_DELAY * Wire.HZ)
	for i in delay - 1:
		room.tick += 1
		room._move(victim, DT)
	_check(victim.life == old_life and victim.body.hp == 0 and victim.body.credits == before, "no early payment")
	room.tick += 1
	room._move(victim, DT)
	_check(victim.life > old_life and victim.body.hp == 100 and victim.respawn == 0, "respawn on time")

func _schedule() -> void:
	_check(Guns.KILL_REWARD == 150 and Guns.ASSIST_REWARD == 75 and Guns.RESPAWN_REWARD == 75, "fixed rewards")
	_check(Guns.RESPAWN_MIN == Guns.price(1) and Guns.price(1) == 150, "PULSE price sets floor")
	for pair in [[0, 150], [1, 150], [74, 150], [75, 150], [76, 151], [325, 400],
			[Guns.MAX_CREDITS - 1, Guns.MAX_CREDITS], [Guns.MAX_CREDITS, Guns.MAX_CREDITS]]:
		_check(Guns.respawn_credits(pair[0]) == pair[1], "respawn balance %s" % [pair])

func _duel() -> void:
	var room := Arena.new()
	_attach(room)
	var killer := room._create_fighter(17)
	var victim := room._create_fighter(18)
	_check(killer.body.credits == 0 and victim.body.credits == 0 and events.is_empty(), "free first spawn")
	victim.body.armor = 25
	victim.body.hp = 1
	_shot(room, killer, victim)
	_shot(room, killer, victim)
	_check(killer.body.credits == 0 and killer.damage == 18 and events.is_empty(), "shield only")
	_shot(room, killer, victim)
	_check(killer.damage == 26 and killer.body.credits == 150 and victim.body.credits == 0, "no damage or overkill payout")
	room._die(victim, killer)
	_shot(room, killer, victim)
	_check(victim.deaths == 1 and killer.kills == 1 and killer.assists == 0, "one death per life")
	_check(events == [Vector3i(17, Guns.Income.KILL, 150)], "single kill notification")
	_respawn(room, victim)
	_check(victim.body.credits == 150 and events.size() == 2 and events.back() == Vector3i(18, Guns.Income.RESPAWN, 150), "zero balance floor")
	_check(room.buy(victim, Wire.buy(victim.life, 1)) and victim.body.credits == 0, "can buy PULSE after first death")
	room._spawn(victim)
	_check(victim.body.credits == 0 and events.size() == 2, "repeat spawn cannot pay twice")
	events.clear()
	victim.body.credits = 16
	_shot(room, killer, victim)
	victim.body.position.y = -10.0
	room._move(victim, DT)
	room._die(victim, killer)
	_check(victim.body.hp == 0 and killer.kills == 1, "fall cannot turn into a kill")
	_respawn(room, victim)
	_check(victim.body.credits == 16 and events.is_empty(), "fall preserves balance without payment")
	room._die(victim, killer)
	_respawn(room, victim)
	_check(victim.body.credits == 150 and events.back() == Vector3i(18, Guns.Income.RESPAWN, 134), "notify the exact gap to PULSE")
	room.queue_free()

func _assists() -> void:
	var room := Teams.new()
	_attach(room)
	var killer := room._create_fighter(9, 57)
	var helper := room._create_fighter(10, 59)
	var bot := room._create_fighter(-59, 58)
	var victim := room._create_fighter(11, 0)
	var other := room._create_fighter(12, 1)
	helper.body.credits = 130
	victim.body.armor = 25
	victim.body.hp = 15
	_shot(room, helper, victim)
	_shot(room, helper, victim)
	_shot(room, bot, victim)
	_shot(room, killer, victim)
	_check(helper.damage == 18 and victim.body.hp == 4 and events.is_empty(), "no income for nonlethal hits")
	room._die(helper, other)
	events.clear()
	_shot(room, killer, victim)
	_check(helper.body.hp == 0 and helper.assists == 1 and helper.body.credits == 205, "posthumous shield assist counted once")
	_check(bot.assists == 1 and bot.body.credits == 75 and killer.assists == 0, "bot paid and killer excluded")
	_check(killer.kills == 1 and killer.body.credits == 150 and room.scores == [1, 1], "team score and killer payout")
	_check(events.size() == 2 and events.has(Vector3i(10, Guns.Income.ASSIST, 75)) and events.has(Vector3i(9, Guns.Income.KILL, 150)), "only human recipients")
	_respawn(room, helper)
	_check(helper.body.credits == 280 and events.back() == Vector3i(10, Guns.Income.RESPAWN, 75), "assist included in respawn balance")
	_respawn(room, victim)
	_shot(room, helper, victim)
	room._die(helper, other)
	_respawn(room, helper)
	room._die(victim, killer)
	_check(helper.assists == 2 and bot.assists == 1 and helper.body.credits == 430, "own respawn preserves pending assist, enemy respawn clears it")
	_respawn(room, victim)
	events.clear()
	_shot(room, other, victim)
	room._record_damage(bot, victim, 0)
	_shot(room, helper, victim)
	room._die(victim, null)
	_respawn(room, victim)
	_check(events.is_empty() and other.damage == 0 and helper.assists == 2, "friendly fire and fall cannot grant assists")
	room._die(victim, killer)
	_check(helper.assists == 2 and bot.assists == 1, "fall also clears prior contributions")
	room.queue_free()

func _handoff() -> void:
	var room := Teams.new()
	_attach(room)
	var old := room.claim(31, 0)
	var killer := room.claim(32, 0)
	var victim := room.claim(33, 1)
	var slot := old.slot
	_shot(room, old, victim)
	room._die(old, victim)
	events.clear()
	room.release(31)
	var bot := room.fighters[-1 - slot]
	_check(bot.body.credits == 0 and bot.damage == 0 and events.is_empty(), "no pending respawn reward on handoff")
	room._die(victim, killer)
	_check(bot.assists == 0 and bot.body.credits == 0, "bot cannot collect former owner's assist")
	_respawn(room, victim)
	_shot(room, bot, victim)
	room._die(bot, victim)
	events.clear()
	var fresh := room.claim(34, 0)
	_check(fresh.slot == slot and fresh.body.credits == 0 and events.is_empty(), "fresh human gets no bot bonus")
	room._die(victim, killer)
	_check(fresh.assists == 0 and fresh.body.credits == 0 and fresh.damage == 0, "replacement gets no transferred assist")
	_respawn(room, victim)
	_shot(room, fresh, victim)
	room.release(33)
	room._die(room.fighters[-31], killer)
	_check(fresh.assists == 0 and fresh.body.credits == 0, "replaced victim drops earlier contributions")
	room.release(34)
	room.release(32)
	events.clear()
	var first := room.claim(31, 0)
	_check(first.body.credits == 0 and first.damage == 0 and room.scores == [0, 0] and events.is_empty(), "fresh match")
	room.release(31)
	room.queue_free()

func _limits() -> void:
	var room := Teams.new()
	_attach(room)
	var killer := room._create_fighter(51, 0)
	var helper := room._create_fighter(52, 1)
	var victim := room._create_fighter(53, 30)
	killer.body.credits = Guns.MAX_CREDITS - 3
	helper.body.credits = Guns.MAX_CREDITS - 4
	victim.body.credits = Guns.MAX_CREDITS - 5
	_shot(room, helper, victim)
	room._die(victim, killer)
	_respawn(room, victim)
	_check(events.size() == 3 and events.has(Vector3i(51, Guns.Income.KILL, 3))
			and events.has(Vector3i(52, Guns.Income.ASSIST, 4))
			and events.has(Vector3i(53, Guns.Income.RESPAWN, 5)), "actual capped deltas")
	events.clear()
	_shot(room, helper, victim)
	room._die(victim, killer)
	_respawn(room, victim)
	_check(killer.kills == 2 and helper.assists == 2 and events.is_empty(), "no zero-credit notifications at cap")
	for f: Arena.Fighter in room.fighters.values():
		_check(f.body.credits == Guns.MAX_CREDITS, "wallet fits wire format")
	room.queue_free()

func _practice() -> void:
	var room := Local.new()
	_attach(room)
	room.start()
	var human := room.fighters[1]
	var bot := room.fighters[2]
	room._die(human, bot)
	_check(bot.body.credits == 150 and events.is_empty(), "local bot has positive ID but receives no HUD popup")
	_respawn(room, human)
	_check(events == [Vector3i(1, Guns.Income.RESPAWN, 150)], "practice player respawn")
	room._die(bot, human)
	_respawn(room, bot)
	_check(bot.body.credits == 225 and events.size() == 2 and events.back() == Vector3i(1, Guns.Income.KILL, 150), "bot keeps earnings across death")
	room.queue_free()

func _run() -> void:
	_schedule()
	_duel()
	_assists()
	_handoff()
	_limits()
	_practice()
	if not failed:
		print("PASS economy ", checks, " checks for kills, assists, respawns, owner changes, caps and income")
	quit(1 if failed else 0)
