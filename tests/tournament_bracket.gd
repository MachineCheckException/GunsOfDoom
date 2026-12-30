extends SceneTree
## Deterministic room seeds, sparse seats, substitutions by transport only.
const Draw = preload("res://logic/tournament_bracket.gd")
const Codec = preload("res://logic/tournament_wire.gd")
const NICK := "ТурнирФинала"
var rng := RandomNumberGenerator.new()
var checks := 0
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		if failures < 10:
			printerr("FAIL tournament ", why)
		failures += 1

func _wire(draw: Draw) -> void:
	var state := {"bracket": draw.snapshot()}
	var bytes := Codec.pack(state)
	_check(not bytes.is_empty() and bytes.size() <= Codec.MAX_BYTES, "bracket budget")
	_check(Codec.unpack(bytes) == state, "bracket round trip " + str(draw.index))
	if draw.labels.is_empty():
		_check(bytes.size() == 3 + draw.games.size()*2, "two bytes per match")
	_check(Codec.unpack(bytes.slice(0,bytes.size()-1)).is_empty(), "truncation")

func _play(slots: Array) -> void:
	var draw := Draw.new()
	_check(draw.draw(slots,rng), "seed " + str(slots))
	_check(draw.games.size() == nearest_po2(slots.size()) - 1, "tiers")
	var expected := slots.duplicate()
	var played := 0
	while not draw.finished() and played < 12:
		var pair := draw.active()
		_check(pair.size() == 2 and pair[0] != pair[1], "two distinct seats")
		for slot in pair:
			_check(slot in expected, "contender")
		_wire(draw)
		_check(not draw.score(-1), "ignore outsider")
		var before := draw.snapshot()
		var win := rng.randi_range(0, 1)
		var victor := pair[win]
		var first := draw.final()
		_check(draw.score(victor), "duel")
		_check(before.games[before.index].winner == -1, "old snapshot isolated")
		if first and before.games[before.index].left + before.games[before.index].right == 0:
			_check(not draw.finished() and draw.active() == pair, "a single win never decides the final")
		played += 1
		if draw.index != before.index:
			expected.erase(pair[1-win])
	_wire(draw)
	_check(draw.finished() and draw.active().is_empty(), "terminated")
	_check(expected == [draw.winner()], "one champion")
	_check(played == slots.size() or played == slots.size()+1, "no invented match")
	_check(not draw.score(draw.winner()) and not draw.depart(draw.winner(),NICK), "immutable")
	_check(draw.draw(slots,rng) and not draw.finished() and not draw.gone and draw.labels.is_empty(), "new bracket")
	for row: Dictionary in draw.games:
		_check(not row.left and not row.right, "reset scores")

func _departures() -> void:
	for count in range(2, 9):
		for n in 64:
			var draw := Draw.new()
			draw.draw(range(count),rng)
			var attempts := 0
			while not draw.finished() and attempts < 20:
				var active := draw.active()
				var slot: int = active[rng.randi_range(0,1)]
				if n == 0 or rng.randi_range(0,3) < 2:
					_check(draw.depart(slot,NICK), "forfeit")
					_check(not draw.depart(slot,NICK), "no repeated exit")
				elif n % 3 == 0:
					draw.depart(rng.randi_range(0, count-1),NICK)
				else:
					draw.score(slot)
				attempts += 1
				_wire(draw)
			_check(draw.finished(), "no hang after exits")
			if draw.winner() >= 0:
				_check(not (draw.gone & (1 << draw.winner())), "present champion")
	var direct := Draw.new()
	direct.draw([2,7],rng)
	direct.score(2)
	direct.depart(2,NICK)
	_check(direct.winner() == 7, "player who led final forfeits")
	_wire(direct)
	var empty := Draw.new()
	empty.draw([1,4,6,7],rng)
	var other := empty.games[1]
	empty.depart(other.first,NICK)
	empty.depart(other.second,NICK)
	empty.score(empty.active()[0])
	_check(empty.finished() and empty.winner() >= 0, "empty branch")
	_wire(empty)

func _invalid() -> void:
	var draw := Draw.new()
	for list in [[], [0], [1,1], [-1,1], [1,"2"], [1,8], range(9)]:
		_check(not draw.draw(list,rng), "invalid participants")
	draw.draw(range(8),rng)
	var state := {"bracket": draw.snapshot()}
	var bytes := Codec.pack(state)
	for size in bytes.size():
		_check(Codec.unpack(bytes.slice(0,size)).is_empty(), "reject partial")
	for i in bytes.size():
		var corrupt := bytes.duplicate()
		corrupt[i] = 255
		_check(Codec.unpack(corrupt).is_empty(), "bad field %d" % i)
	_check(Codec.unpack(bytes + PackedByteArray([0])).is_empty(), "trailing")
	for key in ["index","gone","labels","games"]:
		var bogus := draw.snapshot()
		bogus.erase(key)
		_check(Codec.pack({"bracket":bogus}).is_empty(), "missing field")
	for key in ["first","second","winner","left","right"]:
		var bogus := draw.snapshot()
		bogus.games[0][key] = 100
		_check(Codec.pack({"bracket":bogus}).is_empty(), "bad score or seat")
	var duplicate := draw.snapshot()
	duplicate.games[0].first = duplicate.games[0].second
	_check(Codec.pack({"bracket":duplicate}).is_empty(), "duplicate seat")
	_check(Codec.pack({}).is_empty(), "no bytes for normal match")

func _run() -> void:
	rng.seed = 764
	for mask in 256:
		var slots: Array[int] = []
		for slot in 8:
			if mask & (1 << slot):
				slots.append(slot)
		if slots.size() >= 2:
			_play(slots)
	_departures()
	_invalid()
	if not failures:
		print("PASS tournament bracket ", checks, " checks on 247 rosters and 448 departure sequences")
	quit(1 if failures else 0)
