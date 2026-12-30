extends RefCounted
## A single finger owns the gesture. Do not let a server inventory update
## move a different weapon under that finger halfway through the drag.
const HOLD_MS := 260
const SLOP := 9.0
const GAP := 3.0
const CELL := Vector2(82, 50)
const COMPACT := Vector2(68, 44)
var pointer := -1
var start_ms := 0
var mask := 0
var equipped := 0
var life := 0
var panel := Rect2()
var cells: Dictionary[int, Rect2] = {}
var hovered := 0
var _origin := Vector2.ZERO
var _moved := false

func begin(id: int, point: Vector2, inventory: int, active: int, spawn: int, now: int) -> void:
	pointer = id
	_origin = point
	start_ms = now
	mask = inventory
	equipped = active
	life = spawn
	_moved = false

func clear() -> void:
	pointer = -1
	panel = Rect2()
	cells.clear()
	hovered = 0

func tapped(pos: Vector2, now: int) -> bool:
	return now - start_ms < HOLD_MS and not _moved and pos.distance_squared_to(_origin) <= SLOP * SLOP

func hit(pos: Vector2) -> int:
	for which: int in cells:
		if cells[which].has_point(pos):
			return which
	return 0

func track(pos: Vector2, now: int, anchor: Rect2, safe: Rect2) -> bool:
	if cells.is_empty():
		_moved = _moved or pos.distance_squared_to(_origin) > SLOP * SLOP
		if now - start_ms < HOLD_MS:
			return false
		_layout(anchor, safe)
		hovered = hit(pos)
		return true
	var next := hit(pos)
	if next == hovered:
		return false
	hovered = next
	return true

func _layout(anchor: Rect2, safe: Rect2) -> void:
	var guns: Array[int] = []
	var bits := mask
	var index := 1
	while bits > 0:
		if bits & 1:
			guns.append(index)
		bits >>= 1
		index += 1
	if guns.is_empty():
		return
	# Keep the entire original button free. Returning to it cancels.
	var edge := safe.grow(-5)
	var gap := anchor.grow(10)
	var rooms := [
		Rect2(edge.position, Vector2(edge.size.x, gap.position.y - edge.position.y)),
		Rect2(Vector2(edge.position.x, gap.end.y), Vector2(edge.size.x, edge.end.y - gap.end.y)),
		Rect2(edge.position, Vector2(gap.position.x - edge.position.x, edge.size.y)),
		Rect2(Vector2(gap.end.x, edge.position.y), Vector2(edge.end.x - gap.end.x, edge.size.y))
	]
	var best := -INF
	var target := COMPACT if guns.size() > 8 else CELL
	var extent := target
	var cols := 1
	var center := anchor.get_center()
	for side in rooms.size():
		var room: Rect2 = rooms[side]
		# Prefer a compact grid above or below the thumb. A relocated
		# control near mid-screen may have more space to either side.
		for columns in range(1, mini(guns.size(), 5) + 1):
			var rows := ceili(float(guns.size()) / columns)
			var dims := Vector2(columns, rows)
			var cell := ((room.size + Vector2.ONE * GAP) / dims - Vector2.ONE * GAP).floor().min(target)
			if cell.x < 44 or cell.y < 30:
				continue
			var grade := cell.x * cell.y - absf(columns - rows - 1) * 55 - (rows * columns - guns.size()) * 50
			if side >= 2:
				grade -= 150
			if grade <= best:
				continue
			best = grade
			extent = cell
			cols = columns
			var span := dims * (cell + Vector2.ONE * GAP) - Vector2.ONE * GAP
			var at := (center - span * 0.5).clamp(room.position, room.end - span)
			panel = Rect2(at.round(), span)
	if not panel.has_area():
		return
	for i in guns.size():
		@warning_ignore("integer_division")
		var row := i / cols
		var inset := (cols - mini(cols, guns.size() - row * cols)) * (extent.x + GAP) * 0.5
		var pos := panel.position + Vector2(i % cols, row) * (extent + Vector2.ONE * GAP)
		cells[guns[i]] = Rect2(pos + Vector2(roundf(inset), 0), extent)
