extends RefCounted
## Geometry shared by gameplay and the HUD editor. Persist only the controls
## that moved. All untouched controls keep their normal thumb/edge anchors.
const BUTTONS := ["move", "fire", "jump", "crouch", "aim", "reload", "weapon", "armory", "map", "health", "gear", "ping"]
# Place new defaults after saved controls so upgrades keep existing thumb positions.
const AUXILIARY := ["gear", "ping"]
const RADIUS := {"move": 44, "fire": 32, "jump": 25, "crouch": 25, "aim": 25, "reload": 25, "pause": 23, "gear": 22, "ping": 21}
const BOXES := {"map": Vector2(133, 31), "health": Vector2(85, 31),
	"weapon": Vector2(94, 31), "armory": Vector2(88, 31)}
const PADDING := {"map": 4, "health": 0, "weapon": 5, "armory": 4}
var safe := Rect2()
var toolbar := Rect2()
var tools := Rect2()
var hud_origin := Vector2.ZERO
var points: Dictionary[String, Vector2] = {}
var _positions: Dictionary[String, Vector2] = {}
var _hidden: Dictionary[String, bool] = {}
var _defaults: Dictionary[String, Vector2] = {}

func read(value: Variant) -> void:
	_positions.clear()
	_hidden.clear()
	if value is not Dictionary:
		return
	var positions: Variant = value.get("positions")
	var hidden: Variant = value.get("hidden")
	for key: String in BUTTONS:
		if hidden is Array and key in hidden:
			_hidden[key] = true
		if positions is Dictionary:
			var p: Variant = positions.get(key)
			if p is Vector2 and p.is_finite():
				_positions[key] = p.clamp(Vector2.ZERO, Vector2.ONE)

func snapshot() -> Dictionary:
	return {"positions": _positions.duplicate(), "hidden": _hidden.keys()}

func enabled(key: String) -> bool:
	return not _hidden.has(key)

func rect(key: String) -> Rect2:
	var size: Vector2 = BOXES[key]
	return Rect2(points[key] - size * 0.5, size)

func half_size(key: String) -> Vector2:
	if RADIUS.has(key):
		return Vector2.ONE * RADIUS[key]
	return BOXES[key] * 0.5 + Vector2.ONE * PADDING[key]

func hit(key: String, pos: Vector2) -> bool:
	if not enabled(key):
		return false
	if RADIUS.has(key):
		return pos.distance_to(points[key]) <= RADIUS[key]
	return rect(key).grow(PADDING[key]).has_point(pos)

func resize(viewport: Vector2, usable: Rect2) -> void:
	var start := usable.position.ceil()
	safe = Rect2(start, usable.end.floor() - start).grow(-1)
	var left := roundf(maxf(13, usable.position.x + 5))
	var right := roundf(minf(viewport.x - 13, usable.end.x - 5))
	var top := roundf(maxf(9, usable.position.y + 3))
	var bottom := roundf(minf(viewport.y - 9, usable.end.y - 4))
	hud_origin = Vector2(left, top)
	var center := (viewport * 0.5).round()
	# Reserve the scoreboard and the reticle, hit markers and reload gauge.
	# The editor uses these gaps so it never covers a draggable control.
	toolbar = Rect2(center.x - 73, top, 146, 32)
	tools = Rect2(center - Vector2(66, 46), Vector2(132, 96))
	_defaults = {
		"pause": Vector2(right - 16, top + 16),
		"map": hud_origin + BOXES.map * 0.5,
		"health": Vector2(right - 128, top) + BOXES.health * 0.5,
		"move": Vector2(left + 59, bottom - 59),
		"fire": Vector2(right - 66, bottom - 77),
		"jump": Vector2(right - 21, bottom - 124),
		"crouch": Vector2(right - 20, bottom - 24),
		"weapon": Vector2(right - 146, bottom - 35) + BOXES.weapon * 0.5,
		"armory": Vector2(right - 245, bottom - 35) + BOXES.armory * 0.5,
		"reload": Vector2(right - 128, bottom - 77),
		"aim": Vector2(right - 90, bottom - 133),
		"gear": Vector2(right - 88, top + 66),
		"ping": Vector2(left + 65, top + 65),
	}
	_reflow()

func reset() -> void:
	_positions.clear()
	_hidden.clear()
	_reflow()

func clamp_center(key: String, center: Vector2) -> Vector2:
	# Round the corner, not the center. Odd pixel dimensions need half-pixel
	# centers to keep the bitmap font on integral coordinates.
	var half := half_size(key)
	return (center - half).round().clamp(safe.position, safe.end - half * 2.0) + half

func _over_box(key: String, center: Vector2, box: Rect2) -> bool:
	if RADIUS.has(key):
		return center.distance_to(center.clamp(box.position, box.end)) <= RADIUS[key]
	var half := half_size(key)
	return Rect2(center - half, half * 2.0).intersects(box)

func fits(key: String, center: Vector2, editing := false) -> bool:
	var extent := half_size(key)
	if not safe.encloses(Rect2(center - extent, extent * 2.0)):
		return false
	if _over_box(key, center, toolbar) or _over_box(key, center, tools):
		return false
	for other: String in points:
		if key == other or not enabled(other):
			continue
		# New optional defaults may yield to a primary control during an
		# edit. An explicitly placed command button always keeps its spot.
		if editing and key not in AUXILIARY and other in AUXILIARY and not _positions.has(other):
			continue
		var pos := points[other]
		if not RADIUS.has(other):
			if _over_box(key, center, rect(other).grow(PADDING[other])):
				return false
		elif not RADIUS.has(key):
			if _over_box(other, pos, Rect2(center - extent, extent * 2.0)):
				return false
		elif center.distance_to(pos) <= RADIUS[key] + RADIUS[other]:
			return false
	return true

func _nearest_free(key: String, preferred: Vector2) -> Vector2:
	if fits(key, preferred):
		return preferred
	# Only needed after an aspect change or when restoring a hidden button
	# whose former home is now occupied. Search outwards on a 4-pixel grid.
	var rings := ceili(maxf(safe.size.x, safe.size.y) * 0.25)
	for radius in range(4, rings * 4 + 1, 4):
		for step in range(0, radius + 1, 4):
			for sign_x in [-1, 1]:
				for sign_y in [-1, 1]:
					for offset: Vector2 in [Vector2(radius * sign_x, step * sign_y), Vector2(step * sign_x, radius * sign_y)]:
						var candidate := preferred + offset
						if fits(key, candidate):
							return candidate
	return Vector2.INF

func _reflow(use_changes := true) -> void:
	points.clear()
	points["pause"] = clamp_center("pause", _defaults.pause)
	for pass_id in 3:
		for key: String in BUTTONS:
			var changed := use_changes and _positions.has(key)
			var order := 1 if changed else (2 if key in AUXILIARY else 0)
			if order != pass_id:
				continue
			var desired := safe.position + _positions[key] * safe.size if changed else _defaults[key]
			var position := clamp_center(key, desired)
			if enabled(key):
				position = _nearest_free(key, position)
				if not position.is_finite():
					if use_changes:
						_reflow(false)
						return
					position = clamp_center(key, _defaults[key])
			points[key] = position

func move(key: String, center: Vector2) -> void:
	if key not in BUTTONS or not enabled(key) or not fits(key, center, true):
		return
	points[key] = center
	_positions[key] = (center - safe.position) / safe.size
	if not fits(key, center):
		_reflow()

func toggle(key: String) -> bool:
	if key not in BUTTONS:
		return false
	if enabled(key):
		_hidden[key] = true
		return true
	var position := _nearest_free(key, points[key])
	if not position.is_finite():
		return false
	_hidden.erase(key)
	if position != points[key]:
		move(key, position)
	return true
