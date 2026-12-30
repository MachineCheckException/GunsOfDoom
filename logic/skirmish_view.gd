extends "res://logic/arena_canvas.gd"
## A map review, never a camera in the active game. All drawing is clipped to
## the map viewport, including long ranged shots outside this encounter.
const Front = preload("res://logic/front_menu.gd")
const Wire = preload("res://logic/net_wire.gd")
const Zones = preload("res://logic/hit_zones.gd")
const Rules = preload("res://logic/party_rules.gd")
const MAP := Rect2(12, 42, 211, 158)
const BAR := Rect2(240, 166, 207, 32)
const BUTTONS := {
	"back": Rect2(12, 208, 95, 35), "restart": Rect2(114, 208, 110, 35),
	"speed": Rect2(231, 208, 76, 35), "play": Rect2(314, 208, 138, 35)
}
var _buttons := Front.Buttons.new()
var _plan := Control.new()
var _crop := Rect2()
var _clip := {}
var _arena := ""
var _tick := 0.0
var _speed := 1.0
var _pointer := Front.Buttons.NONE
var _age := 0.0

func _ready() -> void:
	hide()
	set_process(false)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	size = get_parent().size
	_plan.position = MAP.position
	_plan.size = MAP.size
	_plan.clip_contents = true
	_plan.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_plan)
	_plan.draw.connect(_map)

func open(clip: Dictionary, arena: String) -> void:
	if clip.is_empty():
		return
	_clip = clip
	_arena = arena
	_speed = 1.0
	_tick = clip.start
	_age = 0.0
	_fit_map()
	_buttons.reset()
	show()
	set_process(true)
	_refresh()

func close() -> bool:
	if not visible:
		return false
	hide()
	set_process(false)
	_pointer = Front.Buttons.NONE
	_buttons.reset()
	_clip = {}
	return true

func _refresh() -> void:
	_plan.queue_redraw()
	queue_redraw()

func _process(delta: float) -> void:
	_age += delta
	if _age < 1.0 / 30.0:
		return
	_tick = minf(_clip.end, _tick + _age * _speed * Wire.HZ)
	_age = 0.0
	if _tick >= _clip.end:
		set_process(false)
	_refresh()

func button(key: String) -> Rect2:
	return get_global_transform() * (BAR if key == "bar" else BUTTONS[key])

func _target(pos: Vector2) -> int:
	for i in BUTTONS.size():
		if button(BUTTONS.keys()[i]).has_point(pos):
			return i
	return Front.Buttons.NONE

func _choose(key: String) -> void:
	match key:
		"back":
			close()
			return
		"restart":
			_tick = _clip.start
			set_process(true)
		"speed":
			_speed = 0.5 if _speed == 1.0 else 1.0
		"play":
			if _tick >= _clip.end:
				_tick = _clip.start
			set_process(not is_processing())
	_age = 0.0
	_refresh()

func _seek(position_x: float) -> void:
	set_process(false)
	var box := button("bar")
	var fraction := clampf((position_x - box.position.x) / box.size.x, 0.0, 1.0)
	_tick = lerpf(_clip.start, _clip.end, fraction)
	_refresh()

func handle(event: InputEvent) -> void:
	if event is InputEventKey:
		if not event.pressed or event.echo:
			return
		var code: int = event.physical_keycode if event.physical_keycode else event.keycode
		if code == KEY_ESCAPE:
			close()
			return
		if _pointer != Front.Buttons.NONE or _buttons._pointer != Front.Buttons.NONE:
			return
		match code:
			KEY_SPACE, KEY_P:
				_choose("play")
				return
			KEY_HOME:
				_choose("restart")
				return
			KEY_LEFT, KEY_RIGHT:
				set_process(false)
				_tick = clampf(_tick + Wire.HZ * (0.25 if code == KEY_RIGHT else -0.25), _clip.start, _clip.end)
				_refresh()
				return
			KEY_ENTER, KEY_KP_ENTER:
				if _buttons.focus < 0:
					_choose("play")
					return
			KEY_TAB, KEY_DOWN, KEY_UP: pass
			_: return
	elif event is InputEventScreenTouch or event is InputEventScreenDrag or event is InputEventMouse:
		if event is InputEventMouseButton and event.button_index != MOUSE_BUTTON_LEFT:
			return
		var pointer: int = Front.Buttons.MOUSE if event is InputEventMouse else event.index
		var drag := event is InputEventScreenDrag or event is InputEventMouseMotion
		if _pointer == Front.Buttons.NONE and _buttons._pointer == Front.Buttons.NONE and not drag \
				and event.pressed and not event.canceled and button("bar").has_point(event.position):
			_pointer = pointer
		if _pointer != Front.Buttons.NONE:
			if pointer == _pointer:
				if drag or not event.canceled:
					_seek(event.position.x)
				if not drag and (not event.pressed or event.canceled):
					_pointer = Front.Buttons.NONE
			return
	var choice := _buttons.handle(event, self, _target, BUTTONS.size())
	if choice >= 0:
		_choose(BUTTONS.keys()[choice])

func _fit_map() -> void:
	var first: Vector3 = _clip.tracks[0][0]
	var bounds := Rect2(Vector2(first.x, first.y), Vector2.ZERO)
	for path: PackedVector3Array in _clip.tracks:
		for point in path:
			bounds = bounds.expand(Vector2(point.x, point.y))
	var texture: Texture2D = _clip.map
	var aspect := (MAP.size.x / MAP.size.y) * texture.get_height() / texture.get_width()
	var height := clampf(maxf(bounds.size.y, bounds.size.x / aspect) * 1.25 + 0.04, 0.19, 1.0)
	var span := Vector2(minf(1.0, height * aspect), height)
	var start := (bounds.get_center() - span * 0.5).clamp(Vector2.ZERO, Vector2.ONE - span)
	_crop = Rect2(start, span)

func _uv(p: Vector2) -> Vector2:
	return (p - _crop.position) * MAP.size / _crop.size

func _color(index: int) -> Color:
	return BLUE if index == _clip.local else ORANGE

func _actor(index: int) -> void:
	var path: PackedVector3Array = _clip.tracks[index]
	var stamps: PackedInt64Array = _clip.ticks
	var i := 0
	var trace := PackedVector2Array()
	while i < stamps.size() and stamps[i] <= _tick:
		trace.append(_uv(Vector2(path[i].x, path[i].y)))
		i += 1
	var before := maxi(0, i - 1)
	var after := mini(path.size() - 1, i)
	var ratio := 0.0 if before == after else (_tick - stamps[before]) / (stamps[after] - stamps[before])
	var current := path[before].lerp(path[after], ratio)
	var facing := Vector2.from_angle(lerp_angle(path[before].z, path[after].z, ratio))
	var at := _uv(Vector2(current.x, current.y))
	trace.append(at)
	if trace.size() >= 2:
		_plan.draw_polyline(trace, Color(_color(index), 0.72), 2, true)
	_plan.draw_circle(at, 6, COAL, true, -1, true)
	if index == 1 and _tick >= _clip.end:
		for d: int in [-1, 1]:
			_plan.draw_line(at + Vector2(-3, d*3), at + Vector2(3, -d*3), _color(index), 2.0, true)
		return
	_plan.draw_circle(at, 4, _color(index), true, -1, true)
	_plan.draw_colored_polygon(PackedVector2Array([at + facing * 11,
			at + facing * 5 + facing.orthogonal() * 3, at + facing * 5 - facing.orthogonal() * 3]), _color(index))

func _map() -> void:
	if _clip.is_empty():
		return
	var texture: Texture2D = _clip.map
	var source := Rect2(_crop.position * texture.get_size(), _crop.size * texture.get_size())
	var target := Rect2(Vector2.ZERO, MAP.size)
	_plan.draw_rect(target, COAL)
	_plan.draw_texture_rect_region(texture, target, source, Color("c8cbd1"))
	for volley: Dictionary in _clip.shots:
		var age: float = _tick - volley.tick
		if age < 0 or age > 0.24 * Wire.HZ:
			continue
		var from := _uv(volley.from)
		for endpoint: Vector2 in volley.ends:
			_plan.draw_line(from, _uv(endpoint), _color(volley.side), 1.5, true)
	_actor(0)
	_actor(1)

func _draw() -> void:
	if _clip.is_empty():
		return
	draw_rect(Rect2(Vector2.ZERO, size), Color("15191cfc"))
	caption(14, 19, "Последняя схватка", 20, CHALK, LEFT, true)
	caption(450, 19, "%s    ·    %s" % [_arena, Rules.clock(int(_clip.time / Wire.HZ))], 13, LIGHT, RIGHT)
	draw_line(Vector2(12, 37), Vector2(452, 37), DIVIDER)
	for i in 2:
		var y := 55 + i * 27
		var text: String = _clip.names[i] + ("  (вы)" if i == _clip.local else "")
		var px := 15
		while px > 10 and measure(text, px, true) > 189:
			px -= 1
		draw_circle(Vector2(244, y), 4, _color(i), true, -1, true)
		caption(256, y, text, px, _color(i), LEFT, true)
	var zone := "в голову" if _clip.zone == Zones.HEAD else ("в ноги" if _clip.zone == Zones.LEGS else "в корпус")
	var weapon := Wire.Ballistics.weapon_name(_clip.weapon)
	caption(240, 109, "%s    ·    %s" % [weapon, zone], 13, CHALK, LEFT, true)
	caption(240, 130, "Схема по данным вашего устройства", 11, LIGHT)
	var seconds: float = (_clip.end - _tick) / Wire.HZ
	var hint := "Вы погибли" if _clip.local else "Вы устранили соперника"
	if seconds > 0.0:
		hint = ("До попадания    %.1f с" % seconds).replace(".", ",")
	caption(240, 157, hint, 13, CHALK, LEFT, true)
	var y := BAR.get_center().y
	var knob := lerpf(BAR.position.x, BAR.end.x, inverse_lerp(_clip.start, _clip.end, _tick))
	draw_line(Vector2(BAR.position.x, y), Vector2(BAR.end.x, y), PRESSED, 4)
	draw_line(Vector2(BAR.position.x, y), Vector2(knob, y), ORANGE, 4)
	draw_circle(Vector2(knob, y), 5, CHALK, true, -1, true)
	var labels := ["К итогам", "Сначала", "1×" if _speed == 1.0 else "0,5×", "Пауза" if is_processing() else "Смотреть"]
	for i in BUTTONS.size():
		var box: Rect2 = BUTTONS[BUTTONS.keys()[i]]
		panel_button(box, labels[i], i == 3, _buttons.held == i, 13)
		if _buttons.focus == i:
			draw_rect(box.grow(-1), COAL if i == 3 else ORANGE, false, 1)
