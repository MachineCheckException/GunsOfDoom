extends "res://logic/arena_canvas.gd"
## Match inventory is authoritative. A selection is an intent, never a local
## purchase. All hit rectangles use the same centered coordinates as the art.
signal selected(id: int)
signal device_selected(kind: int)
signal canceled
const Ballistics = preload("res://logic/ballistics.gd")
const Wire = preload("res://logic/net_wire.gd")
const Extra = preload("res://logic/extra_models.gd")
const GearIcons = preload("res://logic/gear_icons.gd")
const Catalog = preload("res://logic/device_catalog.gd")
const TYPES := ["Автомат", "Дробовик", "Пистолет-пулемёт", "Снайперская", "Пистолет", "Пулемёт",
	"Нож", "Револьвер", "Очередь по 3", "Двустволка", "Самозарядная", "С глушителем",
	"Два пистолета", "Арбалет", "Гранатомёт"]
# Suggested fighting distances, not projectile limits. Keep prices and
# availability tied to the same authority as the purchase button.
const TACTICS := {
	"PULSE": ["10–35 м", "Выйдите после", "третьей пули"],
	"SCATTER": ["до 5 м", "Держитесь", "дальше 15 м"],
	"VIPER": ["до 10 м", "Отойдите", "метров на 25"],
	"PIKE": ["от 25 м", "Сближайтесь", "через дым"],
	"DART": ["до 9 м", "Берите щит", "и наступайте"],
	"RIVET": ["10–26 м", "Обойдите", "с фланга"],
	"BLADE": ["до 1,6 м", "Отступайте", "лицом к врагу"],
	"JUDGE": ["до 18 м", "Атакуйте", "после промаха"],
	"TRIDENT": ["10–25 м", "Стреляйте", "между сериями"],
	"DOUBLE": ["до 3 м", "Бейте после", "двух выстрелов"],
	"FANG": ["15–35 м", "Сократите", "дистанцию"],
	"WHISPER": ["до 18 м", "Отойдите", "за 18 метров"],
	"TWIN": ["до 8 м", "Ведите бой", "издалека"],
	"BOLT": ["10–22 м", "Сместитесь", "в сторону"],
	"HAMMER": ["8–18 м", "Отойдите на 3 м", "от снаряда"]
}
const PROFILES := [
	preload("res://art/ui/weapons/pulse.png"), preload("res://art/ui/weapons/scatter.png"),
	preload("res://art/ui/weapons/viper.png"), preload("res://art/ui/weapons/pike.png"),
	preload("res://art/ui/weapons/dart.png"), preload("res://art/ui/weapons/rivet.png")
] + Extra.ICONS
const GAP := 4
const PER_PAGE := 6
const SHIELDS := [Ballistics.LIGHT_SHIELD, Ballistics.HEAVY_SHIELD]
const NONE := -1
const POINTER_MOUSE := -2
const PREV := -3
const NEXT := -4
const CONFIRM := -5
const CANCEL := -6
const WEAPONS := -7
const DEVICES := -8
const DETAILS := -9
const CLOSE := 0
const PANEL_CONTROLS := [CLOSE, PREV, NEXT, CONFIRM, CANCEL, WEAPONS, DEVICES, DETAILS]
# Network ids for devices 16/17 are also valid shield purchases. Keep the
# button, focus and confirmation ids distinct even as the inventory changes.
const DEVICE_BASE := 100

var current_weapon := Ballistics.PISTOL:
	set(value):
		if current_weapon != value:
			current_weapon = value
			_inventory_changed()
var credits := 0:
	set(value):
		if credits != value:
			credits = value
			_inventory_changed()
var owned_mask := Ballistics.STARTER_MASK:
	set(value):
		if owned_mask != value:
			owned_mask = value
			_inventory_changed()
var allowed_mask := -1:
	set(value):
		if allowed_mask != value:
			allowed_mask = value
			_inventory_changed()
var shields := true
var free_prices := false:
	set(value):
		if free_prices != value:
			free_prices = value
			_inventory_changed()
var devices: Array[int] = []:
	set(value):
		if devices == value:
			return
		var clean: Array[int] = []
		for kind in value:
			if GearIcons.NAMES.has(kind) and kind not in clean:
				clean.append(kind)
		if devices != clean:
			devices = clean
			_device_tab = _device_tab and not devices.is_empty()
			_inventory_changed()
			_reset_pointer()
var device := 0:
	set(value):
		if device != value:
			device = value
			_inventory_changed()
var single_primary := false:
	set(value):
		if single_primary != value:
			single_primary = value
			_inventory_changed()
var left_handed := false:
	set(value):
		if left_handed != value:
			left_handed = value
			_layout()
var armor := 0:
	set(value):
		if armor != value:
			armor = value
			queue_redraw()
var free_roam := false:
	set(value):
		if free_roam != value:
			free_roam = value
			_inventory_changed()

var _mobile := false
var _pointer := NONE
var _pressed := NONE
var _focus := NONE
var _previous_gun := NONE
var _origin := Vector2.ZERO
var _scale := 1.0
var _stride := 76
var _page := 0
var _device_tab := false
var _numbers := false
var _pending := NONE
var _replaced := NONE
var card := Rect2()
var back := Rect2()

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_mobile = OS.has_feature("android") or "--touch" in OS.get_cmdline_user_args()
	visibility_changed.connect(_visibility)
	resized.connect(_layout)
	_layout()

func _visibility() -> void:
	cancel_replacement()
	_device_tab = false
	_page = (current_weapon - 1) / PER_PAGE if Ballistics.valid_weapon(current_weapon) else 0
	_layout()

func _inventory_changed() -> void:
	# Any new quote needs its own press. A server snapshot can arrive between
	# a finger touching the confirmation and its release.
	if not cancel_replacement() and _pointer != NONE:
		_reset_pointer()
	queue_redraw()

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
	_stride = clampi(floori((safe.size.x / _scale - 24) / PER_PAGE), 76, 90)
	var width := _stride * PER_PAGE + 8
	card = Rect2(-width * 0.5, -126, width, 252)
	var close_height := minf(40.0, 32.0 / _scale)
	back = Rect2(card.position.x + 6 if left_handed else card.end.x - 44, -106 - close_height * 0.5, 38, close_height)
	_reset_pointer()

func _reset_pointer() -> void:
	_pointer = NONE
	_pressed = NONE
	_focus = NONE
	_previous_gun = NONE
	queue_redraw()

func pages() -> int:
	return ceili(float(Ballistics.WEAPON_COUNT) / PER_PAGE)

func _first() -> int:
	return _page * PER_PAGE + 1

func _count() -> int:
	return mini(PER_PAGE, Ballistics.WEAPON_COUNT + 1 - _first())

func _gun_stride() -> float:
	return minf(_stride * PER_PAGE / float(_count()), 148.0)

func _edge() -> float:
	return card.position.x + 14 + (42 if left_handed else 0)

func control(id: int) -> Rect2:
	if _pending != NONE:
		if id in [CONFIRM, CANCEL]:
			return Rect2(6 if (id == CONFIRM) != left_handed else -160, 54, 154, 38)
	elif id == CLOSE:
		return back
	elif id == DETAILS and not _device_tab:
		return Rect2(-38, 58, 76, 40)
	elif id in [WEAPONS, DEVICES] and not devices.is_empty():
		return Rect2(_edge() + (0 if id == WEAPONS else 70), -106 - back.size.y / 2, 66 if id == WEAPONS else 100, back.size.y)
	elif id in [PREV, NEXT] and not _device_tab and pages() > 1:
		var start := 80 if devices.is_empty() else 178
		return Rect2(_edge() + start + (0 if id == PREV else 77), -106 - back.size.y / 2, 38, back.size.y)
	return Rect2()

func device_button(kind: int) -> Rect2:
	if not _device_tab or _pending != NONE or kind not in devices:
		return Rect2()
	var index := devices.find(kind)
	var columns := mini(devices.size(), 2)
	var width := _stride * PER_PAGE / columns
	var height := 186.0 / ceili(float(devices.size()) / columns)
	return Rect2(card.position.x + 6 + (index % columns) * width, -84 + (index / columns) * height, width - GAP, height - GAP)

func weapon_button(which: int) -> Rect2:
	if _device_tab:
		return Rect2()
	if Ballistics.valid_weapon(which):
		if which < _first() or which >= _first() + _count():
			return Rect2()
		var span := _gun_stride()
		var x := (which - _first() - _count() * 0.5) * span + GAP * 0.5
		return Rect2(x, -84, span - GAP, 138)
	if which in SHIELDS:
		var width := card.size.x * .5 - 6 - 38 - GAP
		return Rect2(card.position.x + 6 if which == Ballistics.LIGHT_SHIELD else 38 + GAP, 58, width, 40)
	return Rect2()

func _target(pos: Vector2) -> int:
	var local := (pos - _origin) / _scale
	for id: int in PANEL_CONTROLS:
		if control(id).has_point(local):
			return id
	if _pending != NONE:
		return NONE
	if _device_tab:
		for kind in devices:
			if device_button(kind).has_point(local):
				return DEVICE_BASE + kind
		return NONE
	for which in range(_first(), _first() + _count()):
		if weapon_button(which).has_point(local):
			return which
	for which: int in SHIELDS:
		if weapon_button(which).has_point(local):
			return which
	return NONE

func _owned(which: int) -> bool:
	return Ballistics.valid_weapon(which) and (free_roam or bool(owned_mask & (1 << (which - 1))))

func _available(which: int) -> bool:
	if _device_tab:
		var kind := which - DEVICE_BASE
		return kind in devices and kind != device and (free_roam or free_prices or credits >= Catalog.price(kind))
	if not Ballistics.valid_item(which):
		return false
	if Ballistics.valid_weapon(which):
		if _owned(which):
			return true
		if not (allowed_mask & (1 << (which - 1))):
			return false
	elif not shields or which not in SHIELDS or Ballistics.shield_capacity(which) <= armor:
		return false
	return free_roam or free_prices or credits >= Ballistics.price(which)

func _replacement(which: int) -> int:
	if _device_tab:
		if free_roam or free_prices or not GearIcons.NAMES.has(device) or Catalog.price(which - DEVICE_BASE) == 0:
			return NONE
		return DEVICE_BASE + device
	if free_roam or not single_primary or not Ballistics.valid_weapon(which) or _owned(which):
		return NONE
	var slot := Ballistics.slot(which)
	if slot == 2:
		return NONE
	for weapon in range(1, Ballistics.WEAPON_COUNT + 1):
		if _owned(weapon) and Ballistics.slot(weapon) == slot:
			return weapon
	return NONE

func cancel_replacement() -> bool:
	if _pending == NONE:
		return false
	_pending = NONE
	_replaced = NONE
	_reset_pointer()
	return true

func focus_weapon(which: int) -> void:
	if Ballistics.valid_weapon(which) and _pending == NONE:
		_device_tab = false
		_reset_pointer()
		_page = (which - 1) / PER_PAGE
		_focus = which

func _page_by(step: int) -> void:
	if pages() > 1 and _pending == NONE and not _device_tab:
		_page = posmod(_page + step, pages())
		_reset_pointer()
		_focus = _first()

func _commit(which: int) -> void:
	if _device_tab:
		device_selected.emit(which - DEVICE_BASE)
	else:
		selected.emit(which)

func _select(which: int) -> void:
	if _pending != NONE:
		if which == CANCEL:
			cancel_replacement()
		elif which == CONFIRM:
			var item := _pending
			var valid := _available(item) and _replacement(item) == _replaced
			cancel_replacement()
			if valid:
				_commit(item)
	elif which == CLOSE:
		canceled.emit()
	elif which in [WEAPONS, DEVICES] and not devices.is_empty():
		_device_tab = which == DEVICES
		_reset_pointer()
	elif which in [PREV, NEXT]:
		_page_by(1 if which == NEXT else -1)
	elif which == DETAILS and not _device_tab:
		_numbers = not _numbers
		queue_redraw()
	elif _available(which):
		var old := _replacement(which)
		if old == NONE:
			_commit(which)
		else:
			_replaced = old
			_pending = which
			_reset_pointer()
			_focus = CONFIRM

func _point(id: int, pos: Vector2, down: bool) -> void:
	if down:
		if _pointer != NONE:
			return
		_pointer = id
		var target := _target(pos)
		_focus = target
		_pressed = target if target in PANEL_CONTROLS or _available(target) else NONE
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
	elif event is InputEventMouseButton and not _mobile and event.pressed and _pointer == NONE:
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			_page_by(1 if event.button_index == MOUSE_BUTTON_WHEEL_DOWN else -1)
	elif event is InputEventKey and event.pressed and not event.echo:
		var code: int = event.physical_keycode if event.physical_keycode else event.keycode
		if code in [KEY_ESCAPE, KEY_B]:
			_reset_pointer()
			if not cancel_replacement():
				canceled.emit()
		elif _pointer != NONE:
			return
		elif _pending != NONE:
			if code in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]:
				_select(_focus)
			elif code in [KEY_LEFT, KEY_RIGHT, KEY_TAB]:
				if code == KEY_TAB:
					_focus = CANCEL if _focus == CONFIRM else CONFIRM
				else:
					_focus = CONFIRM if (code == KEY_RIGHT) != left_handed else CANCEL
				queue_redraw()
		elif code == KEY_TAB and not devices.is_empty():
			_select(WEAPONS if _device_tab else DEVICES)
			_focus = DEVICE_BASE + devices.front() if _device_tab else _first()
		elif code == KEY_I and not _device_tab:
			_select(DETAILS)
		elif code in [KEY_BRACKETLEFT, KEY_PAGEUP, KEY_BRACKETRIGHT, KEY_PAGEDOWN]:
			_page_by(-1 if code in [KEY_BRACKETLEFT, KEY_PAGEUP] else 1)
		elif code >= KEY_1 and code <= KEY_9:
			_number(code - KEY_1 + 1)
		elif code >= KEY_KP_1 and code <= KEY_KP_9:
			_number(code - KEY_KP_1 + 1)
		elif not _device_tab and pages() > 1 and code in [KEY_L, KEY_H]:
			_select(Ballistics.LIGHT_SHIELD if code == KEY_L else Ballistics.HEAVY_SHIELD)
		elif code in [KEY_ENTER, KEY_KP_ENTER]:
			_select(_focus if _focus != NONE else current_weapon)
		elif code in [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN]:
			_navigate(code)

func _number(which: int) -> void:
	if _device_tab:
		if which <= devices.size():
			_select(DEVICE_BASE + devices[which - 1])
	elif Ballistics.valid_weapon(which):
		if not weapon_button(which).has_area():
			focus_weapon(which)
		_select(which)
	elif pages() == 1 and which in [7, 8]:
		_select(SHIELDS[which - 7])

func _navigate(code: int) -> void:
	if _device_tab:
		var index := devices.find(_focus - DEVICE_BASE)
		var offset := 2 if code in [KEY_UP, KEY_DOWN] and devices.size() > 2 else 1
		if code in [KEY_LEFT, KEY_UP]:
			offset = -offset
		index = posmod(index + offset, devices.size()) if index >= 0 else 0
		_focus = DEVICE_BASE + devices[index]
		queue_redraw()
		return
	var item := _focus if _focus > 0 else (current_weapon if weapon_button(current_weapon).has_area() else _first())
	var gun := Ballistics.valid_weapon(item)
	if code in [KEY_LEFT, KEY_RIGHT]:
		var step := 1 if code == KEY_RIGHT else -1
		var first := 1 if gun else Ballistics.LIGHT_SHIELD
		var count := Ballistics.WEAPON_COUNT if gun else SHIELDS.size()
		_focus = first + posmod(item - first + step, count)
		if gun:
			_page = (_focus - 1) / PER_PAGE
	elif gun:
		_previous_gun = item
		_focus = Ballistics.LIGHT_SHIELD if weapon_button(item).get_center().x <= 0 else Ballistics.HEAVY_SHIELD
	else:
		# Return to the column above the shield, preserving the previous gun
		# when the user moved down and back up without changing sides.
		var left := item == Ballistics.LIGHT_SHIELD
		var previous_left := weapon_button(_previous_gun).get_center().x <= 0
		var column := (weapon_button(item).get_center().x - weapon_button(_first()).position.x) / _gun_stride()
		var above := _first() + clampi(floori(column), 0, _count() - 1)
		_focus = _previous_gun if weapon_button(_previous_gun).has_area() and left == previous_left else above
	queue_redraw()

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("10131696"))
	draw_set_transform(_origin, 0, Vector2.ONE * _scale)
	draw_rect(card, Color("15191cfa"))
	var edge := card.end.x - 14
	if _pending != NONE:
		_confirmation()
		return
	_header()
	if _device_tab:
		for kind in devices:
			_device_item(kind)
		caption(0, 111, "Один предмет за раз. При замене старый пропадёт.", 11, LIGHT, MID)
		return
	for which in range(_first(), _first() + _count()):
		_item(which)
	if not _numbers:
		var line := weapon_button(_first()).position.y + 79
		var width := _gun_stride() * _count() * .5 - GAP * .5
		var strip := Rect2(-width, line - 6, 2 * width, 12)
		draw_rect(strip, Color("191d21"))
		caption(0, line, "Как противостоять", 9, LIGHT, MID, true)
		for side in [-1, 1]:
			draw_line(Vector2(49 * side, line), Vector2((width - 6) * side, line), DIVIDER)
	for which: int in SHIELDS:
		_item(which)
	_details_button()
	if free_roam:
		caption(0, 110, "Всё бесплатно.   Любое оружие можно испробовать сразу.", 11, LIGHT, MID)
	elif free_prices:
		caption(0, 110, "В тренировке доступное снаряжение и оружие бесплатны.", 11, LIGHT, MID)
	else:
		caption(-edge, 111, "Убийство  +%d      Помощь  +%d" % [Ballistics.KILL_REWARD, Ballistics.ASSIST_REWARD], 11, CHALK, LEFT, true)
		caption(edge, 111, "Возрождение  +%d     Баланс от %d" % [Ballistics.RESPAWN_REWARD, Ballistics.RESPAWN_MIN], 11, LIGHT, RIGHT)

func _details_button() -> void:
	var box := control(DETAILS)
	var center := box.get_center()
	draw_rect(box, PRESSED if _focus == DETAILS else PLATE)
	draw_rect(box.grow(-.5), ORANGE if _focus == DETAILS else DIVIDER, false, 1)
	if _mobile:
		for i in 3:
			var x := center.x - 6 + i * 5
			var height: int = [5, 9, 7][i]
			draw_rect(Rect2(x, center.y - 3 - height, 3, height), BLUE)
	else:
		keycap(center.x, center.y - 8, "I", BLUE)
	caption(center.x, center.y + 8, "Тактика" if _numbers else "Параметры", 11, CHALK, MID, true)

func _header() -> void:
	var left := _edge()
	var right := card.end.x - 14 if left_handed else back.position.x - 12
	var balance := "Свободная игра" if free_roam else "Тренировка" if free_prices else "%d очк." % credits
	if devices.is_empty():
		caption(left, -106, "Магазин", 18 if pages() > 1 else 21, CHALK, LEFT, true)
	else:
		for id: int in [WEAPONS, DEVICES]:
			var box := control(id)
			var active := _device_tab == (id == DEVICES)
			draw_rect(box, PRESSED if _focus == id else PLATE)
			if active:
				draw_rect(Rect2(box.position.x, box.end.y - 2, box.size.x, 2), ORANGE)
			var key := not _mobile and not active
			var title := "Оружие" if id == WEAPONS else "Снаряжение"
			caption(box.get_center().x - (11 if key else 0), -106, title, 12 if key else 13, ORANGE if active else CHALK, MID, true)
			if key:
				keycap(box.end.x - 13, -106, "Tab", LIGHT)
	if _device_tab:
		var title: String = GearIcons.NAMES.get(device, "Слот свободен")
		if GearIcons.NAMES.has(device):
			GearIcons.icon(self, device, Vector2(left + 189, -105), LIGHT, 0.9)
		caption(left + 205 if GearIcons.NAMES.has(device) else left + 182, -106, title, 12, LIGHT)
	elif pages() > 1:
		for id: int in [PREV, NEXT]:
			var box := control(id)
			draw_rect(box, PRESSED if _focus == id else PLATE)
			var arm := -3 if id == NEXT else 3
			var center := box.get_center()
			if not _mobile:
				keycap(center.x - 7, center.y, "[" if id == PREV else "]", LIGHT)
				center.x += 8
			stroke(center, [Vector2(arm, -5), Vector2(-arm, 0), Vector2(arm, 5)], CHALK, 1.8)
		caption(control(PREV).end.x + 19, -106, "%d/%d" % [_page + 1, pages()], 12, LIGHT, MID, true)
		if devices.is_empty():
			shield_shape(Vector2(left + 216, -105), 7, BLUE)
			caption(left + 228, -105, "%d / %d" % [armor, Ballistics.MAX_SHIELD], 12, BLUE, LEFT, true)
	else:
		shield_shape(Vector2(left + 160, -104), 7, BLUE)
		caption(left + 172, -105, "Щит  %d / %d" % [armor, Ballistics.MAX_SHIELD], 12, BLUE, LEFT, true)
	var px := 15 if pages() > 1 else 17
	while not devices.is_empty() and px > 10 and measure(balance, px, true) > right - left - 300:
		px -= 1
	caption(right, -106, balance, px, ORANGE, RIGHT, true)
	if _focus == CLOSE:
		draw_rect(back, PRESSED)
	for sign_x: int in [-1, 1]:
		var arm := Vector2(sign_x * 5, 5)
		draw_line(back.get_center() - arm, back.get_center() + arm, CHALK, 1.8, true)

func _confirmation() -> void:
	caption(0, -89, "Заменить снаряжение?" if _device_tab else "Заменить оружие?", 21, CHALK, MID, true)
	for id: int in [_replaced, _pending]:
		var x := -85 if id == _replaced else 85
		var ink := LIGHT if id == _replaced else CHALK
		if _device_tab:
			GearIcons.icon(self, id - DEVICE_BASE, Vector2(x, -45), ink, 2.2)
			caption(x, -7, GearIcons.NAMES[id - DEVICE_BASE], 16, ink, MID, true)
		else:
			_profile(id, Vector2(x, -45), Vector2(127, 46))
			caption(x, -7, Ballistics.weapon_name(id), 16, ink, MID, true)
	draw_line(Vector2(-11, -42), Vector2(10, -42), ORANGE, 2, true)
	stroke(Vector2(10, -42), [Vector2(-6, -6), Vector2.ZERO, Vector2(-6, 6)], ORANGE, 2)
	var cost := Catalog.price(_pending - DEVICE_BASE) if _device_tab else (0 if free_prices else Ballistics.price(_pending))
	caption(-85, 26, "Цена  %d очк." % cost, 14, LIGHT, MID)
	caption(85, 26, "Останется  %d очк." % (credits - cost), 14, ORANGE, MID, true)
	panel_button(control(CONFIRM), "Заменить", true, _focus == CONFIRM)
	panel_button(control(CANCEL), "Отмена", false, _focus == CANCEL)

func _profile(which: int, center: Vector2, maximum: Vector2) -> void:
	var texture: Texture2D = PROFILES[which - 1]
	var extent := texture.get_size()
	var span := extent * minf(maximum.x / extent.x, maximum.y / extent.y)
	draw_texture_rect(texture, Rect2(center - span * 0.5, span), false)

func _device_item(kind: int) -> void:
	var id := DEVICE_BASE + kind
	var box := device_button(kind)
	var x := box.position.x
	var y := box.position.y
	var center := box.get_center()
	var active := device == kind
	var available := _available(id)
	var name_text: String = GearIcons.NAMES[kind]
	var hint := Catalog.hint(kind)
	draw_rect(box, PRESSED if _focus == id else (Color("343330") if active else Color("24292e")))
	if _focus == id:
		draw_rect(box.grow(-0.5), ORANGE if available else LIGHT, false, 1)
	if not _mobile:
		keycap(x + 12, y + 10, str(devices.find(kind) + 1), LIGHT)
	var icon_color := ORANGE if active else CHALK
	var action: Rect2
	if devices.size() <= 2:
		GearIcons.icon(self, kind, Vector2(center.x, y + 48), icon_color, 2.9)
		caption(center.x, y + 93, name_text, 19, CHALK, MID, true)
		caption(center.x, y + 115, hint, 13, LIGHT, MID)
		action = Rect2(center.x - 82, box.end.y - 42, 164, 30)
	elif devices.size() <= 4:
		GearIcons.icon(self, kind, Vector2(x + 25, center.y), icon_color, 1.8)
		caption(x + 49, y + 16, name_text, 15, CHALK, LEFT, true)
		caption(x + 49, y + 35, hint, 11, LIGHT)
		action = Rect2(x + 49, box.end.y - 34, box.size.x - 60, 25)
	else:
		GearIcons.icon(self, kind, Vector2(x + 16, center.y + (0 if _mobile else 7)), icon_color, 1.25 if _mobile else 1.05)
		caption(x + 35, center.y - 9, name_text, 13, CHALK, LEFT, true)
		caption(x + 35, center.y + 10, hint, 11, LIGHT)
		action = Rect2(box.end.x - 78, center.y - 19, 74, 20)
	var mid := action.get_center()
	var cost := 0 if free_roam or free_prices else Catalog.price(kind)
	if active:
		caption(mid.x, mid.y, "Взято", 12, ORANGE, MID, true)
	elif available:
		var fill := ORANGE if cost else CHALK
		draw_rect(action, fill.lightened(0.18) if _pressed == id else fill)
		caption(mid.x, mid.y, "Купить  %d" % cost if cost else "Взять", 11 if action.size.x < 80 else 13, COAL, MID, true)
	else:
		caption(mid.x, mid.y - 5, "%d очк." % cost, 11, CHALK, MID, true)
		caption(mid.x, mid.y + 5, "Нужно ещё %d" % (cost - credits), 9, LIGHT, MID)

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
	var shortcut := ""
	if not _mobile:
		if gun and which <= 9:
			shortcut = str(which)
		elif not gun:
			shortcut = str(7 + SHIELDS.find(which)) if pages() == 1 else ("L" if which == Ballistics.LIGHT_SHIELD else "H")
		if not shortcut.is_empty():
			keycap(x + 10, y + 11, shortcut, LIGHT)
	if gun:
		var title_size := 14
		var inset := 0 if shortcut.is_empty() else 16
		var title := Ballistics.weapon_name(which)
		while title_size > 10 and measure(title, title_size, true) > box.size.x - inset - 6:
			title_size -= 1
		caption(center.x + inset * 0.5, y + 10, title, title_size, CHALK, MID, true)
		var role: String = TYPES[which - 1]
		if which == 3 and measure(role, 10) > box.size.x - 8:
			role = "ПП"
		caption(center.x, y + 23, role, 9 if measure(role, 10) > box.size.x - 8 else 10, LIGHT, MID)
		_profile(which, Vector2(center.x, y + 45), Vector2(box.size.x - 8, 31))
		if _numbers:
			_stats(which, box)
		else:
			_tactics(which, box)
		_action(which, Rect2(x + 4, y + 110, box.size.x - 8, 24), active, available)
	else:
		var heavy := which == Ballistics.HEAVY_SHIELD
		var compact := box.size.x < 218
		var point := Vector2(x + (23 if _mobile else 29) if compact else x + 31, center.y)
		var label_x := x + (41 if compact else 49)
		var radius := 10 if compact and not _mobile else 14
		shield_shape(point, radius, BLUE)
		shield_shape(point, radius - 2.4, COAL)
		for j in (2 if heavy else 1):
			var wing := radius * .43
			stroke(point + Vector2(0, j * 4 - (2 if heavy else 0)), [Vector2(-wing,-2), Vector2(0,1.5), Vector2(wing,-2)], BLUE, 2)
		caption(label_x, y + 12, "Тяжёлый щит" if heavy else "Лёгкий щит", 11 if compact else 13, CHALK, LEFT, true)
		if armor > 0 and not active and not devices.is_empty():
			caption(label_x, y + 28, "Щит  %d" % armor, 11, BLUE)
			draw_line(Vector2(label_x + 36, y + 28), Vector2(label_x + 44, y + 28), BLUE, 1, true)
			stroke(Vector2(label_x + 44, y + 28), [Vector2(-3, -3), Vector2.ZERO, Vector2(-3, 3)], BLUE, 1)
			caption(label_x + 49, y + 28, str(Ballistics.shield_capacity(which)), 11, BLUE)
		else:
			caption(label_x, y + 28, "Защита   %d" % Ballistics.shield_capacity(which), 11, BLUE)
		var width := 65 if compact else 80
		_action(which, Rect2(box.end.x - width - 6, y + 8, width, 24), active, available)

func _tactics(which: int, box: Rect2) -> void:
	var lines: Array = TACTICS[Ballistics.weapon_name(which)]
	var x := box.get_center().x
	var top := box.position.y
	caption(x, top + 66, lines[0], 12, BLUE, MID, true)
	for i in 2:
		var text: String = lines[i + 1]
		caption(x, top + 90 + 11 * i, text, 10 if measure(text, 10) <= box.size.x - 6 else 9, CHALK, MID)

func _action(which: int, rect: Rect2, active: bool, available: bool) -> void:
	var cost := 0 if free_prices else Ballistics.price(which)
	var mid := rect.get_center()
	var free := free_roam or _owned(which) or cost == 0
	var quote := Ballistics.valid_weapon(which) and not free_roam and not free_prices
	if active:
		var line := mid.y - 5 if quote else mid.y
		stroke(Vector2(mid.x - 19, line), [Vector2(-3,0), Vector2(-1,2.4), Vector2(4,-3.3)], ORANGE, 1.8)
		caption(mid.x + 5, line, "Взято", 11 if quote else 12, ORANGE, MID, true)
		if quote:
			caption(mid.x, mid.y + 6, "Бесплатно" if not cost else "Цена %d" % cost, 9, LIGHT, MID)
	elif available:
		var fill := CHALK if free else ORANGE
		draw_rect(rect, fill.lightened(0.18) if _pressed == which else fill)
		var old := _replacement(which)
		if old != NONE:
			var label := "Вместо " + Ballistics.weapon_name(old)
			caption(mid.x, mid.y - 5, label, 8 if measure(label, 9, true) > rect.size.x - 4 else 9, COAL, MID, true)
			caption(mid.x, mid.y + 6, "%d очк." % cost, 10, COAL, MID, true)
		elif quote and free:
			caption(mid.x, mid.y - 5, "Взять", 11, COAL, MID, true)
			caption(mid.x, mid.y + 6, "Уже куплено" if cost else "Бесплатно", 9, COAL, MID)
		else:
			var text := "Взять" if free else "Купить  %d" % cost
			caption(mid.x, mid.y - 0.3, text, 11 if rect.size.x < 71 else 12, COAL, MID, true)
	elif (Ballistics.valid_weapon(which) and not (allowed_mask & (1 << (which - 1)))) or (which in SHIELDS and not shields):
		var special := which == Ballistics.HAMMER
		caption(mid.x, mid.y, "Спецрежим" if special else "Недоступно", 11, LIGHT, MID)
	elif not Ballistics.valid_weapon(which) and armor > Ballistics.shield_capacity(which):
		caption(mid.x, mid.y, "Ваш крепче", 11, LIGHT, MID)
	else:
		caption(mid.x, mid.y - 5, "%d очк." % cost, 11, CHALK, MID, true)
		caption(mid.x, mid.y + 6, "Нужно ещё %d" % (cost - credits), 9, LIGHT, MID)

func _stats(which: int, box: Rect2) -> void:
	var damage := str(Ballistics.base_damage(which))
	if Ballistics.slot(which) == 2:
		var pause := ("%.2f с" % (float(Ballistics.cooldown_ticks(which)) / Wire.HZ)).replace(".", ",")
		var reach := ("%.1f м" % Ballistics.REACH[which - 1]).replace(".", ",")
		_stat_rows(box, ["Урон", "Замах", "Дист." if box.size.x < 80 else "Дальность"], [damage, pause, reach])
		caption(box.get_center().x, box.position.y + 100, "Без патронов", 9, LIGHT, MID)
		return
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
		labels[1] = "Темп" if box.size.x < 80 else "Темп/мин"
	if which == Ballistics.TRIDENT:
		labels[1] = "Отсечка"
		values[1] = "3 × 0,07 с" if box.size.x >= 90 else "3 пули"
	elif which == Ballistics.TWIN:
		values[2] = "2 × %d" % (Ballistics.capacity(which) / 2)
	elif which == Ballistics.BOLT:
		labels[1] = "Полёт"
		values[1] = "%d м/с" % Catalog.Gear.BOLT_SPEED
	elif which == Ballistics.HAMMER:
		labels[1] = "Радиус"
		values[0] = "до %d" % Catalog.Gear.HAMMER_DAMAGE
		values[1] = "%d м" % Catalog.Gear.HAMMER_RADIUS
	_stat_rows(box, labels, values)

func _stat_rows(box: Rect2, labels: Array, values: Array) -> void:
	for i in values.size():
		var y := box.position.y + 67 + i * 11
		caption(box.position.x + 5, y, labels[i], 9, LIGHT)
		caption(box.end.x - 5, y, values[i], 10, CHALK, RIGHT, true)
