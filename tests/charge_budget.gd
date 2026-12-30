extends SceneTree
## Exercise tactical prices and server payouts through the normal PartyMatch
## damage ledger, including a dead contributor and a repeated death event.
const Room = preload("res://logic/party_match.gd")
const Guns = Room.Ballistics
const Wire = Room.Wire
const Budget = preload("res://logic/charge_budget.gd")

class PayoutTest extends "res://logic/match_variant.gd":
	var budget := Budget.new()

	func reward(f, reason: int) -> bool:
		return budget.reward(room, f, reason)

var room := Room.new()
var money: Budget
var checks := 0
var failures := 0
var notices: Array = []
var red: Room.Fighter
var helper: Room.Fighter
var yellow: Room.Fighter
var guard: Room.Fighter

func _initialize() -> void:
	root.add_child(room)
	room.income.connect(_notice)

func _check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL charge budget ", money.number, " ", why)

func _notice(peer: int, reason: int, amount: int) -> void:
	_check(Wire.valid_income(Wire.income(reason, amount)), "invalid event")
	notices.append([peer, reason, amount])

func _round(number: int) -> void:
	_check(money.start(number, room.fighters.values()), "round rejected")
	_check(not money.start(number, room.fighters.values()), "restart during play")
	_check(not money.start(number + 1, room.fighters.values()), "skipped settlement")
	for f: Room.Fighter in room.fighters.values():
		var carry := money.keeps(f)
		_check(not money.restore(f), "restored current life")
		room._spawn(f)
		_check(money.restore(f) == carry and not money.restore(f), "duplicate inventory")
		_check(f.body.hp == 100 and not f.body.reload_ticks and not f.body.cooldown and not f.body.salvo,
				"transient state")
		_check(f.body.single_primary and f.body.has_weapon(Guns.BLADE), "missing slots")
	_check(Wire.players(Wire.state(room.tick, room.fighters.values(), room.scores), true).size() == 4,
			"wire inventory")

func _pay(winner: int) -> void:
	var all := room.fighters.values()
	_check(not money.settle(money.number - 1, winner, all), "stale round payout")
	_check(not money.settle(money.number, 2, all), "invalid winner")
	_check(money.settle(money.number, winner, all), "settlement")
	_check(not money.settle(money.number, 1 - winner, all), "duplicate team payout")
	var balance := red.body.credits
	room._reward(red, Guns.Income.KILL)
	_check(red.body.credits == balance, "income after final whistle")

func _first_half() -> void:
	_round(1)
	for f: Room.Fighter in room.fighters.values():
		_check(f.body.credits == 250 and f.body.weapon == Guns.PISTOL, "starting kit")
	_check(room.buy(yellow, Wire.buy(yellow.life, 1, 0)), "rifle")
	_check(room.buy(yellow, Wire.buy(yellow.life, Guns.LIGHT_SHIELD, 0)), "shield")
	_check(yellow.body.credits == 25, "starting prices")
	_check(room.buy(red, Wire.buy(red.life, 1, 0)), "survivor rifle")
	red.body.select(1, room._sound)
	red.body.armor = 11
	red.body.magazines[0] = 8
	red.body.reload_ticks = 77
	red.body.cooldown = 4
	room._apply_hit(helper, yellow, 10, 0, helper.body.eye())
	room._apply_hit(helper, yellow, 20, 0, helper.body.eye())
	_check(helper.body.credits == 250 and helper.damage == 30, "paid per hit")
	room._apply_hit(guard, helper, 120, 0, guard.body.eye())
	room._apply_hit(red, yellow, 120, 0, red.body.eye())
	room._die(yellow, red)
	_check(red.body.credits == 150 and helper.body.credits == 275, "kill or dead assist")
	_check(helper.assists == 1 and red.kills == 1 and notices.size() == 2, "duplicate personal income")
	_check(notices.has([red.id, Guns.Income.KILL, 50]) and notices.has([helper.id, Guns.Income.ASSIST, 25]),
			"wrong personal amounts")
	room._reward(yellow, Guns.Income.RESPAWN)
	_check(yellow.body.credits == 25, "respawn bonus")
	_pay(0)
	_check(money.payout == [150, 175] and yellow.body.credits == 200 and red.body.credits == 300,
			"first loss or winner")
	_check(helper.body.credits == 425 and guard.body.credits == 475, "dead and surviving payouts")
	_round(2)
	_check(red.body.armor == 11 and red.body.has_weapon(1) and red.body.ammo() == 8
			and red.body.previous == Guns.PISTOL and red.body.weapon == 1, "survivor inventory")
	_check(yellow.body.armor == 0 and not yellow.body.has_weapon(1) and yellow.body.credits == 200,
			"equipment survived death")
	_check(yellow.body.purchase(3) and yellow.body.credits == 0, "could not spend all")
	money.reward(room, red, Guns.Income.KILL)
	money.reward(room, red, Guns.Income.ASSIST)
	_pay(0)
	_check(money.payout == [150, 225] and yellow.body.credits == 225, "second loss")
	_check(red.body.credits == 525, "survivor kill and assist")
	_round(3)
	_check(yellow.body.has_weapon(3) and yellow.body.purchase(1) and yellow.body.purchase(Guns.LIGHT_SHIELD)
			and not yellow.body.credits, "cannot afford rifle and light shield")
	red.body.credits = 790
	room._reward(red, Guns.Income.KILL)
	_check(red.body.credits == 800 and notices.back() == [red.id, Guns.Income.KILL, 10], "partial wallet")
	var count := notices.size()
	room._reward(red, Guns.Income.ASSIST)
	_check(notices.size() == count, "credit event at cap")
	_pay(0)
	_check(red.body.credits == 800 and money.defeats == [0, 3], "cap or continued streak")

func _second_half() -> void:
	_round(4)
	_check(money.defeats == [0, 0], "streak crossed half-time")
	for f: Room.Fighter in room.fighters.values():
		_check(f.body.credits == 250 and not f.body.armor and f.body.weapon == Guns.PISTOL
				and f.body.owned_mask == (Guns.STARTER_MASK | Guns.BLADE_MASK), "equipment crossed half-time")
	money.equip_bot(guard)
	_check(guard.body.has_weapon(2) and guard.body.armor == 50 and guard.body.credits == 25, "bot kit")
	money.equip_bot(red)
	_check(red.body.credits == 250, "automatic human purchase")
	_pay(1)
	_check(red.body.credits == 425, "loss after switch")
	_round(5)
	_pay(1)
	_round(6)
	_pay(1)
	_check(money.payout == [225, 150] and red.body.credits == 800, "third loss")
	_round(7)
	_pay(0)
	_check(not money.start(8, room.fighters.values()), "eighth round")
	_check(money.payout == [150, 175] and money.defeats == [0, 1], "recovery win")

func _physics_process(_dt: float) -> bool:
	if room.get_physics_process_delta_time() <= 0.0:
		return false
	room.phase = Room.Rules.LIVE
	room.rules = Room.Rules.preset(Room.Rules.PAIRS)
	var mode := PayoutTest.new(room)
	room.variant = mode
	money = mode.budget
	red = room._create_fighter(100, 0)
	helper = room._create_fighter(101, 1)
	yellow = room._create_fighter(102, 30)
	guard = room._create_fighter(-32, 31)
	_check(not money.settle(0, 0, room.fighters.values()), "paid before start")
	_first_half()
	_second_half()
	if not failures:
		print("PASS CHARGE BUDGET checks=", checks, " seven rounds, prices, assists, carry-over, cap and half-time")
	quit(1 if failures else 0)
	return false
