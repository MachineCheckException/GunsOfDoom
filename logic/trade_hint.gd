extends RefCounted
## Only the addressed ally has an accept button. Walking away or changing
## the equipped gun withdraws the offer without opening a blocking dialog.
const Trade = preload("res://logic/weapon_trade.gd")
const Guns = Trade.Guns
const Rules = Trade.Rules
const Runner = Trade.Wire.Runner
var terms := {}
var _request := PackedByteArray()

func receive(message: Dictionary) -> void:
	if message.has("close"):
		if message.close == terms.get("id"):
			clear()
		return
	terms = message

func clear() -> void:
	terms = {}
	_request.clear()

func use(run, kind: StringName, id: int) -> void:
	if kind == &"accept" and terms.get("target", false) and terms.get("id") == id:
		run.arena.send_trade(Trade.answer(run.arena._life, id))
	elif kind == &"trade" and not _request.is_empty() and _request[6] == id:
		run.arena.send_trade(_request)

func prompt(run, action) -> bool:
	var state: Dictionary = run.arena.room_state
	if not run.friends or not run.team_mode or state.is_empty() or not Trade.enabled(state.rules):
		return false
	var base: int = run.local_team
	if Rules.charge(state.rules):
		if not run.shop_enabled():
			clear()
			return false
		base ^= Rules.attack(state)
	var body: Runner = run.runner
	if not terms.is_empty():
		if run.arena._server_tick >= terms.until:
			clear()
		else:
			var title := "%s · %d/%d" % [Guns.weapon_name(terms.give), terms.rounds, Guns.capacity(terms.give)]
			var who: String = Rules.by_slot(state, terms.other).get("name", "Союзник")
			var receive_gun: String = Guns.weapon_name(terms.take) if terms.take else ""
			if terms.target:
				var hint := "Отдать " + receive_gun if terms.take else "От " + who
				action.present(&"accept", terms.id, "Взять " + title, hint)
			else:
				action.present(&"wait", terms.id, "Ждём " + who.left(10), "Взамен " + receive_gun if terms.take else title)
			return true
	if body.weapon in [Guns.PISTOL, Guns.BLADE] or body.reload_ticks > 0 or not Trade.in_base(run.layout, base, body.position):
		return false
	var best := 0.60
	var candidate: Dictionary = {}
	var replacement := 0
	var forward := Vector3(cos(body.yaw), 0, sin(body.yaw))
	for other: Dictionary in run.peers:
		if other.slot == run.local_slot or other.team != run.local_team or other.bot or other.hp == 0:
			continue
		var to: Vector3 = other.position - body.position
		var dot := forward.dot(to.normalized())
		if dot <= best or to.length_squared() > Trade.REACH * Trade.REACH or not Trade.in_base(run.layout, base, other.position):
			continue
		var mask := Runner.unpack_mask(other.gear, other.extra)
		if mask & (1 << (body.weapon - 1)):
			continue
		if not Trade.visible(body.get_world_3d().direct_space_state, run.layout, body.position, other.position):
			continue
		best = dot
		candidate = other
		replacement = 0
		for i in Guns.WEAPON_COUNT:
			if mask & (1 << i) and Guns.slot(i + 1) == Guns.slot(body.weapon):
				replacement = i + 1
				break
	if candidate.is_empty():
		return false
	var name: String = Rules.by_slot(state, candidate.slot).get("name", "Союзник")
	_request = Trade.offer(run.arena._life, candidate.slot, body.weapon, candidate.life, replacement)
	var detail := name.left(9) + " · " + ("за " + Guns.weapon_name(replacement) if replacement else "в подарок")
	action.present(&"trade", candidate.slot, "Передать " + Guns.weapon_name(body.weapon), detail)
	return true
