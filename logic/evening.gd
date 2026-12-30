extends RefCounted
## Room-local records, retained across rematches and a short reconnect.
## Keep one immutable event per category instead of a log of every death.
const Wire = preload("res://logic/net_wire.gd")
const Rules = preload("res://logic/party_rules.gd")
const Zones = preload("res://logic/hit_zones.gd")
const CATEGORIES := ["streak", "triple", "double", "head", "opening"]
const TITLES := {"streak": "Серия без смертей", "triple": "Тройное убийство",
		"double": "Двойное убийство", "head": "В голову за матч", "opening": "Первое убийство"}
var matches := 0
var best: Dictionary[String, Dictionary] = {}
var _round := -1
var _start := 0
var _arena := ""
var _bots := false
var _heads: Dictionary[int, int] = {}
var _eligible := false
var _opening := false

func clear() -> void:
	matches = 0
	best.clear()
	_round = -1
	_heads.clear()
	_eligible = false

func update(state: Dictionary) -> void:
	if state.get("phase") != Rules.LIVE:
		_eligible = false
		return
	_eligible = not Rules.training(state.rules)
	if _round == state.round_id and _start == state.start_tick:
		return
	_round = state.round_id
	_start = state.start_tick
	_arena = Rules.arena_title(Rules.arena(state.rules))
	_bots = state.rules.bots
	_heads.clear()
	# A late arrival cannot infer what happened before they joined.
	_opening = state.tick <= _start + Wire.STATE_TICKS
	if _eligible:
		matches += 1

func _offer(key: String, event: Dictionary, value: int, fastest := false) -> void:
	if best.has(key):
		var old: int = best[key].value
		if (value >= old if fastest else value <= old):
			return
	best[key] = {"name": event.killer.name, "weapon": event.weapon, "tick": event.tick - _start,
			"match": matches, "arena": _arena, "bots": _bots, "value": value}

func record(event: Dictionary) -> void:
	if not _eligible or event.tick < _start or event.killer.id <= 0:
		return
	if _opening:
		_opening = false
		_offer("opening", event, event.tick - _start, true)
	if event.streak > 1:
		_offer("streak", event, event.streak)
	if event.rapid in [2, 3]:
		_offer("double" if event.rapid == 2 else "triple", event, event.span, true)
	if event.zone == Zones.HEAD:
		var id: int = event.killer.id
		_heads[id] = _heads.get(id, 0) + 1
		_offer("head", event, _heads[id])

static func duration(ticks: int) -> String:
	return "Мгновенно" if not ticks else ("%.2f с" % (ticks / Wire.HZ)).replace(".", ",")

func score(key: String) -> String:
	var value: int = best[key].value
	return str(value) if key in ["streak", "head"] else duration(value)
