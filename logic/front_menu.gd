extends "res://logic/pixel_canvas.gd"
## The live Dust II camera remains visible to the right of this overlay.
signal chosen(action: String)
const LOGO := preload("res://art/ui/title.png")
const Wire = preload("res://logic/net_wire.gd")
const HOME := ["play", "settings", "exit"]
const MODES := ["teams", "bot", "roam", "campaign", "back"]
const TITLES := ["ИГРАТЬ", "НАСТРОЙКИ", "ВЫХОД"]
const MODE_TITLES := ["КОМАНДНЫЙ БОЙ", "БОЙ С БОТОМ", "СВОБОДНАЯ ИГРА", "КАМПАНИЯ", "НАЗАД"]
const SUBTITLES := ["%d НА %d   /   DUST II" % [Wire.TEAM_SIZE, Wire.TEAM_SIZE],
	"1 НА 1   /   DUST II", "DUST II   /   БЕЗ ВРАГОВ", "THE SPILLWAY"]
const HOME_RECTS := [Rect2(0, 122, 200, 41), Rect2(0, 169, 200, 34), Rect2(0, 208, 200, 34)]
const MODE_RECTS := [Rect2(0, 45, 228, 44), Rect2(0, 94, 228, 39),
	Rect2(0, 138, 228, 39), Rect2(0, 182, 228, 39), Rect2(0, 226, 228, 32)]
const STEEL := Color("233846")
const NAVY := Color("101e2bef")

# Both the front page and the team picker use this input state. A finger that
# has left its original button cannot arm it again by dragging back onto it.
class Buttons:
	const NONE := -1
	const BACK := -2
	const MOUSE := -3
	var focus := NONE
	var held := NONE
	var _pointer := NONE

	func reset(index := NONE) -> void:
		focus = index
		held = NONE
		_pointer = NONE

	func handle(event: InputEvent, view: Control, hit: Callable, count: int, shortcuts := []) -> int:
		if event is InputEventKey:
			if not event.pressed or event.echo:
				return NONE
			var code: int = event.physical_keycode if event.physical_keycode else event.keycode
			if code == KEY_ESCAPE:
				reset()
				view.queue_redraw()
				return BACK
			if _pointer != NONE:
				return NONE
			if code in shortcuts:
				return shortcuts.find(code)
			if code in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]:
				return focus
			if code in [KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT, KEY_TAB]:
				var prev: bool = code in [KEY_UP, KEY_LEFT] or (code == KEY_TAB and event.shift_pressed)
				if focus == NONE:
					focus = count - 1 if prev else 0
				else:
					focus = posmod(focus + (-1 if prev else 1), count)
				view.queue_redraw()
			elif code >= KEY_1 and code < KEY_1 + count:
				return code - KEY_1
			elif code >= KEY_KP_1 and code < KEY_KP_1 + count:
				return code - KEY_KP_1
			return NONE

		var id := MOUSE
		if event is InputEventScreenTouch or event is InputEventScreenDrag:
			id = event.index
		elif event is InputEventMouseButton:
			if event.button_index != MOUSE_BUTTON_LEFT:
				return NONE
		elif not event is InputEventMouseMotion:
			return NONE
		if _pointer != NONE and _pointer != id:
			return NONE
		var index: int = hit.call(event.position)
		if event is InputEventScreenDrag or event is InputEventMouseMotion:
			if _pointer == id and held != NONE and held != index:
				held = NONE
				focus = NONE
				view.queue_redraw()
			elif _pointer == NONE and id == MOUSE and index != focus:
				focus = index
				view.queue_redraw()
		elif event.canceled:
			if _pointer == id:
				reset()
				view.queue_redraw()
		elif event.pressed:
			if _pointer == NONE:
				_pointer = id
				held = index
				focus = index
				view.queue_redraw()
		elif _pointer == id:
			var choice := held if held == index else NONE
			reset(choice if id == MOUSE else NONE)
			view.queue_redraw()
			return choice
		return NONE

var modes := false
var _buttons := Buttons.new()
var _shade := GradientTexture2D.new()
var _version := "V" + str(ProjectSettings.get_setting("application/config/version"))

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_shade.width = 352
	_shade.height = 270
	_shade.fill_to = Vector2(1.0, 0.09)
	_shade.gradient = Gradient.new()
	_shade.gradient.offsets = PackedFloat32Array([0.0, 0.42, 0.7, 1.0])
	_shade.gradient.colors = PackedColorArray([
		Color("07121dfd"), Color("081622e6"), Color("0918298c"), Color("09182900")])
	resized.connect(_reset)
	visibility_changed.connect(_reset)
	_reset()

func begin(show_modes := false) -> void:
	modes = show_modes
	_reset()

func _reset() -> void:
	_buttons.reset(0)
	queue_redraw()

func _origin() -> Vector2:
	return Vector2(24 + (size.x - 480) * 0.12, (size.y - 270) * 0.5).round()

func button(action: String) -> Rect2:
	var index := (MODES if modes else HOME).find(action)
	if index < 0:
		return Rect2()
	var box: Rect2 = (MODE_RECTS if modes else HOME_RECTS)[index]
	return Rect2(_origin() + box.position, box.size)

func _target(pos: Vector2) -> int:
	var local := pos - _origin()
	var boxes := MODE_RECTS if modes else HOME_RECTS
	for i in boxes.size():
		if boxes[i].has_point(local):
			return i
	return Buttons.NONE

func handle(event: InputEvent) -> void:
	if not visible:
		return
	# Pointer away from the menu leaves the primary action highlighted.
	if event is InputEventKey and _buttons.focus == Buttons.NONE:
		_buttons.focus = 0
	var actions := MODES if modes else HOME
	var index := _buttons.handle(event, self, _target, actions.size())
	if index == Buttons.BACK:
		begin()
	elif index >= 0:
		match actions[index]:
			"play": begin(true)
			"back": begin()
			_: chosen.emit(actions[index])

func _draw() -> void:
	var at := _origin()
	draw_texture_rect(_shade, Rect2(0, 0, at.x + 332, size.y), false)
	draw_set_transform(at)
	if modes:
		_sunset(14, 23)
		label(38, 13, "РЕЖИМЫ", PAPER, 3)
		label(187, 24, _version, DARK)
		label(186, 23, _version, PAPER)
		for i in MODES.size():
			_row(i, MODE_RECTS[i], MODES[i], MODE_TITLES[i])
	else:
		draw_texture(LOGO, Vector2(0, 16))
		_sunset(176, 37)
		for i in HOME.size():
			_row(i, HOME_RECTS[i], HOME[i], TITLES[i])
		label(0, 252, _version, MUTED)
		bar(43, 255, 131, 1, Color("37505d"))
		for i in 3:
			slant(180 + 6*i, 182 + 6*i, 252, 178 + 6*i, 180 + 6*i, 258, GOLD)

# Sunset split by the horizon and the relay mast. The same mark accompanies
# the title and the condensed page heading.
func _sunset(x: int, y: int) -> void:
	for h in range(-13, 12):
		if h in [1, 5, 6, 10]:
			continue
		var w := floori(sqrt(182 - h*h))
		var c := GOLD.lerp(CORAL, (h + 13.0) / 24.0)
		bar(x-w, y+h, w*2+1, 1, c)
	bar(x-1, y-3, 3, 16, DARK)
	bar(x-2, y-6, 5, 5, DARK)
	bar(x, y-4, 1, 1, PAPER)
	for s in [-1, 1]:
		bar(x+s*5, y-6, 1, 5, DARK)
		for j in 2:
			bar(x+s*4, y-7+j*6, 1, 1, DARK)
		for j in 6:
			bar(x+s*(j+1)-1, y+j*2+2, 3, 2, DARK)
	bar(x-16, y+13, 33, 2, GOLD)

func _row(i: int, box: Rect2, action: String, title: String) -> void:
	var y := int(box.position.y)
	var w := int(box.size.x)
	var h := int(box.size.y)
	var focus := _buttons.focus
	var selected := (focus == i or (focus < 0 and i == 0))
	var fg := DARK if selected else PAPER
	var bg := GOLD if selected else NAVY
	if selected and _buttons.held == i:
		bg = PAPER
	var edge := Color("c87428") if selected else STEEL
	slant(0, w-1, y, 0, w-9, y+h-1, edge)
	slant(0, w-1, y, 0, w-9, y+h-3, bg)
	if selected:
		for k in 2:
			slant(w-12-k*7, w-9-k*7, y, w-20-k*7, w-17-k*7, y+h-3, Color(DARK, 0.18))
	else:
		bar(0, y, 2, h-2, STEEL)
	var mid := y + (h >> 1) - 1
	_icon(21, mid, action, DARK if selected else MUTED)
	if modes and i < SUBTITLES.size():
		label(41, mid-12, title, fg, 2)
		label(41, mid+6, SUBTITLES[i], DARK if selected else MUTED)
	elif action == "play":
		label(41, mid-10, title, fg, 3)
	else:
		label(41, mid-7, title, fg, 2)

func _icon(x: int, y: int, action: String, color: Color) -> void:
	match action:
		"play":
			for j in range(-8, 9):
				bar(x-5, y+j, 14 - absi(j)*3/2, 1, color)
		"settings":
			for j in 3:
				bar(x-8, y-7+j*6, 17, 2, color)
				bar(x+[-5, 2, -3][j], y-8+j*6, 4, 4, color)
		"exit":
			bar(x-8, y-8, 2, 16, color)
			bar(x-8, y-8, 10, 2, color)
			bar(x-8, y+6, 10, 2, color)
			bar(x-3, y-1, 12, 2, color)
			for j in 5:
				bar(x+7-j, y-1-j, 2, 2, color)
				bar(x+7-j, y+j, 2, 2, color)
		"teams":
			for s in [-1, 1]:
				bar(x+7*s-2, y-5, 4, 5, color)
				bar(x+8*s-2, y+2, 4, 4, color)
			bar(x-3, y-8, 6, 7, color)
			bar(x-3, y+1, 6, 2, color)
			bar(x-5, y+3, 10, 5, color)
		"bot":
			bar(x-1, y-8, 2, 4, color)
			draw_rect(Rect2(x-8, y-5, 16, 13), color, false, 2)
			for s in [-1, 1]:
				bar(x+3*s-1, y, 2, 3, color)
				bar(x+10*s-1, y-1, 2, 5, color)
		"roam":
			for j in 3:
				var dy := -2 if j == 1 else 0
				bar(x-8+j*6, y-6+dy, 4, 13, color)
		"campaign":
			for j in 3:
				var start := x-9+j*7
				slant(start, start+3, y-7, start-2, start+1, y+6, color)
			bar(x-9, y-8, 20, 2, color)
		"back":
			bar(x-7, y-1, 16, 2, color)
			for j in 7:
				bar(x-8+j, y-1-j, 3, 2, color)
				bar(x-8+j, y+j, 3, 2, color)
