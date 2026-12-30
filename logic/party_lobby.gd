extends "res://logic/arena_canvas.gd"
## The lobby only sends intents. Member IDs survive a seat change or a host
## leaving, so team, readiness and permissions always come from the snapshot.
signal action(what: String, args: Dictionary)
const Rules = preload("res://logic/party_rules.gd")
const Options = preload("res://logic/party_options.gd")
const Series = preload("res://logic/party_series.gd")
const Access = preload("res://logic/room_access.gd")
const Wire = preload("res://logic/net_wire.gd")
const Duel = preload("res://logic/duel_panel.gd")
const Menu = preload("res://logic/front_menu.gd")
const PANEL := Vector2(464, 252)
const FIELDS := ["mode", "size", "bots", "minutes", "limit", "cash"]
const SOLO_FIELDS := ["mode", "size", "minutes", "limit", "cash"]
const LABELS := {"mode": "Режим", "size": "Формат", "bots": "Боты", "minutes": "Время",
	"limit": "Лимит убийств", "cash": "Очки на старте"}
const KEYS := ["primary", "red", "yellow", "prev", "next", "mode", "size", "bots", "minutes", "limit", "cash", "presets", "leave", "options"]
const SERIES_KEYS := KEYS + ["series"]
const INTERNET_KEYS := SERIES_KEYS + ["copy", "requests"]
const GUESTS := ["guest0", "guest1", "guest2"]
const TEAM_HOST_KEYS := SERIES_KEYS + GUESTS
const ONLINE_HOST_KEYS := INTERNET_KEYS + GUESTS
const ANSWERS := ["allow0", "deny0", "allow1", "deny1", "allow2", "deny2"]
const REVIEW_KEYS := ["back", "approval"] + ANSWERS + ["prev", "next"]
const REQUEST_ROWS := 3
const CHOICES := ["choice0", "choice1", "choice2"]
const PICKER := CHOICES + ["prev", "next", "back"]
const TEAM_KEYS := ["red", "yellow"]
const SIDE := ["Красные", "Жёлтые"]
const LEFT_EDGE := 10
const RIGHT_EDGE := 454
const COLUMN := 218
var _buttons := Menu.Buttons.new()
var options := Options.new()
var series := Series.new()
var _touch := OS.has_feature("android") or "--touch" in OS.get_cmdline_user_args()
var _origin := Vector2.ZERO
var _scale := 1.0
var _state := {}
var _me := {}
var _others: Array[Dictionary] = []
var _counts := Vector2i.ZERO
var _page := 0
var _catalog := Rules.presets()
var _choosing := false
var _preset_page := 0
var _swipe_origin := Vector2.INF
var _notice := ""
var _positive := false
var _invite := ""
var _requests: Array[Dictionary] = []
var _reviewing := false
var _request_page := 0
var _lifetime := 0.0
var _drop_side := -1
var _dragging := false

func _ready() -> void:
	add_child(options)
	options.canceled.connect(_close_options)
	options.applied.connect(_apply_options)
	add_child(series)
	series.action.connect(action.emit)
	series.visibility_changed.connect(_series_changed)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	resized.connect(_layout)
	visibility_changed.connect(_layout)
	set_process(false)
	_layout()

func _layout() -> void:
	var safe := Rect2(Vector2.ZERO, size)
	if OS.has_feature("android"):
		var usable := Rect2(DisplayServer.get_display_safe_area())
		var screen := Vector2(DisplayServer.window_get_size())
		if usable.has_area() and screen.x > 0 and screen.y > 0:
			var ratio := size / screen
			var clipped := safe.intersection(Rect2(usable.position * ratio, usable.size * ratio))
			if clipped.size.x >= size.x * 0.75 and clipped.size.y >= size.y * 0.75:
				safe = clipped
	_scale = clampf(minf(safe.size.x / 480.0, safe.size.y / 270.0), 0.01, 1.0)
	_origin = (safe.get_center() - PANEL * _scale * 0.5).round()
	options.place(_origin, _scale)
	series.place(safe.get_center(), _scale)
	_buttons.reset()
	_drop_side = -1
	if not visible:
		_page = 0
		options.hide()
		series.close()
		_choosing = false
		_forget_requests()
		notice("")
	queue_redraw()

func update_state(state: Dictionary) -> void:
	# Leave tick and other server-only fields out of the redraw key. A
	# heartbeat must not cancel a finger holding a button or reset the page.
	var view := {}
	if state.get("phase", -1) == Rules.LOBBY and not Rules.player(state, state.get("you", 0)).is_empty():
		for key in ["rules", "players", "host", "you", "can_start", "hint"]:
			view[key] = state[key]
		view.approval = state.get("approval", false) == true
		view.series = state.get("series", {})
	if _state == view:
		return
	var reset_page: bool = view.is_empty() or _state.is_empty() or view.you != _state.you \
			or view.rules.mode != _state.rules.mode or view.host != _state.host
	var changed_player: bool = view.get("you") != _state.get("you")
	_state = view.duplicate(true)
	series.sync(_state)
	_me = Rules.player(_state, _state.get("you", 0))
	_others.clear()
	_counts = Vector2i.ZERO
	for row: Dictionary in _state.get("players", []):
		if row.id <= 0:
			continue
		_counts[Wire.side(row.slot)] += 1
		if row.id != _state.you:
			_others.append(row)
	_others.sort_custom(func(a, b): return a.slot < b.slot)
	_page = 0 if reset_page else mini(_page, _pages() - 1)
	if changed_player or _state.is_empty():
		options.hide()
	else:
		options.sync(_state.rules, _host(), _others.size() + 1)
	# A release must never turn a guest's ready press into a host's start.
	_drop_side = -1
	var focus := _buttons.focus
	if changed_player or not _host() or _invite.is_empty():
		if _reviewing:
			focus = Menu.Buttons.NONE
		_forget_requests()
	elif not _state.approval:
		_requests.clear()
		_request_page = 0
	if _choosing and (reset_page or not _host()):
		_choosing = false
		focus = Menu.Buttons.NONE
	var keys := _keys()
	_buttons.reset(focus if focus >= 0 and _enabled(keys[focus % keys.size()]) else Menu.Buttons.NONE)
	notice("")
	queue_redraw()

func set_invite(code: String) -> void:
	var value := Access.code(code)
	if _invite == value:
		return
	_invite = value
	_forget_requests()
	_buttons.reset()
	notice("")

func _forget_requests() -> void:
	_requests.clear()
	_request_page = 0
	_reviewing = false

func set_requests(requests: Array) -> void:
	if _invite.is_empty() or not _host():
		return
	var next: Array[Dictionary] = []
	var ids := {}
	for item in requests:
		if not item is Dictionary or not item.get("id") is int or not item.get("name") is String:
			continue
		var id: int = item.id
		if id < 1 or id > 65535 or ids.has(id):
			continue
		var nick := Rules.clean(item.name)
		if nick.is_empty():
			continue
		ids[id] = true
		next.append({"id": id, "name": nick})
	if next == _requests:
		return
	_requests = next
	_request_page = mini(_request_page, _request_pages() - 1)
	if _reviewing:
		# Never accept a different player if a row moved under a held finger.
		_buttons.reset()
	queue_redraw()

func _write_clipboard(text: String) -> bool:
	if not DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD):
		return false
	DisplayServer.clipboard_set(text)
	return true

func notice(message: String, positive := false) -> void:
	if series.visible and not message.is_empty():
		series.notice(message)
	_notice = message.strip_edges()
	_positive = positive
	_lifetime = 3.0
	set_process(not _notice.is_empty())
	queue_redraw()

func _process(delta: float) -> void:
	_lifetime -= delta
	if _lifetime <= 0:
		notice("")

func _host() -> bool:
	return not _state.is_empty() and _state.host == _state.you

func _teams() -> bool:
	return not _state.is_empty() and _state.rules.mode == Rules.TEAMS and not Rules.co_op(_state.rules)

func _can_move() -> bool:
	return "move" in Rules.OPTIONS and _host() and _teams()

func _per_page() -> int:
	# Keep the local player's row visible on every page.
	if _can_move():
		return GUESTS.size()
	return 5 if _teams() else 7

func _pages() -> int:
	return maxi(1, ceili(float(_others.size()) / _per_page()))

func _keys() -> Array:
	if _reviewing:
		return REVIEW_KEYS
	if _choosing:
		return PICKER
	if _can_move():
		return TEAM_HOST_KEYS if _invite.is_empty() else ONLINE_HOST_KEYS
	return SERIES_KEYS if _invite.is_empty() else INTERNET_KEYS

func _preset_pages() -> int:
	return ceili(float(_catalog.size()) / CHOICES.size())

func _choice(index: int) -> int:
	var at := _preset_page * CHOICES.size() + index
	return _catalog[at] if at < _catalog.size() else -1

func _picker_rect(key: String) -> Rect2:
	if key == "back":
		return Rect2(LEFT_EDGE, 209, 86, 34)
	if key in ["prev", "next"] and _preset_pages() > 1:
		return Rect2(350 if key == "prev" else 422, 4, 32, 32)
	var row := CHOICES.find(key)
	if row >= 0 and _choice(row) >= 0:
		var count := clampi(_catalog.size() - _preset_page * CHOICES.size(), 2, CHOICES.size())
		var step := 168 / count
		return Rect2(LEFT_EDGE, 40 + row * step, RIGHT_EDGE - LEFT_EDGE, step - 6)
	return Rect2()

func _request_pages() -> int:
	return maxi(1, ceili(float(_requests.size()) / REQUEST_ROWS))

func _review_rect(key: String) -> Rect2:
	match key:
		"back": return Rect2(LEFT_EDGE, 209, 86, 34)
		"approval": return Rect2(LEFT_EDGE, 40, RIGHT_EDGE - LEFT_EDGE, 36)
		"prev", "next":
			if _state.approval and _request_pages() > 1:
				return Rect2(350 if key == "prev" else 422, 4, 32, 32)
	var slot := ANSWERS.find(key)
	if _state.approval and slot >= 0 and _request_page * REQUEST_ROWS + slot / 2 < _requests.size():
		return Rect2(240 + (slot % 2) * 110, 82 + (slot / 2) * 41, 104, 35)
	return Rect2()

func _rect(key: String) -> Rect2:
	if options.visible or series.visible:
		return Rect2()
	if _reviewing:
		return _review_rect(key)
	if _choosing:
		return _picker_rect(key)
	match key:
		"copy":
			if not _invite.is_empty():
				return Rect2(LEFT_EDGE, 4, 86 if _pages() > 1 else 126, 32)
		"presets":
			if _host():
				return Rect2(LEFT_EDGE, 171, 120 if _invite.is_empty() else 72, 32)
		"options":
			if not _host():
				return Rect2(LEFT_EDGE, 171, COLUMN, 32)
			return Rect2(136, 171, 92, 32) if _invite.is_empty() else Rect2(87, 171, 65, 32)
		"requests":
			if _host() and not _invite.is_empty():
				return Rect2(157, 171, 71, 32)
		"leave": return Rect2(LEFT_EDGE, 209, 86, 34)
		"primary": return Rect2(320, 209, 134, 34)
		"series":
			if series.active():
				return Rect2(101, 209, 214, 34)
		"prev", "next":
			if _pages() > 1:
				return Rect2(124 if key == "prev" else 196, 4, 32, 32)
		"red", "yellow":
			if _teams():
				return Rect2(LEFT_EDGE + 111 * TEAM_KEYS.find(key), 39, 107, 34)
		_:
			if key in GUESTS and _can_move():
				var i := GUESTS.find(key)
				if _page * _per_page() + i < _others.size():
					return _guest_rect(i)
			if not _state.is_empty() and key == "size" and _host() and not Rules.squad_sizes(Rules.scenario(_state.rules)).is_empty():
				return Rect2(RIGHT_EDGE - COLUMN, 59, COLUMN, 32)
			if _state.is_empty() or Rules.scenario(_state.rules) != Rules.CLASSIC:
				return Rect2()
			if key == "cash" and _state.rules.get("arsenal") in [Options.FIXED, Options.FREE]:
				return Rect2()
			var fields := FIELDS if _teams() else SOLO_FIELDS
			var row := fields.find(key)
			if row >= 0:
				var step := 192.0 / fields.size()
				var start := roundf(row * step)
				return Rect2(RIGHT_EDGE - COLUMN, 8 + start, COLUMN, roundf((row + 1) * step) - start)
	return Rect2()

func button(key: String) -> Rect2:
	var box := _rect(key)
	return Rect2(_origin + box.position * _scale, box.size * _scale) if box.has_area() else Rect2()

func _enabled(key: String) -> bool:
	if key == "primary" and series.pending():
		return false
	if key in GUESTS:
		return _rect(key).has_area() and not _guest(key).get("away", false)
	return not _state.is_empty() and _rect(key).has_area() and (_host() or key not in FIELDS)

func _target(pos: Vector2) -> int:
	var local := (pos - _origin) / _scale
	var keys := _keys()
	for i in keys.size():
		var key: String = keys[i]
		var rect := _rect(key)
		if rect.has_point(local) and _enabled(key):
			# Treat the two arrows as distinct press/release targets.
			if key in FIELDS and key != "bots" and absf(local.x - (rect.end.x - 128)) < 16:
				return i + keys.size()
			return i
	return Menu.Buttons.NONE

func _cycle(key: String, step: int) -> void:
	var rules: Dictionary = _state.rules.duplicate()
	var count := _others.size() + 1
	if key == "mode":
		var capacity := Rules.capacity(rules)
		rules.mode = Rules.FFA if _teams() else Rules.TEAMS
		if count > Rules.FFA_SIZES.back() and rules.mode == Rules.FFA:
			notice("В этом режиме до %d игроков" % Rules.FFA_SIZES.back())
			return
		rules.bots = false
		# Preserve the number of seats as closely as the new mode permits.
		for option in Rules.sizes(rules.mode):
			rules.size = option
			if Rules.capacity(rules) >= capacity:
				break
	elif key == "bots":
		rules.bots = not rules.bots
	else:
		var choices: Array
		match key:
			"size": choices = Rules.squad_sizes(Rules.scenario(rules)) if Rules.scenario(rules) else Rules.sizes(rules.mode)
			"minutes": choices = Rules.MINUTES
			"limit": choices = Rules.LIMITS
			"cash": choices = Rules.CASH
		var index := choices.find(rules[key])
		for i in choices.size():
			rules = _state.rules.duplicate()
			index = posmod(index + step, choices.size())
			rules[key] = choices[index]
			Options.normalize(rules)
			if Rules.capacity(rules) >= count and Rules.valid(rules):
				break
	Options.normalize(rules)
	if rules == _state.rules:
		notice("Нет места для всех игроков")
	elif Rules.valid(rules):
		action.emit("config", rules)
	else:
		notice("Откройте правила и проверьте состав")

func _close_options() -> void:
	options.hide()
	_buttons.reset(KEYS.find("options"))
	notice("")

func _series_changed() -> void:
	_buttons.reset()
	if series.visible:
		_choosing = false
		_reviewing = false
		options.hide()
	queue_redraw()

func _apply_options(rules: Dictionary) -> void:
	if not options.visible or not _host() or Rules.scenario(_state.rules) != Rules.CLASSIC:
		return
	if Rules.valid(rules) and Rules.capacity(rules) > _others.size() and rules != _state.rules:
		_close_options()
		action.emit("config", rules)

func close_overlay() -> bool:
	if series.close():
		return true
	if options.visible:
		options.back()
		return true
	if _reviewing:
		_reviewing = false
		_buttons.reset(INTERNET_KEYS.find("requests"))
		notice("")
		return true
	return close_presets()

func close_presets() -> bool:
	if not _choosing:
		return false
	_choosing = false
	_buttons.reset(KEYS.find("presets"))
	notice("")
	return true

func _preset_rules(id: int) -> Dictionary:
	if Rules.scenario(_state.rules) == id:
		return _state.rules
	var rules := Rules.preset(id)
	# A return to Full must also work from rooms larger than the default 3v3.
	if Rules.capacity(rules) <= _others.size():
		for option in (Rules.sizes(rules.mode) if id == Rules.CLASSIC else Rules.squad_sizes(id)):
			rules.size = option
			if Rules.capacity(rules) > _others.size():
				break
	return rules

func _choose(key: String) -> void:
	if key == "back":
		close_presets()
	elif key in ["prev", "next"]:
		_preset_page = posmod(_preset_page + (1 if key == "next" else -1), _preset_pages())
		_buttons.reset(0)
		notice("")
	else:
		var rules := _preset_rules(_choice(CHOICES.find(key)))
		var seats := Rules.capacity(rules)
		if seats <= _others.size():
			notice("Слишком много игроков. В комнате %d, а мест всего %d." % [_others.size() + 1, seats])
			return
		close_presets()
		if rules != _state.rules:
			action.emit("config", rules)

func _review(key: String) -> void:
	match key:
		"back":
			close_overlay()
		"approval":
			action.emit("approval", {"enabled": not _state.approval})
		"prev", "next":
			_request_page = posmod(_request_page + (1 if key == "next" else -1), _request_pages())
			_buttons.reset()
			notice("")
		_:
			var slot := ANSWERS.find(key)
			var allow := slot % 2 == 0
			if allow and _others.size() + 1 >= Rules.capacity(_state.rules):
				notice("Нет мест. Выберите режим с большим составом")
				return
			var row := _requests[_request_page * REQUEST_ROWS + slot / 2]
			action.emit("answer", {"id": row.id, "allow": allow})

func _activate(key: String, step := 1) -> void:
	if not _enabled(key):
		return
	if _reviewing:
		_review(key)
		return
	if _choosing:
		_choose(key)
		return
	if key in GUESTS:
		_move_guest(key, 1 - Wire.side(_guest(key).slot))
		return
	match key:
		"series":
			series.open()
		"options":
			_buttons.reset()
			options.begin(_state.rules, _host(), _others.size() + 1)
			notice("")
		"requests":
			_reviewing = true
			_request_page = 0
			_buttons.reset(REVIEW_KEYS.find("approval"))
			notice("")
		"copy":
			if _write_clipboard(_invite):
				notice("Код скопирован", true)
			else:
				notice("Копирование недоступно")
		"presets":
			var selected := _catalog.find(Rules.scenario(_state.rules))
			_preset_page = selected / CHOICES.size()
			_choosing = true
			_buttons.reset(selected % CHOICES.size())
			notice("")
		"leave": action.emit("leave", {})
		"primary":
			if not _host():
				action.emit("ready", {"ready": not _me.ready})
			elif _state.can_start:
				action.emit("start", {})
		"red", "yellow":
			var side := TEAM_KEYS.find(key)
			if Wire.side(_me.slot) != side:
				if _counts[side] >= _state.rules.size:
					notice("В этой команде нет мест")
				else:
					action.emit("team", {"team": side})
		"prev", "next":
			_page = posmod(_page + (1 if key == "next" else -1), _pages())
			queue_redraw()
		_: _cycle(key, step)

func _key(event: InputEventKey) -> void:
	if not event.pressed or event.echo:
		return
	var code := event.physical_keycode if event.physical_keycode else event.keycode
	if code == KEY_ESCAPE:
		_buttons.reset()
		if not close_overlay():
			_activate("leave")
		return
	if _buttons._pointer != Menu.Buttons.NONE:
		return
	if code == KEY_G:
		if _reviewing:
			close_overlay()
		else:
			_activate("requests")
		return
	if code == KEY_P:
		if not close_presets():
			_activate("presets")
		return
	if _choosing:
		for first: int in [KEY_1, KEY_KP_1]:
			if code >= first and code < first + CHOICES.size():
				_activate(CHOICES[code - first])
				return
	var keys := _keys()
	var index := maxi(0, _buttons.focus) % keys.size()
	var key: String = keys[index]
	match code:
		KEY_C: _activate("copy")
		KEY_O: _activate("options")
		KEY_V: _activate("series")
		KEY_1, KEY_KP_1, KEY_R: _activate("red")
		KEY_2, KEY_KP_2, KEY_Y: _activate("yellow")
		KEY_PAGEUP: _activate("prev")
		KEY_PAGEDOWN: _activate("next")
		KEY_SPACE, KEY_ENTER, KEY_KP_ENTER: _activate(key, -1 if _buttons.focus >= keys.size() else 1)
		KEY_UP, KEY_DOWN, KEY_TAB:
			var back := code == KEY_UP or (code == KEY_TAB and event.shift_pressed)
			for i in keys.size():
				index = posmod(index + (-1 if back else 1), keys.size())
				if _enabled(keys[index]):
					break
			_buttons.reset(index)
			queue_redraw()
		KEY_LEFT, KEY_RIGHT:
			var step := -1 if code == KEY_LEFT else 1
			if key in FIELDS:
				_activate(key, step)
			elif key in GUESTS:
				_move_guest(key, 0 if step < 0 else 1)
			elif key in TEAM_KEYS:
				_activate("red" if step < 0 else "yellow")
			else:
				_activate("prev" if step < 0 else "next")

func _guest(key: String) -> Dictionary:
	return _others[_page * _per_page() + GUESTS.find(key)]

func _guest_rect(index: int) -> Rect2:
	var rows := mini(_per_page(), _others.size() - _page * _per_page())
	var height := 35 if rows < 3 else 24
	return Rect2(LEFT_EDGE, 96 + index * height, COLUMN, height)

func _move_guest(key: String, side: int) -> void:
	if not _can_move() or not _enabled(key):
		return
	var guest := _guest(key)
	if Wire.side(guest.slot) == side:
		return
	if _counts[side] >= _state.rules.size:
		notice("В этой команде нет мест")
	else:
		action.emit("move", {"id": guest.id, "team": side})

# Mouse release on a team header is a drag. A click on a guest's name,
# including a single tap, means the opposite side.
func _drag_guest(event: InputEvent, keys: Array) -> bool:
	if _buttons._pointer != Menu.Buttons.MOUSE or _buttons.held < 0 or _buttons.held >= keys.size():
		return false
	var key: String = keys[_buttons.held]
	if key not in GUESTS or not (event is InputEventMouseMotion or event is InputEventMouseButton):
		return false
	if event is InputEventMouseButton and (event.button_index != MOUSE_BUTTON_LEFT or event.pressed):
		return false
	var side := -1
	for i in TEAM_KEYS.size():
		if button(TEAM_KEYS[i]).has_point(event.position):
			side = i
	if event is InputEventMouseMotion:
		if not button(key).has_point(event.position):
			_dragging = true
		if _drop_side != side:
			_drop_side = side
			queue_redraw()
	elif side >= 0 or _dragging:
		_dragging = false
		_drop_side = -1
		_buttons.reset()
		queue_redraw()
		if side >= 0 and not event.canceled:
			_move_guest(key, side)
	else:
		_drop_side = -1
		return false
	return true

func _preset_swipe(event: InputEventScreenTouch) -> bool:
	if event.pressed and _buttons._pointer == Menu.Buttons.NONE:
		var at := _target(event.position)
		_swipe_origin = event.position if at >= 0 and at < CHOICES.size() else Vector2.INF
	elif not event.pressed and _buttons._pointer == event.index and _swipe_origin.is_finite():
		var distance := (event.position - _swipe_origin) / _scale
		_swipe_origin = Vector2.INF
		if distance.length_squared() > 15.0 * 15.0:
			# A horizontal swipe can begin and end in the same wide card.
			_buttons.reset()
			if not event.canceled and absf(distance.x) >= 48 and absf(distance.x) > absf(distance.y) * 1.5:
				_activate("next" if distance.x < 0 else "prev")
			queue_redraw()
			return true
	return false

func handle(event: InputEvent) -> void:
	if not visible or _state.is_empty():
		return
	if series.visible:
		series.handle(event)
		return
	if options.visible:
		options.handle(event)
		return
	if event is InputEventKey:
		_key(event)
		return
	if _choosing and event is InputEventScreenTouch and _preset_swipe(event):
		return
	if event is InputEventMouseButton and event.pressed and _buttons._pointer == Menu.Buttons.NONE:
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			_activate("prev" if event.button_index == MOUSE_BUTTON_WHEEL_UP else "next")
			return
	var keys := _keys()
	if _drag_guest(event, keys):
		return
	if event is InputEventMouseButton and event.pressed and _buttons._pointer == Menu.Buttons.NONE:
		_drop_side = -1
		_dragging = false
	var index := _buttons.handle(event, self, _target, keys.size())
	if index >= 0:
		_activate(keys[index % keys.size()], -1 if index >= keys.size() else 1)

func _focused(key: String) -> bool:
	var keys := _keys()
	return _buttons.focus >= 0 and keys[_buttons.focus % keys.size()] == key

func _held(key: String) -> bool:
	var keys := _keys()
	return _buttons.held >= 0 and keys[_buttons.held % keys.size()] == key

func _arrow(at: Vector2, step: int, ink: Color) -> void:
	stroke(at, [Vector2(-2.2 * step, -4.4), Vector2(2.2 * step, 0), Vector2(-2.2 * step, 4.4)], ink, 1.6)

func _value(key: String) -> String:
	var r: Dictionary = _state.rules
	if Rules.scenario(r) == Rules.ROYALE and key == "limit":
		return "Один выживший"
	match key:
		"mode": return "Команды" if _teams() else "Каждый за себя"
		"size": return "%d на %d" % [r.size, r.size] if _teams() else str(r.size)
		"bots": return "Да" if r.bots else "Нет"
		"minutes": return "%d мин" % r.minutes if r.minutes else "Без лимита"
		"limit": return str(r.limit) if r.limit else "Без лимита"
		"cash": return str(r.cash)
	return ""

func _settings() -> void:
	var id := Rules.scenario(_state.rules)
	if not _host() or id != Rules.CLASSIC:
		_card(id)
		return
	for key: String in (FIELDS if _teams() else SOLO_FIELDS):
		var rect := _rect(key)
		if not rect.has_area():
			caption(RIGHT_EDGE - 10, 184, Options.arsenal_label(_state.rules), 12, ORANGE, RIGHT, true)
			continue
		var y := rect.get_center().y
		if _held(key) or _focused(key):
			draw_rect(rect, PRESSED if _held(key) else PLATE)
		if key != "cash":
			draw_line(Vector2(rect.position.x + 7, rect.end.y), Vector2(RIGHT_EDGE - 6, rect.end.y), DIVIDER, 0.5)
		var title: String = "Мест" if key == "size" and not _teams() else LABELS[key]
		caption(rect.position.x + 7, y, title, 12, LIGHT)
		if key == "bots":
			toggle_switch(Vector2(RIGHT_EDGE - 25, y), _state.rules.bots)
		else:
			_arrow(Vector2(RIGHT_EDGE - 128, y), -1, LIGHT)
			_arrow(Vector2(RIGHT_EDGE - 16, y), 1, LIGHT)
			caption(RIGHT_EDGE - 72, y, _value(key), 12, CHALK, MID, true)

func _summary(rules: Dictionary) -> String:
	var id := Rules.scenario(rules)
	if not Rules.objective_arenas(id).is_empty():
		return Rules.arena_title(Rules.arena(rules)) + " · " + Rules.summary(id).get_slice(" · ", 1)
	if id:
		return Rules.summary(id)
	return Rules.arena_title(Rules.arena(rules)) + " · " + Options.arsenal_label(rules)

func _card(id: int) -> void:
	var x := RIGHT_EDGE - COLUMN
	draw_rect(Rect2(x, 8, COLUMN, 192), Color(CHALK, 0.045))
	var heading := Rules.title(id) if id else _value("mode")
	var summary := _summary(_state.rules)
	var px := 13
	while px > 9 and measure(summary, px, true) > COLUMN - 20:
		px -= 1
	caption(x + 10, 25, heading, 18, CHALK, LEFT, true)
	caption(x + 10, 47, summary, px, ORANGE, LEFT, true)
	if id == Rules.TOURNAMENT:
		var line := 75
		for row in [["Оружие", "PULSE"], ["Дуэль", "1 жизнь · 30 с"],
				["При равном HP", "До попадания"], ["Зрители", "Все остальные"]]:
			draw_line(Vector2(x + 10, line - 13), Vector2(RIGHT_EDGE - 10, line - 13), DIVIDER, 0.5)
			caption(x+10,line,row[0],12,LIGHT)
			caption(RIGHT_EDGE-10,line,row[1],13,CHALK,RIGHT,true)
			line += 26
		caption(x + 10,183,"По одной паре · без ботов",12,LIGHT)
		return
	var y := 75
	for key: String in ["size", "minutes", "limit", "bots"]:
		draw_line(Vector2(x + 10, y - 13), Vector2(RIGHT_EDGE - 10, y - 13), DIVIDER, 0.5)
		var title: String = "Мест" if key == "size" and not _teams() else LABELS[key]
		if id == Rules.ROYALE and key == "limit":
			title = "Цель"
		if key == "size" and _host() and not Rules.squad_sizes(id).is_empty():
			if _held(key) or _focused(key):
				draw_rect(_rect(key), PRESSED if _held(key) else PLATE)
			caption(x + 10, y, title, 12, LIGHT)
			_arrow(Vector2(RIGHT_EDGE - 128, y), -1, LIGHT)
			_arrow(Vector2(RIGHT_EDGE - 16, y), 1, LIGHT)
			caption(RIGHT_EDGE - 72, y, _value(key), 13, CHALK, MID, true)
		else:
			caption(x + 10, y, title, 12, LIGHT)
			caption(RIGHT_EDGE - 10, y, _value(key), 13, CHALK, RIGHT, true)
		y += 26
	var note := "Без покупок и щитов" if id == Rules.LONG_DUEL else "Правила заданы режимом"
	if id == Rules.ROYALE:
		note = "Ищите оружие на земле"
	var auto: bool = _state.rules.get("auto_fire", false)
	if not id and "auto_fire" in Rules.OPTIONS:
		note = "Автоогонь разрешён" if auto else "Автоогонь выключен"
	elif not id:
		note = "Правила выбрал ведущий"
	caption(x + 10, 183, note, 12, ORANGE if auto else LIGHT)

func _details(r: Dictionary) -> String:
	if Rules.scenario(r) == Rules.ROYALE:
		return "%d мест  ·  3 сужения зоны" % r.size
	if Rules.scenario(r) == Rules.MISSION:
		return "2 игрока  ·  4 мин  ·  3 попытки"
	if Rules.scenario(r) == Rules.TOURNAMENT:
		return "1×1  ·  PULSE  ·  Без ботов"
	if Rules.co_op(r):
		return "5 волн  ·  15 с на закупку"
	var details := ["%d×%d" % [r.size, r.size] if r.mode == Rules.TEAMS else "Мест %d" % r.size]
	if r.minutes:
		details.append("%d мин" % r.minutes)
	if Rules.infection(r):
		return "3 мин  ·  8 с на разбег" + ("  ·  С ботами" if r.bots else "")
	if Rules.scenario(r) == Rules.RELAY:
		details.append("по очереди")
	elif Rules.scenario(r) == Rules.HUNT or Rules.jugger(r):
		details.append("до %d очков" % r.limit)
	elif r.limit:
		details.append("до %d убийств" % r.limit)
	details.append("С ботами" if r.bots else "Без ботов")
	return "  ·  ".join(details)

func _picker() -> void:
	caption(14, 19, "Быстрые правила", 21, CHALK, LEFT, true)
	caption(220, 20, "Игроков в комнате  %d" % (_others.size() + 1), 12, LIGHT)
	if _preset_pages() > 1:
		_pager(402, _preset_page, _preset_pages())
	for index in CHOICES.size():
		var id := _choice(index)
		if id < 0:
			break
		var key: String = CHOICES[index]
		var rect := _rect(key)
		var r := _preset_rules(id)
		var seats := Rules.capacity(r)
		var active := Rules.scenario(_state.rules) == id
		var blocked := seats <= _others.size()
		var y := rect.get_center().y
		var offset := 13 if rect.size.y > 60 else 10
		var x := 24 if _touch else 44
		draw_rect(rect, PRESSED if _focused(key) or _held(key) else PLATE)
		if active:
			draw_rect(Rect2(rect.position, Vector2(3, rect.size.y)), ORANGE)
		if not _touch:
			keycap(28, y - offset, str(index + 1))
		caption(x, y - offset, Rules.title(id), 16, LIGHT if blocked else CHALK, LEFT, true)
		var summary := _summary(r)
		var details := _details(r)
		var px := 12
		while px > 9 and measure(summary, px) + measure(details, px) > 430 - x:
			px -= 1
		caption(x, y + offset, summary, px, LIGHT)
		caption(442, y + offset, details, px, LIGHT, RIGHT)
		if blocked:
			caption(442, y - offset, "Не хватает мест  ·  Лимит %d" % seats, 12, DANGER, RIGHT, true)
		elif active:
			caption(442, y - offset, "Выбрано", 12, ORANGE, RIGHT, true)
		else:
			_arrow(Vector2(438, y - offset), 1, CHALK)
	_overlay_footer("После смены правил гостям нужно снова нажать «Я готов»")

func _overlay_footer(default_hint: String) -> void:
	panel_button(_rect("back"), "Назад", false, _focused("back"), 13)
	var hint := default_hint if _notice.is_empty() else _notice
	var color := LIGHT if _notice.is_empty() else DANGER
	if measure(hint, 12) <= 340:
		caption(110, 226, hint, 12, color)
	else:
		draw_multiline_string(_medium, Vector2(110, 223), hint, LEFT, 340, 11, 2, color,
				TextServer.BREAK_WORD_BOUND | TextServer.BREAK_ADAPTIVE)

func _draw_requests() -> void:
	caption(14, 19, "Вход в комнату", 21, CHALK, LEFT, true)
	var approval: bool = _state.approval
	if approval:
		caption(200, 20, "Ожидают  %d" % _requests.size(), 12, LIGHT)
		if _request_pages() > 1:
			_pager(402, _request_page, _request_pages())
	var toggle := _rect("approval")
	draw_rect(toggle, PLATE)
	if _focused("approval") or _held("approval"):
		draw_rect(toggle, LIGHT if _held("approval") else DIVIDER, false, 1)
	caption(22, toggle.get_center().y, "Подтверждать вход гостей", 14, CHALK, LEFT, true)
	toggle_switch(Vector2(425, toggle.get_center().y), approval)
	if not approval or _requests.is_empty():
		var title := "Заявок пока нет" if approval else "Друзья входят по коду"
		var info := "Когда друг введёт код, здесь появится его ник" if approval else "Включите подтверждение, чтобы проверять ники перед входом"
		caption(232, 127, title, 18, CHALK, MID, true)
		caption(232, 153, info, 12, LIGHT, MID)
	else:
		var first := _request_page * REQUEST_ROWS
		for i in mini(REQUEST_ROWS, _requests.size() - first):
			var yes: String = ANSWERS[i * 2]
			var no: String = ANSWERS[i * 2 + 1]
			var y := _rect(yes).get_center().y
			caption(24, y, str(first + i + 1), 12, LIGHT, MID)
			caption(42, y, _requests[first + i].name, 15, CHALK, LEFT, true)
			var free := _others.size() + 1 < Rules.capacity(_state.rules)
			panel_button(_rect(yes), "Принять" if free else "Нет мест", free, _focused(yes) or _held(yes))
			panel_button(_rect(no), "Отклонить", false, _focused(no) or _held(no))
	_overlay_footer("Занято мест  %d из %d" % [_others.size() + 1, Rules.capacity(_state.rules)])

func _invite_button() -> void:
	var rect := _rect("copy")
	draw_rect(rect, PRESSED if _focused("copy") or _held("copy") else PLATE)
	var full := _pages() == 1
	if full:
		caption(18, 20, "Код", 12, LIGHT)
	var value_x := 44 if full else 15
	var px := 16 if full else 14
	while px > 10 and measure(_invite, px, true) > rect.end.x - value_x - 22:
		px -= 1
	caption(value_x, 20, _invite, px, ORANGE, LEFT, true)
	var x := rect.end.x - 17
	draw_rect(Rect2(x - 2, 14, 9, 10), LIGHT, false, 1.2)
	draw_rect(Rect2(x + 1, 17, 9, 10), PLATE)
	draw_rect(Rect2(x + 1, 17, 9, 10), LIGHT, false, 1.2)

func _header() -> void:
	if _invite.is_empty():
		caption(14, 19, "Лобби", 21, CHALK, LEFT, true)
	else:
		_invite_button()
	var count := "%d / %d" % [_others.size() + 1, Rules.capacity(_state.rules)]
	if _pages() == 1:
		caption(224, 20, "Игроки  " + count, 12, LIGHT, RIGHT)
		return
	if _invite.is_empty():
		caption(94, 20, count, 11, LIGHT, MID)
	else:
		caption(110, 20, count.replace(" ", ""), 9, LIGHT, MID)
	_pager(176, _page, _pages())

func _pager(x: int, page: int, total: int) -> void:
	for key: String in ["prev", "next"]:
		var rect := _rect(key)
		draw_rect(rect, PRESSED if _focused(key) else PLATE)
		_arrow(rect.get_center(), -1 if key == "prev" else 1, CHALK)
	caption(x, 20, "%d/%d" % [page + 1, total], 11, CHALK, MID, true)

func _sides() -> void:
	for side in 2:
		var key: String = TEAM_KEYS[side]
		var rect := _rect(key)
		var x := rect.position.x
		var y := rect.get_center().y
		var mine := Wire.side(_me.slot) == side
		var color: Color = Duel.TEAM_COLORS[side]
		var ink := COAL if mine else CHALK
		var fill := color if mine else (PRESSED if _focused(key) else PLATE)
		draw_rect(rect, fill.lightened(0.15) if _held(key) or (mine and _focused(key)) else fill)
		if _drop_side == side and _buttons._pointer == Menu.Buttons.MOUSE:
			draw_rect(rect.grow(-1), CHALK, false, 2)
		team_mark(Vector2(x + 13, y), side, COAL if mine else color, 0.85)
		caption(x + 26, y, SIDE[side], 12, ink, LEFT, true)
		caption(rect.end.x - 6, y, "%d/%d" % [_counts[side], _state.rules.size], 10, ink, RIGHT, true)

func _row(row: Dictionary, y: float, height: int, key := "") -> void:
	var mine: bool = row.id == _state.you
	var host: bool = row.id == _state.host
	var side := Wire.side(row.slot)
	if mine:
		draw_rect(Rect2(LEFT_EDGE, y - height * 0.5, COLUMN, height), Color(CHALK, 0.075))
	elif not key.is_empty() and _focused(key):
		draw_rect(_rect(key), PRESSED if _held(key) else PLATE)
	if _teams():
		team_mark(Vector2(23, y), side, Duel.TEAM_COLORS[side], 0.68)
	var title: String = row.name + (" (вы)" if mine else "")
	var x := 36 if _teams() else 16
	var px := 12
	var name_end := 154 if not key.is_empty() else 168
	while px > 9 and measure(title, px, mine) > name_end - x:
		px -= 1
	caption(x, y, title, px, CHALK, LEFT, mine)
	var status := "Ведущий" if host else ("Готов" if row.ready else "Не готов")
	if row.get("away", false):
		status = "Нет сети"
	var ink := ORANGE if host else (BLUE if row.ready else LIGHT)
	var movable := not key.is_empty() and _enabled(key)
	if movable:
		if _focused(key):
			status = "В жёлтые" if side == 0 else "В красные"
			ink = ORANGE
		_arrow(Vector2(221, y), 1, LIGHT)
	caption(212 if movable else 222, y, status, 11, ink, RIGHT, host or row.ready)

func _footer() -> void:
	panel_button(_rect("leave"), "Выйти", false, _focused("leave"), 13)
	var start := _rect("primary")
	var ready: bool = not _host() and _me.ready
	var title := "Начать матч" if _host() else ("Снять готовность" if ready else "Я готов")
	if series.pending() or (_host() and not _state.can_start):
		draw_rect(start, PLATE)
		caption(start.get_center().x, start.get_center().y, title, 14, Color(LIGHT, 0.60), MID, true)
	else:
		panel_button(start, title, not ready, _held("primary") or _focused("primary"), 14)
	var status: String = _notice if not _notice.is_empty() else _state.hint
	if series.active() and _notice.is_empty():
		var rect := _rect("series")
		draw_rect(rect, PRESSED if _focused("series") else PLATE)
		caption(208, 219, series.title() + "  ›", 13, ORANGE, MID, true)
		var hint := "Показать итоги серии" if status.is_empty() else status
		caption(208, 233, hint if measure(hint, 10) <= 205 else "Подробности серии", 10, LIGHT, MID)
		return
	if status.is_empty() and not _host() and ready:
		status = "Ждём ведущего"
	elif status.is_empty() and _state.rules.bots:
		var bots := Rules.capacity(_state.rules) - _others.size() - 1
		if _state.rules.get("bot_limit", 0):
			bots = mini(bots, _state.rules.bot_limit)
		if bots > 0:
			status = "Ботов в матче  %d" % bots
	if not status.is_empty():
		var color := LIGHT if _notice.is_empty() else (BLUE if _positive else DANGER)
		if measure(status, 12) <= 210:
			caption(208, 226, status, 12, color, MID)
		else:
			draw_multiline_string(_medium, Vector2(103, 223), status, MID, 210, 11, 2, color,
					TextServer.BREAK_WORD_BOUND | TextServer.BREAK_ADAPTIVE)

func _lobby_buttons() -> void:
	var rect := _rect("presets")
	var label := "Сценарии" if _invite.is_empty() else "Режимы"
	if _host():
		panel_button(rect, label, false, _focused("presets"), 13)
	var settings := _rect("options")
	if _host() and _state.rules.get("auto_fire", false):
		draw_rect(settings, PRESSED if _focused("options") else PLATE)
		caption(settings.get_center().x, settings.position.y + 9, "Правила", 12, CHALK, MID, true)
		caption(settings.get_center().x, settings.position.y + 23, "Автоогонь", 11, ORANGE, MID, true)
	else:
		panel_button(settings, "Правила" if _host() else "Все правила", false, _focused("options"), 13)
	if not _host() or _invite.is_empty():
		return
	var pending: bool = _state.approval and not _requests.is_empty()
	label = "Заявки  %d" % _requests.size() if pending else "Гости"
	panel_button(_rect("requests"), label, pending, _focused("requests"), 13)
	if _state.approval and not pending:
		draw_circle(Vector2(166, rect.get_center().y), 2.5, BLUE, true, -1.0, true)

func _draw() -> void:
	if _state.is_empty():
		return
	draw_rect(Rect2(Vector2.ZERO, size), Color("10131696"))
	if series.visible:
		return
	draw_set_transform(_origin, 0, Vector2.ONE * _scale)
	draw_rect(Rect2(Vector2.ZERO, PANEL), Color("15191cfa"))
	if options.visible:
		return
	if _reviewing:
		_draw_requests()
		return
	if _choosing:
		_picker()
		return
	_header()
	if _teams():
		_sides()
	var first := _page * _per_page()
	var rows := mini(_per_page(), _others.size() - first)
	_lobby_buttons()
	if _can_move():
		_row(_me, 85, 18)
		for i in rows:
			var box := _guest_rect(i)
			_row(_others[first + i], box.get_center().y, int(box.size.y), GUESTS[i])
	else:
		var height := mini(20, (90 if _teams() else 126) / (rows + 1))
		var y := (77 if _teams() else 37) + height * 0.5
		_row(_me, y, height)
		for i in rows:
			_row(_others[first + i], y + (i + 1) * height, height)
	_settings()
	_footer()
