extends RefCounted
## A single-elimination draw. A member keeps their seat through a transport
## reconnect. Only an actual departure vacates the seat in this bracket.
const MAX_PLAYERS := 8
const SEEDS := {2:[0,1], 4:[0,3,1,2], 8:[0,7,3,4,1,6,2,5]}
var games: Array[Dictionary] = []
var index := 0
var gone := 0
var labels: Dictionary[int,String] = {}

static func stage(total: int, game: int) -> String:
	if game >= total - 1:
		return "Финал"
	return "Полуфинал" if game >= total - 3 else "Четвертьфинал"

static func remaining(game: Dictionary, gone_mask: int) -> Array[int]:
	var present: Array[int] = []
	for slot: int in [game.first, game.second]:
		if slot >= 0 and not (gone_mask & (1 << slot)):
			present.append(slot)
	return present

func draw(slots: Array, rng: RandomNumberGenerator) -> bool:
	if slots.size() < 2 or slots.size() > MAX_PLAYERS:
		return false
	var seats: Array[int] = []
	for slot in slots:
		if slot is not int or slot < 0 or slot >= MAX_PLAYERS or slot in seats:
			return false
		seats.append(slot)
	for i in range(seats.size()-1, 0, -1):
		var j := rng.randi_range(0, i)
		var temp := seats[i]
		seats[i] = seats[j]
		seats[j] = temp
	var capacity := nearest_po2(seats.size())
	var seeds: Array = SEEDS[capacity]
	games.clear()
	index = 0
	gone = 0
	labels.clear()
	for i in capacity - 1:
		var row := {"first": -1, "second": -1, "left": 0, "right": 0, "winner": -1}
		if i*2 < capacity:
			row.first = seats[seeds[i*2]]
			if seeds[i*2+1] < seats.size():
				row.second = seats[seeds[i*2+1]]
		games.append(row)
	_skip()
	return true

func finished() -> bool:
	return index >= games.size()

func winner() -> int:
	return games[-1].winner if finished() and not games.is_empty() else -1

func active() -> Array[int]:
	if finished():
		return []
	return [games[index].first, games[index].second]

func final() -> bool:
	return index == games.size()-1

func _advance(victor: int) -> void:
	games[index].winner = victor
	if not final():
		var parent := int((games.size()+1+index)/2)
		games[parent]["first" if index%2 == 0 else "second"] = victor
	index += 1

func _skip() -> void:
	# A bye gets no invented kill or win. A departed player can also have
	# won a previous game before the other half of the draw was decided.
	while not finished():
		var seats := remaining(games[index], gone)
		if seats.size() == 2:
			return
		_advance(seats[0] if not seats.is_empty() else -1)

func score(slot: int) -> bool:
	if finished() or slot not in active():
		return false
	var row := games[index]
	var key := "left" if slot == row.first else "right"
	row[key] += 1
	if row[key] == (2 if final() else 1):
		_advance(slot)
		_skip()
	return true

func depart(slot: int, nickname: String) -> bool:
	if finished() or slot < 0 or slot >= MAX_PLAYERS or (gone & (1 << slot)):
		return false
	for i in int((games.size()+1)/2):
		if slot in [games[i].first, games[i].second]:
			gone |= 1 << slot
			labels[slot] = nickname
			_skip()
			return true
	return false

func snapshot() -> Dictionary:
	return {"games": games.duplicate(true), "index": index, "gone": gone, "labels": labels.duplicate()}
