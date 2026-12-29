extends "res://logic/pixel_canvas.gd"
## Match inventory is authoritative. A selection is an intent, never a local
## purchase. All hit rectangles use the same centered coordinates as the art.
signal selected(weapon: int)
signal canceled
const Ballistics = preload("res://logic/ballistics.gd")
const Wire = preload("res://logic/net_wire.gd")
const CARD := Rect2(-204, -119, 408, 238)
const BACK := Rect2(157, -115, 40, 34)
const TYPES := ["RIFLE", "SHOTGUN", "SMG", "MARKSMAN"]
const NONE := -1
const POINTER_MOUSE := -2
const CLOSE := 0

var current_weapon := 1:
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
var free_roam := false:
	set(value):
		if free_roam != value:
			free_roam = value
			queue_redraw()

var _mobile := false
var _pointer := NONE
var _pressed := NONE
var _focus := NONE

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
	queue_redraw()

func weapon_button(which: int) -> Rect2:
	var index := which - 1
	return Rect2(-194 + (index % 2) * 197, -77 + (index >> 1) * 84, 191, 78)

func _target(pos: Vector2) -> int:
	var local := pos - (size * 0.5).round()
	if BACK.has_point(local):
		return CLOSE
	for which in range(1, Ballistics.WEAPON_COUNT + 1):
		if weapon_button(which).has_point(local):
			return which
	return NONE

func _owned(which: int) -> bool:
	return free_roam or bool(owned_mask & (1 << (which - 1)))

func _available(which: int) -> bool:
	return Ballistics.valid_weapon(which) and (_owned(which) or credits >= Ballistics.price(which))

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
		if id == _pointer and _pressed != NONE and _target(pos) != _pressed:
			_pressed = NONE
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
		_point(POINTER_MOUSE, event.position, event.pressed)
	elif event is InputEventMouseMotion and not _mobile:
		_hover(POINTER_MOUSE, event.position)
	elif event is InputEventKey and event.pressed and not event.echo:
		var code: int = event.physical_keycode if event.physical_keycode else event.keycode
		var focused := _focus if _focus > 0 else current_weapon
		match code:
			KEY_ESCAPE, KEY_B:
				canceled.emit()
			KEY_1, KEY_2, KEY_3, KEY_4:
				_select(code - KEY_1 + 1)
			KEY_KP_1, KEY_KP_2, KEY_KP_3, KEY_KP_4:
				_select(code - KEY_KP_1 + 1)
			KEY_ENTER, KEY_KP_ENTER:
				_select(focused)
			KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN:
				var axis := 1 if code in [KEY_LEFT, KEY_RIGHT] else 2
				_focus = ((focused - 1) ^ axis) + 1
				queue_redraw()

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("061422c4"))
	draw_set_transform((size * 0.5).round())
	draw_rect(CARD, DARK)
	bar(-204, -119, 408, 2, AQUA)
	label(-193, -104, "ARMORY", PAPER, 2)
	if not free_roam:
		label(-93, -106, "%d ROUNDS PER MAG" % Ballistics.MAG_SIZE, PAPER)
		label(-93, -95, "UNLIMITED MAGS", MUTED)
	if free_roam:
		label(33, -104, "FREE ROAM", AQUA, 2)
	else:
		var balance := "%d PTS" % credits
		var zoom := 2 if balance.length() <= 11 else 1
		label(145 - (balance.length() * 6 - 1) * zoom, -97 - 3 * zoom, balance, GOLD, zoom)
	draw_rect(BACK, Color("43606a") if _focus == CLOSE or _pressed == CLOSE else INK)
	for i in range(-5, 6):
		bar(176 + i, -99 + i, 2, 2, PAPER)
		bar(176 - i, -99 + i, 2, 2, PAPER)
	for which in range(1, Ballistics.WEAPON_COUNT + 1):
		_weapon_card(which)
	if free_roam:
		centered(0, 98, "ALL WEAPONS FREE   /   UNLIMITED %d-ROUND MAGS" % Ballistics.MAG_SIZE, MUTED)
	else:
		centered(0, 93, "1 PT PER HP OF DAMAGE   /   +%d PTS PER KILL" % Ballistics.KILL_REWARD, PAPER)
		centered(0, 104, "KEEP YOUR WEAPONS UNTIL YOU LEAVE THE MATCH", MUTED)

func _weapon_card(which: int) -> void:
	var box := weapon_button(which)
	var x := int(box.position.x)
	var y := int(box.position.y)
	var active := which == current_weapon
	var owned := _owned(which)
	var cost := Ballistics.price(which)
	var blocked := not owned and credits < cost
	var color := AQUA if active else (PAPER if owned else GOLD)
	var pressed := _pressed == which
	var focus := _focus == which and _pointer == NONE
	draw_rect(box, Color("24444c") if pressed or focus else (Color("17323a") if active else INK))
	if active or focus or pressed:
		draw_rect(box.grow(-0.5), color, false, 1)
	bar(x + 7, y + 6, 15, 15, color)
	centered(x + 14, y + 10, str(which), DARK)
	label(x + 28, y + 7, Ballistics.weapon_name(which), PAPER, 2)
	var kind: String = TYPES[which - 1]
	label(x + 184 - (kind.length() * 6 - 1), y + 11, kind, MUTED)
	_silhouette(which, x + 8, y + 28, color)
	var damage := str(Ballistics.base_damage(which))
	var pellets := Ballistics.projectile_count(which)
	if pellets > 1:
		damage += "X%d" % pellets
	var rpm := roundi(60.0 * Wire.HZ / Ballistics.cooldown_ticks(which))
	var duration := float(Ballistics.reload_duration(which)) / Wire.HZ
	label(x + 91, y + 26, damage + " DMG", PAPER)
	label(x + 91, y + 36, "%d RPM" % rpm, MUTED)
	label(x + 91, y + 46, "%.1f S RELOAD" % duration, MUTED)
	bar(x + 6, y + 58, 179, 15, DARK if blocked else color)
	if blocked:
		label(x + 11, y + 62, "%d PTS" % cost, GOLD)
		label(x + 102, y + 62, "NEED %d MORE" % [cost - credits], MUTED)
	elif owned:
		var action := "EQUIPPED" if active else ("EQUIP" if free_roam else "OWNED   /   EQUIP")
		centered(x + 95, y + 62, action, DARK)
	else:
		centered(x + 95, y + 62, "BUY + EQUIP   %d PTS" % cost, DARK)

func _silhouette(which: int, x: int, y: int, color: Color) -> void:
	# Pixel side profiles use the corresponding stock, barrel and magazine
	# lengths so the cards stay recognizable before their names are read.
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
