extends "res://logic/arena_canvas.gd"
## Match inventory is authoritative. A selection is an intent, never a local
## purchase. All hit rectangles use the same centered coordinates as the art.
signal selected(id: int)
signal canceled
const Ballistics = preload("res://logic/ballistics.gd")
const Wire = preload("res://logic/net_wire.gd")
const CARD := Rect2(-234, -126, 468, 252)
const BACK := Rect2(190, -120, 38, 32)
const TYPES := ["Автомат", "Дробовик", "Пистолет-пулемёт", "Снайперская", "Пистолет"]
const PROFILES := [
	preload("res://art/ui/weapons/pulse.png"), preload("res://art/ui/weapons/scatter.png"),
	preload("res://art/ui/weapons/viper.png"), preload("res://art/ui/weapons/pike.png"),
	preload("res://art/ui/weapons/dart.png")
]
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
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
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
	draw_rect(Rect2(Vector2.ZERO, size), Color("10131696"))
	draw_set_transform((size * 0.5).round())
	draw_rect(CARD, Color("15191cfa"))
	caption(-220, -106, "Магазин", 21, CHALK, LEFT, true)
	shield_shape(Vector2(-48, -104), 7, BLUE)
	caption(-36, -105, "Щит  %d / %d" % [armor, Ballistics.MAX_SHIELD], 12, BLUE, LEFT, true)
	var balance := "Свободная игра" if free_roam else "%d очк." % credits
	caption(177, -106, balance, 17, ORANGE, RIGHT, true)
	if _focus == CLOSE:
		draw_rect(BACK, PRESSED)
	for sign_x: int in [-1, 1]:
		var arm := Vector2(sign_x * 5, 5)
		draw_line(BACK.get_center() - arm, BACK.get_center() + arm, CHALK, 1.8, true)
	for which in range(1, Ballistics.ITEM_COUNT + 1):
		_item(which)
	if free_roam:
		caption(0, 110, "Всё бесплатно.   Любое оружие можно испробовать сразу.", 11, LIGHT, MID)
	else:
		caption(-220, 110, "1 очко за единицу урона, ещё %d за убийство" % Ballistics.KILL_REWARD, 10, LIGHT)
		caption(220, 110, "После смерти останутся очки и пистолет", 10, CHALK, RIGHT)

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
		caption(center.x + (0 if _mobile else 4), y + 10, Ballistics.weapon_name(which), 14, CHALK, MID, true)
		caption(center.x, y + 23, TYPES[which - 1], 10, LIGHT, MID)
		var texture: Texture2D = PROFILES[which - 1]
		var extent := texture.get_size()
		var span := extent * minf(80 / extent.x, 33 / extent.y)
		draw_texture_rect(texture, Rect2(Vector2(center.x, y + 46) - span * 0.5, span), false)
		_stats(which, x + 7, y + 69)
		_action(which, Rect2(x + 4, y + 100, 80, 24), active, available)
	else:
		var heavy := which == Ballistics.HEAVY_SHIELD
		var point := Vector2(x + 29, center.y)
		shield_shape(point, 14, BLUE)
		shield_shape(point, 11.6, COAL)
		for j in (2 if heavy else 1):
			stroke(point + Vector2(0, j * 5 - (2 if heavy else 0)), [Vector2(-6,-2), Vector2(0,1.5), Vector2(6,-2)], BLUE, 2.2)
		caption(x + 49, y + 16, "Тяжёлый щит" if heavy else "Лёгкий щит", 13, CHALK, LEFT, true)
		caption(x + 49, y + 32, "Защита   %d" % Ballistics.shield_capacity(which), 11, BLUE)
		_action(which, Rect2(x + 142, y + 12, 80, 24), active, available)

func _action(which: int, rect: Rect2, active: bool, available: bool) -> void:
	var cost := Ballistics.price(which)
	var mid := rect.get_center()
	var free := free_roam or _owned(which)
	if active:
		stroke(mid - Vector2(24, 0), [Vector2(-3,0), Vector2(-1,2.4), Vector2(4,-3.3)], ORANGE, 1.8)
		caption(mid.x + 5, mid.y, "Взято", 12, ORANGE, MID, true)
	elif available:
		var back := CHALK if free else ORANGE
		draw_rect(rect, back.lightened(0.18) if _pressed == which else back)
		caption(mid.x, mid.y - 0.3, "Взять" if free else "Купить   %d" % cost, 12, COAL, MID, true)
	elif not Ballistics.valid_weapon(which) and armor > Ballistics.shield_capacity(which):
		caption(mid.x, mid.y, "Ваш крепче", 11, LIGHT, MID)
	else:
		caption(mid.x, mid.y - 5, "%d очк." % cost, 11, CHALK, MID, true)
		caption(mid.x, mid.y + 6, "Нужно ещё %d" % (cost - credits), 9, LIGHT, MID)

func _stats(which: int, x: float, y: float) -> void:
	var damage := str(Ballistics.base_damage(which))
	var pellets := Ballistics.projectile_count(which)
	if pellets > 1:
		damage += " × %d" % pellets
	var rate := str(roundi(60.0 * Wire.HZ / Ballistics.cooldown_ticks(which)))
	var reload_time := ("%.1f с" % (float(Ballistics.reload_duration(which)) / Wire.HZ)).replace(".", ",")
	var values := [damage, rate, reload_time]
	for i in values.size():
		caption(x, y + i * 11, ["Урон", "Выстр./мин", "Перезарядка"][i], 9, LIGHT)
		caption(x + 74, y + i * 11, values[i], 10, CHALK, RIGHT, true)
