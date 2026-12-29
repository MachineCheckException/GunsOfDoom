extends "res://logic/pixel_canvas.gd"
## Match inventory is authoritative. A selection is an intent, never a local
## purchase. All hit rectangles use the same centered coordinates as the art.
signal selected(id: int)
signal canceled
const Ballistics = preload("res://logic/ballistics.gd")
const Wire = preload("res://logic/net_wire.gd")
const CARD := Rect2(-234, -126, 468, 252)
const BACK := Rect2(190, -120, 38, 32)
const TYPES := ["АВТОМАТ", "ДРОБОВИК", "ПП", "ВИНТОВКА", "ПИСТОЛЕТ"]
const ROW_WIDTH := 456
const GAP := 4
const SHIELD_COUNT := Ballistics.ITEM_COUNT - Ballistics.WEAPON_COUNT
const WEAPON_STRIDE := (ROW_WIDTH + GAP) / Ballistics.WEAPON_COUNT
const SHIELD_STRIDE := (ROW_WIDTH + GAP) / SHIELD_COUNT
const NONE := -1
const POINTER_MOUSE := -2
const CLOSE := 0

var current_weapon := Ballistics.PISTOL:
	set(value):
		if current_weapon != value:
			current_weapon = value
			queue_redraw()
var credits := 0:
	set(value):
		if credits != value:
			credits = value
			queue_redraw()
var owned_mask := Ballistics.STARTER_MASK:
	set(value):
		if owned_mask != value:
			owned_mask = value
			queue_redraw()
var armor := 0:
	set(value):
		if armor != value:
			armor = value
			queue_redraw()
var free_roam := false:
	set(value):
		if free_roam != value:
			free_roam = value
			queue_redraw()

var _mobile := false
var _pointer := NONE
var _pressed := NONE
var _focus := NONE
var _previous_gun := NONE

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_mobile = OS.has_feature("android") or "--touch" in OS.get_cmdline_user_args()
	visibility_changed.connect(_reset_pointer)
	resized.connect(_reset_pointer)

func _reset_pointer() -> void:
	_pointer = NONE
	_pressed = NONE
	_focus = NONE
	_previous_gun = NONE
	queue_redraw()

func weapon_button(which: int) -> Rect2:
	if Ballistics.valid_weapon(which):
		return Rect2(-228 + (which - 1) * WEAPON_STRIDE, -84, WEAPON_STRIDE - GAP, 128)
	if Ballistics.valid_item(which):
		return Rect2(-228 + (which - Ballistics.LIGHT_SHIELD) * SHIELD_STRIDE, 48, SHIELD_STRIDE - GAP, 48)
	return Rect2()

func _target(pos: Vector2) -> int:
	var local := pos - (size * 0.5).round()
	if BACK.has_point(local):
		return CLOSE
	for which in range(1, Ballistics.ITEM_COUNT + 1):
		if weapon_button(which).has_point(local):
			return which
	return NONE

func _owned(which: int) -> bool:
	return Ballistics.valid_weapon(which) and (free_roam or bool(owned_mask & (1 << (which - 1))))

func _available(which: int) -> bool:
	if not Ballistics.valid_item(which):
		return false
	if not Ballistics.valid_weapon(which) and Ballistics.shield_capacity(which) <= armor:
		return false
	return free_roam or _owned(which) or credits >= Ballistics.price(which)

func _select(which: int) -> void:
	if which == CLOSE:
		canceled.emit()
	elif _available(which):
		selected.emit(which)

func _point(id: int, pos: Vector2, down: bool) -> void:
	if down:
		if _pointer != NONE:
			return
		_pointer = id
		var target := _target(pos)
		_focus = target
		_pressed = target if target == CLOSE or _available(target) else NONE
		queue_redraw()
	elif _pointer == id:
		# Commit on release over the same card. A canceled touch, a swipe or
		# another finger left over from the game must never spend points.
		var choice := _pressed
		_reset_pointer()
		if choice != NONE and choice == _target(pos):
			_select(choice)

func _hover(id: int, pos: Vector2) -> void:
	if _pointer != NONE:
		if id == _pointer and _focus != NONE and _target(pos) != _focus:
			_pressed = NONE
			_focus = NONE
			queue_redraw()
		return
	var choice := _target(pos)
	if id == POINTER_MOUSE and _focus != choice:
		_focus = choice
		queue_redraw()

func handle(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventScreenTouch:
		if event.canceled:
			if event.index == _pointer:
				_reset_pointer()
		else:
			_point(event.index, event.position, event.pressed)
	elif event is InputEventScreenDrag:
		_hover(event.index, event.position)
	elif event is InputEventMouseButton and not _mobile and event.button_index == MOUSE_BUTTON_LEFT:
		if event.canceled:
			if _pointer == POINTER_MOUSE:
				_reset_pointer()
		else:
			_point(POINTER_MOUSE, event.position, event.pressed)
	elif event is InputEventMouseMotion and not _mobile:
		_hover(POINTER_MOUSE, event.position)
	elif event is InputEventKey and event.pressed and not event.echo:
		var code: int = event.physical_keycode if event.physical_keycode else event.keycode
		if code in [KEY_ESCAPE, KEY_B]:
			_reset_pointer()
			canceled.emit()
		elif _pointer != NONE:
			return
		elif code >= KEY_1 and code < KEY_1 + Ballistics.ITEM_COUNT:
			_select(code - KEY_1 + 1)
		elif code >= KEY_KP_1 and code < KEY_KP_1 + Ballistics.ITEM_COUNT:
			_select(code - KEY_KP_1 + 1)
		elif code in [KEY_ENTER, KEY_KP_ENTER]:
			_select(_focus if _focus != NONE else current_weapon)
		elif code in [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN]:
			_navigate(code)

func _navigate(code: int) -> void:
	var item := _focus if _focus > 0 else current_weapon
	var gun := Ballistics.valid_weapon(item)
	if code in [KEY_LEFT, KEY_RIGHT]:
		var step := 1 if code == KEY_RIGHT else -1
		var first := 1 if gun else Ballistics.LIGHT_SHIELD
		var count := Ballistics.WEAPON_COUNT if gun else SHIELD_COUNT
		_focus = first + posmod(item - first + step, count)
	elif gun:
		_previous_gun = item
		_focus = Ballistics.LIGHT_SHIELD if weapon_button(item).get_center().x <= 0 else Ballistics.HEAVY_SHIELD
	else:
		# Return to the column above the shield, preserving the previous gun
		# when the user moved down and back up without changing sides.
		var left := item == Ballistics.LIGHT_SHIELD
		var previous_left := weapon_button(_previous_gun).get_center().x <= 0
		var column := (weapon_button(item).get_center().x - weapon_button(1).position.x) / WEAPON_STRIDE
		_focus = _previous_gun if _previous_gun > 0 and left == previous_left else floori(column) + 1
	queue_redraw()

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("061422c4"))
	draw_set_transform((size * 0.5).round())
	draw_rect(CARD, DARK)
	bar(-234, -126, 468, 2, AQUA)
	label(-226, -117, "МАГАЗИН", PAPER, 2)
	label(-226, -97, "%d ПАТРОНОВ В МАГАЗИНЕ" % Ballistics.MAG_SIZE, MUTED)
	var maximum := Ballistics.shield_capacity(Ballistics.HEAVY_SHIELD)
	label(-81, -114, "ЩИТ", MUTED)
	_right(8, -114, "%d/%d" % [armor, maximum], AQUA)
	bar(-81, -101, 89, 5, Color("2c4350"))
	if armor > 0:
		bar(-81, -101, roundi(89.0 * armor / maximum), 5, AQUA)
	for i in range(1, 10):
		bar(-81 + i * 9 - 1, -101, 1, 5, DARK)
	var balance := "ТРЕНИРОВКА" if free_roam else "%d ОЧК." % credits
	var zoom := 2 if balance.length() <= 11 else 1
	_right(175, -102 - 4 * zoom, balance, AQUA if free_roam else GOLD, zoom)
	draw_rect(BACK, Color("43606a") if _focus == CLOSE else INK)
	for i in range(-5, 6):
		bar(208 + i, -105 + i, 2, 2, PAPER)
		bar(208 - i, -105 + i, 2, 2, PAPER)
	for which in range(1, Ballistics.ITEM_COUNT + 1):
		_item(which)
	if free_roam:
		centered(0, 107, "ВСЁ БЕСПЛАТНО   /   БЕСКОНЕЧНЫЙ ЗАПАС   /   ЩИТЫ НЕ СКЛАДЫВАЮТСЯ", MUTED)
	else:
		label(-225, 107, "1 ЗА УРОН   /   +%d ЗА ФРАГ" % Ballistics.KILL_REWARD, MUTED)
		centered(24, 107, "ЩИТЫ НЕ СКЛАДЫВАЮТСЯ", MUTED)
		_right(225, 107, "ПОКУПКИ ДО СМЕРТИ", GOLD)

func _right(end: int, y: int, text: String, color: Color, zoom := 1) -> void:
	label(end - (text.length() * 6 - 1) * zoom, y, text, color, zoom)

func _item(which: int) -> void:
	var box := weapon_button(which)
	var x := int(box.position.x)
	var y := int(box.position.y)
	var gun := Ballistics.valid_weapon(which)
	var active := which == current_weapon if gun else armor == Ballistics.shield_capacity(which)
	var available := _available(which)
	var color := AQUA if active else (PAPER if free_roam or _owned(which) else GOLD)
	var hover := which == _focus
	var fill := Color("15363e") if active else INK
	if hover:
		fill = Color("30515b") if _pressed == which else Color("213443")
	draw_rect(box, fill)
	if active or hover:
		draw_rect(box.grow(-0.5), color if active or available else MUTED, false, 1)
	bar(x + 5, y + 5, 13, 12, color if active or available else MUTED)
	centered(x + 11, y + 8, str(which), DARK)
	if gun:
		_right(x + 82, y + 8, TYPES[which - 1], MUTED)
		centered(x + 44, y + 21, Ballistics.weapon_name(which), AQUA if active else PAPER, 2)
		_silhouette(which, x + 5, y + 41, color)
		_stats(which, x + 7, y + 70)
		_action(which, x + 4, y + 101, 80, active, available)
	else:
		_shield(x + 21, y + 8, which == Ballistics.HEAVY_SHIELD)
		label(x + 57, y + 8, "ЛЁГКИЙ" if which == Ballistics.LIGHT_SHIELD else "ТЯЖЁЛЫЙ", PAPER, 2)
		label(x + 57, y + 29, "ЗАЩИТА %d" % Ballistics.shield_capacity(which), AQUA)
		_action(which, x + 145, y + 12, 74, active, available)

func _action(which: int, x: int, y: int, width: int, active: bool, available: bool) -> void:
	var cost := Ballistics.price(which)
	var middle := x + (width >> 1)
	var free := free_roam or _owned(which)
	if active or available:
		bar(x, y, width, 23, AQUA if active else (PAPER if free else GOLD))
		var action := "ВЗЯТО" if active else ("ВЗЯТЬ" if free else "КУПИТЬ %d" % cost)
		centered(middle, y + 8, action, DARK)
	else:
		bar(x, y, width, 23, DARK)
		if not Ballistics.valid_weapon(which) and armor > Ballistics.shield_capacity(which):
			centered(middle, y + 8, "СЛАБЕЕ", MUTED)
		elif credits == 0:
			# With no earnings the price already states the full shortfall.
			var price := "%d ОЧК." % cost
			var lock := middle - 6 - price.length() * 3
			bar(lock + 2, y + 6, 5, 5, MUTED)
			bar(lock + 3, y + 7, 3, 3, DARK)
			bar(lock, y + 10, 9, 7, MUTED)
			bar(lock + 4, y + 12, 1, 3, DARK)
			label(lock + 14, y + 8, price, GOLD)
		else:
			centered(middle, y + 3, "%d ОЧК." % cost, GOLD)
			centered(middle, y + 13, "ЕЩЁ %d ОЧК." % [cost - credits], MUTED)

func _stats(which: int, x: int, y: int) -> void:
	var damage := str(Ballistics.base_damage(which))
	var pellets := Ballistics.projectile_count(which)
	if pellets > 1:
		damage += "X%d" % pellets
	label(x, y, "УРОН", MUTED)
	_right(x + 74, y, damage, PAPER)
	label(x, y + 10, "ВЫСТ/М", MUTED)
	_right(x + 74, y + 10, str(roundi(60.0 * Wire.HZ / Ballistics.cooldown_ticks(which))), PAPER)
	label(x, y + 20, "ПЕРЕЗ.", MUTED)
	_right(x + 74, y + 20, "%.1f С" % (float(Ballistics.reload_duration(which)) / Wire.HZ), PAPER)

func _shield(x: int, y: int, heavy: bool) -> void:
	# Two bevels and a split face keep the capacity badges distinct from guns.
	var rim := GOLD if heavy else AQUA
	var facet := Color("785232") if heavy else Color("225365")
	var face := Color("4a3830") if heavy else Color("1b394b")
	slant(x + 3, x + 26, y, x, x + 29, y + 4, rim)
	slant(x, x + 29, y + 5, x + 2, x + 27, y + 19, rim)
	slant(x + 2, x + 27, y + 20, x + 14, x + 15, y + 31, rim)
	slant(x + 3, x + 26, y + 3, x + 5, x + 24, y + 18, face)
	slant(x + 5, x + 24, y + 19, x + 14, x + 15, y + 27, face)
	slant(x + 3, x + 14, y + 3, x + 5, x + 14, y + 18, facet)
	slant(x + 5, x + 14, y + 19, x + 14, x + 14, y + 27, facet)
	for i in (2 if heavy else 1):
		var top := y + (7 + i * 7 if heavy else 11)
		for j in 7:
			bar(x + 8 + j, top + (j >> 1), 1, 3, PAPER)
			bar(x + 21 - j, top + (j >> 1), 1, 3, PAPER)

func _pistol(x: int, y: int) -> void:
	var blue := Color("4864db")
	var sight := Color("ceff59")
	var steel := Color("8ba3bf")
	var navy := Color("273963")
	bar(x + 3, y + 1, 4, 3, steel)
	bar(x + 30, y, 3, 3, sight)
	bar(x + 1, y + 3, 34, 7, navy)
	bar(x + 1, y + 3, 32, 2, steel)
	bar(x + 1, y + 5, 21, 4, blue)
	bar(x + 34, y + 5, 3, 4, steel)
	for i in 3:
		bar(x + 4 + i * 3, y + 5, 1, 3, INK)
	bar(x + 4, y + 10, 27, 2, steel)
	bar(x + 19, y + 11, 2, 6, steel)
	bar(x + 12, y + 16, 8, 1, steel)
	bar(x + 15, y + 12, 1, 3, steel)
	slant(x + 5, x + 13, y + 10, x, x + 8, y + 23, steel)
	slant(x + 6, x + 12, y + 11, x + 2, x + 8, y + 21, blue)
	bar(x, y + 22, 10, 2, navy)
	bar(x + 1, y + 23, 8, 1, sight)

func _silhouette(which: int, x: int, y: int, color: Color) -> void:
	# Pixel side profiles use the corresponding stock, barrel and magazine
	# lengths so the cards stay recognizable before their names are read.
	if which == Ballistics.PISTOL:
		_pistol(x + 20, y)
		return
	var steel := Color("859fa5")
	var edge := Color("d3e2d9")
	var length: int = [71, 74, 57, 78][which - 1]
	x += (78 - length) >> 1
	var receiver := x + (11 if which == 3 else 18)
	var guard := receiver + 20
	var muzzle := x + length
	bar(x, y + 6, receiver - x + 2, 5, steel)
	bar(x, y + 6, 4, 10, edge)
	bar(receiver, y + 5, 21, 8, edge)
	bar(receiver, y + 5, 21, 2, steel)
	bar(receiver + 3, y + 13, 5, 8, steel)
	bar(receiver + 8, y + 14, 4, 2, steel)
	bar(receiver + 2, y + 8, 8, 2, color)
	bar(guard, y + 7, muzzle - guard, 3, edge)
	bar(muzzle - 5, y + 6, 5, 5, steel)
	match which:
		1:
			bar(receiver + 6, y + 1, 8, 4, color)
			slant(guard - 7, guard - 2, y + 13, guard - 4, guard + 1, y + 22, steel)
			bar(guard, y + 5, 18, 7, steel)
			for i in 4:
				bar(guard + 2 + i * 4, y + 6, 2, 3, INK)
		2:
			bar(guard, y + 11, 25, 2, edge)
			bar(guard + 2, y + 9, 17, 6, color)
			for i in 4:
				bar(guard + 4 + i * 4, y + 10, 1, 4, DARK)
			bar(muzzle - 6, y + 4, 3, 3, color)
		3:
			bar(receiver + 4, y + 2, 11, 3, steel)
			bar(receiver + 14, y + 13, 5, 11, color)
			bar(guard, y + 5, 8, 7, steel)
			bar(guard + 8, y + 6, 12, 5, color)
		4:
			bar(receiver + 9, y + 1, 3, 5, steel)
			bar(receiver - 1, y, 23, 3, color)
			bar(receiver - 2, y - 1, 4, 5, steel)
			bar(receiver + 19, y - 1, 6, 5, steel)
			bar(receiver + 13, y + 13, 7, 5, steel)
			bar(guard, y + 6, 16, 5, steel)
