extends RefCounted
## Tactical economy belonging to one match. A half-time restart is the
## only time accumulated cash and a surviving loadout are both discarded.
const Guns = preload("res://logic/ballistics.gd")
const OPENING := 250
const CAP := 800
const WIN := 150
const LOSS := 175
const REPEATED_LOSS := 225
const FRAG := 50
const ASSIST := 25
const SWITCH := 4
const LAST := 7
const PICKS := [1, 2, 3, Guns.TRIDENT, Guns.PIKE]

var number := 0
var settled := false
var defeats: Array[int] = [0, 0]
var payout: Array[int] = [0, 0]
var _saved: Dictionary[int, Dictionary] = {}

func start(next: int, fighters: Array) -> bool:
	if next != number + 1 or next > LAST or (number and not settled):
		return false
	number = next
	settled = false
	payout.fill(0)
	_saved.clear()
	var opening := number == 1 or number == SWITCH
	if opening:
		defeats.fill(0)
	for f in fighters:
		var body = f.body
		f.respawn_bonus = false
		if opening:
			body.credits = OPENING
		elif body.hp > 0 and not f.eliminated:
			# Never restore transient reload, trigger, recoil or movement
			# state. Starting the next life resets those on the server.
			_saved[f.slot] = {"id": f.id, "life": f.life, "owned": body.owned_mask,
					"weapon": body.weapon, "previous": body.previous,
					"magazines": body.magazines.duplicate(), "armor": body.armor}
	return true

func keeps(f) -> bool:
	return _saved.has(f.slot) and _saved[f.slot].id == f.id

func restore(f) -> bool:
	if not keeps(f):
		return false
	var item := _saved[f.slot]
	if f.life == item.life or f.body.hp <= 0 or f.eliminated:
		return false
	_saved.erase(f.slot)
	f.body.owned_mask = item.owned
	f.body.weapon = item.weapon
	f.body.previous = item.previous
	f.body.ballistics.profile = item.weapon
	f.body.magazines = item.magazines
	f.body.armor = item.armor
	return true

func reward(room, f, reason: int) -> bool:
	# The shared damage ledger already de-duplicates assists per life.
	# Suppress classic respawn aid, even when a fighter has no cash.
	if not number or settled:
		return true
	var amount := 0
	match reason:
		Guns.Income.KILL: amount = FRAG
		Guns.Income.ASSIST: amount = ASSIST
		_: return true
	amount = mini(CAP - f.body.credits, amount)
	if amount > 0:
		f.body.credits += amount
		if f.id > 0 and not f.bot:
			room.income.emit(f.id, reason, amount)
	return true

func settle(current: int, winner: int, fighters: Array) -> bool:
	if not number or settled or current != number or winner not in [0, 1]:
		return false
	settled = true
	defeats[winner] = 0
	defeats[1 - winner] += 1
	payout[winner] = WIN
	payout[1 - winner] = REPEATED_LOSS if defeats[1 - winner] > 1 else LOSS
	for f in fighters:
		f.body.credits = mini(CAP, f.body.credits + payout[f.team])
	return true

func equip_bot(f) -> void:
	if not f.bot or not number or settled or f.body.hp <= 0:
		return
	var body = f.body
	var gun: int = body.in_slot(Guns.Slot.PRIMARY)
	if not gun:
		for id: int in [PICKS[f.slot % PICKS.size()], 1, 2]:
			if body.purchase(id):
				gun = id
				break
	if gun:
		body.select(gun, null)
	if not body.purchase(Guns.HEAVY_SHIELD) and not body.armor:
		body.purchase(Guns.LIGHT_SHIELD)
