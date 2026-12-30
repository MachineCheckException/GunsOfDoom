extends RefCounted
## A route consists of walkable cell centres. Cover can be vaulted in play,
## but no validated route ever depends on a jump, mantle or diagonal gap.
const Doc = preload("res://tools/forge/document.gd")
const NONE := Vector2i(-1, -1)
const STEPS := [Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT, Vector2i.UP]
var red: Array[Vector2i] = []
var yellow: Array[Vector2i] = []
var targets: Array[Vector2i] = []
var source := NONE
var destination := NONE
var reachable: Dictionary[Vector2i, Vector2i] = {}
var blocked: Array[Vector2i] = []
var hidden: Array[Vector2i] = []
var open_cells := 0
var warning := ""

static func open(kind: String) -> bool:
	return kind in [Doc.FLOOR, Doc.RED, Doc.YELLOW]

func assess(doc: Doc, start := NONE) -> void:
	red = doc.locate(Doc.RED)
	yellow = doc.locate(Doc.YELLOW)
	targets = doc.locate(Doc.TARGET)
	reachable.clear()
	blocked.clear()
	hidden.clear()
	source = NONE
	destination = NONE
	open_cells = doc.locate(Doc.FLOOR).size() + red.size() + yellow.size()
	if start in red or start in yellow:
		source = start
	elif not red.is_empty():
		source = red[0]
	elif not yellow.is_empty():
		source = yellow[0]
	if source != NONE:
		_scan(doc)
	for here in red + yellow:
		if not reachable.has(here):
			blocked.append(here)
	for point in targets:
		var found := false
		for delta: Vector2i in STEPS:
			if reachable.has(point + delta):
				found = true
				break
		if not found:
			hidden.append(point)
	if red.is_empty() or yellow.is_empty():
		warning = "Нужны старты двух команд"
	elif not blocked.is_empty():
		warning = "Отрезано стартов · %d" % blocked.size()
	elif not hidden.is_empty():
		warning = "Нет подхода к мишеням · %d" % hidden.size()
	elif reachable.size() < open_cells:
		warning = "Изолировано клеток · %d" % (open_cells - reachable.size())
	else:
		warning = ""

func _scan(doc: Doc) -> void:
	var queue: Array[Vector2i] = [source]
	reachable[source] = source
	var seek := Doc.YELLOW if doc.tile(source) == Doc.RED else Doc.RED
	var cursor := 0
	while cursor < queue.size():
		var at := queue[cursor]
		cursor += 1
		if destination == NONE and doc.tile(at) == seek:
			destination = at
		for delta: Vector2i in STEPS:
			var next := at + delta
			if open(doc.tile(next)) and not reachable.has(next):
				reachable[next] = at
				queue.append(next)

func playable() -> bool:
	return not red.is_empty() and not yellow.is_empty() and blocked.is_empty()

func path_to(cell: Vector2i) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	if reachable.has(cell):
		while cell != source:
			result.append(cell)
			cell = reachable[cell]
		result.append(source)
		result.reverse()
	return result

func path() -> Array[Vector2i]:
	return path_to(destination)

func meters() -> int:
	return maxi(0, path().size() - 1) * int(Doc.CELL)
