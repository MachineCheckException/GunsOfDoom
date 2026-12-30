extends "res://logic/arena_canvas.gd"
## Match inventory is authoritative. A selection is an intent, never a local
## purchase. All hit rectangles use the same centered coordinates as the art.
signal selected(id: int)
signal canceled
const Ballistics = preload("res://logic/ballistics.gd")
const Wire = preload("res://logic/net_wire.gd")
const TYPES := ["Автомат", "Дробовик", "Пистолет-пулемёт", "Снайперская", "Пистолет", "Пулемёт"]
const PROFILES := [
	preload("res://art/ui/weapons/pulse.png"), preload("res://art/ui/weapons/scatter.png"),
	preload("res://art/ui/weapons/viper.png"), preload("res://art/ui/weapons/pike.png"),
	preload("res://art/ui/weapons/dart.png"), preload("res://art/ui/weapons/rivet.png")
]
const GAP := 4
const SHIELD_COUNT := Ballistics.ITEM_COUNT - Ballistics.WEAPON_COUNT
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
var _origin := Vector2.ZERO
var _scale := 1.0
var _stride := 76
var card := Rect2()
var back := Rect2()

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_mobile = OS.has_feature("android") or "--touch" in OS.get_cmdline_user_args()
	visibility_changed.connect(_layout)
	resized.connect(_layout)
	_layout()

func _layout() -> void:
	var safe := Rect2(Vector2.ZERO, size)
	if OS.has_feature("android"):
		var usable := Rect2(DisplayServer.get_display_safe_area())
		var screen := Vector2(DisplayServer.window_get_size())
		if usable.has_area() and screen.x > 0 and screen.y > 0:
			var ratio := size / screen
			var area := safe.intersection(Rect2(usable.position * ratio, usable.size * ratio))
			if area.size.x >= size.x * 0.75 and area.size.y >= size.y * 0.75:
				safe = area
	_origin = safe.get_center().round()
	# Widen the cards on landscape phones. Only a notch or an inset smaller
	# than the base canvas needs scaling. Input uses this same transform.
	_scale = clampf(minf(safe.size.x / 480.0, safe.size.y / 270.0), 0.01, 1.0)
	_stride = clampi(floori((safe.size.x / _scale - 24) / Ballistics.WEAPON_COUNT), 76, 90)
	var width := _stride * Ballistics.WEAPON_COUNT + 8
	card = Rect2(-width * 0.5, -126, width, 252)
	var close_height := minf(40.0, 32.0 / _scale)
	back = Rect2(card.end.x - 44, -106 - close_height * 0.5, 38, close_height)
	_reset_pointer()

func _reset_pointer() -> void:
	_pointer = NONE
	_pressed = NONE
	_focus = NONE
	_previous_gun = NONE
	queue_redraw()

func weapon_button(which: int) -> Rect2:
	var start := card.position.x + 6
	if Ballistics.valid_weapon(which):
		return Rect2(start + (which - 1) * _stride, -84, _stride - GAP, 138)
	if Ballistics.valid_item(which):
		var stride := _stride * Ballistics.WEAPON_COUNT / SHIELD_COUNT
		return Rect2(start + (which - Ballistics.LIGHT_SHIELD) * stride, 58, stride - GAP, 40)
	return Rect2()

func _target(pos: Vector2) -> int:
	var local := (pos - _origin) / _scale
	if back.has_point(local):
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
		var column := (weapon_button(item).get_center().x - weapon_button(1).position.x) / _stride
		_focus = _previous_gun if _previous_gun > 0 and left == previous_left else floori(column) + 1
	queue_redraw()

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("10131696"))
	draw_set_transform(_origin, 0, Vector2.ONE * _scale)
	draw_rect(card, Color("15191cfa"))
	var edge := card.end.x - 14
	caption(-edge, -106, "Магазин", 21, CHALK, LEFT, true)
	shield_shape(Vector2(-48, -104), 7, BLUE)
	caption(-36, -105, "Щит  %d / %d" % [armor, Ballistics.MAX_SHIELD], 12, BLUE, LEFT, true)
	var balance := "Свободная игра" if free_roam else "%d очк." % credits
	caption(back.position.x - 12, -106, balance, 17, ORANGE, RIGHT, true)
	if _focus == CLOSE:
		draw_rect(back, PRESSED)
	for sign_x: int in [-1, 1]:
		var arm := Vector2(sign_x * 5, 5)
		draw_line(back.get_center() - arm, back.get_center() + arm, CHALK, 1.8, true)
	for which in range(1, Ballistics.ITEM_COUNT + 1):
		_item(which)
	if free_roam:
		caption(0, 110, "Всё бесплатно.   Любое оружие можно испробовать сразу.", 11, LIGHT, MID)
	else:
		caption(-edge, 111, "Убийство  +%d      Помощь  +%d" % [Ballistics.KILL_REWARD, Ballistics.ASSIST_REWARD], 11, CHALK, LEFT, true)
		caption(edge, 111, "Возрождение  +%d     Баланс от %d" % [Ballistics.RESPAWN_REWARD, Ballistics.RESPAWN_MIN], 11, LIGHT, RIGHT)

func _item(which: int) -> void:
	var box := weapon_button(which)
	var x := box.position.x
	var y := box.position.y
	var center := box.get_center()
	var gun := Ballistics.valid_weapon(which)
	var active := which == current_weapon if gun else armor == Ballistics.shield_capacity(which)
	var hover := which == _focus
	var available := _available(which)
	draw_rect(box, PRESSED if hover else (Color("343330") if active else Color("24292e")))
	if hover:
		draw_rect(box.grow(-0.5), ORANGE if available else LIGHT, false, 1.0)
	if not _mobile:
		keycap(x + 10, y + 11, str(which), LIGHT)
	if gun:
		var title_size := 13 if not _mobile and box.size.x < 80 else 14
		caption(center.x + (0 if _mobile else 8), y + 10, Ballistics.weapon_name(which), title_size, CHALK, MID, true)
		var role: String = TYPES[which - 1]
		if which == 3 and measure(role, 10) > box.size.x - 8:
			role = "ПП"
		caption(center.x, y + 23, role, 10, LIGHT, MID)
		var texture: Texture2D = PROFILES[which - 1]
		var extent := texture.get_size()
		var span := extent * minf((box.size.x - 8) / extent.x, 31 / extent.y)
		draw_texture_rect(texture, Rect2(Vector2(center.x, y + 45) - span * 0.5, span), false)
		_stats(which, box)
		_action(which, Rect2(x + 4, y + 110, box.size.x - 8, 24), active, available)
	else:
		var heavy := which == Ballistics.HEAVY_SHIELD
		var point := Vector2(x + 31, center.y)
		shield_shape(point, 14, BLUE)
		shield_shape(point, 11.6, COAL)
		for j in (2 if heavy else 1):
			stroke(point + Vector2(0, j * 5 - (2 if heavy else 0)), [Vector2(-6,-2), Vector2(0,1.5), Vector2(6,-2)], BLUE, 2.2)
		caption(x + 49, y + 12, "Тяжёлый щит" if heavy else "Лёгкий щит", 13, CHALK, LEFT, true)
		caption(x + 49, y + 28, "Защита   %d" % Ballistics.shield_capacity(which), 11, BLUE)
		_action(which, Rect2(box.end.x - 86, y + 8, 80, 24), active, available)

func _action(which: int, rect: Rect2, active: bool, available: bool) -> void:
	var cost := Ballistics.price(which)
	var mid := rect.get_center()
	var free := free_roam or _owned(which)
	if active:
		stroke(mid - Vector2(24, 0), [Vector2(-3,0), Vector2(-1,2.4), Vector2(4,-3.3)], ORANGE, 1.8)
		caption(mid.x + 5, mid.y, "Взято", 12, ORANGE, MID, true)
	elif available:
		var fill := CHALK if free else ORANGE
		draw_rect(rect, fill.lightened(0.18) if _pressed == which else fill)
		var text := "Взять" if free else "Купить  %d" % cost
		caption(mid.x, mid.y - 0.3, text, 11 if rect.size.x < 71 else 12, COAL, MID, true)
	elif not Ballistics.valid_weapon(which) and armor > Ballistics.shield_capacity(which):
		caption(mid.x, mid.y, "Ваш крепче", 11, LIGHT, MID)
	else:
		caption(mid.x, mid.y - 5, "%d очк." % cost, 11, CHALK, MID, true)
		caption(mid.x, mid.y + 6, "Нужно ещё %d" % (cost - credits), 9, LIGHT, MID)

func _stats(which: int, box: Rect2) -> void:
	var damage := str(Ballistics.base_damage(which))
	var pellets := Ballistics.projectile_count(which)
	if pellets > 1:
		damage += " × %d" % pellets
	var rate := str(roundi(60.0 * Wire.HZ / Ballistics.cooldown_ticks(which)))
	if which == Ballistics.RIVET:
		rate += "–%d" % roundi(60.0 * Wire.HZ / Ballistics.cooldown_ticks(which, Ballistics.RAMP_MAX))
	var reload_time := ("%.1f с" % (float(Ballistics.reload_duration(which)) / Wire.HZ)).replace(".", ",")
	var values := [damage, rate, str(Ballistics.capacity(which)), reload_time]
	var labels := ["Урон", "Выстр./мин", "Патроны", "Перезарядка"]
	if box.size.x < 80:
		labels[1] = "Темп/мин"
		labels[3] = "Перезар."
	if which == Ballistics.RIVET:
		labels[1] = "В/мин" if box.size.x < 80 else "Темп/мин"
	for i in values.size():
		var y := box.position.y + 67 + i * 11
		caption(box.position.x + 5, y, labels[i], 9, LIGHT)
		caption(box.end.x - 5, y, values[i], 10, CHALK, RIGHT, true)
