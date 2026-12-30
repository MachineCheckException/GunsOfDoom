extends SceneTree
## Use the same input paths for the first, middle and last cards. Keep this
## coverage even when fewer cards are published than the final catalogue.
const Lobby = preload("res://logic/party_lobby.gd")
const Rules = preload("res://logic/party_rules.gd")
const Wire = preload("res://logic/net_wire.gd")
var menu := Lobby.new()
var view := Control.new()
var page := menu.options
var events: Array = []
var failures := 0
var checks := 0
var photos := ""

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if "--photos" in args:
		photos = ProjectSettings.globalize_path(args[args.find("--photos") + 1])
		DirAccess.make_dir_recursive_absolute(photos)
	_run.call_deferred()

func _check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL catalogue: ", why)

func _capture(label: String) -> void:
	if not photos.is_empty():
		await process_frame
		RenderingServer.force_draw(false)
		var frame := root.get_texture().get_image()
		_check(frame.save_png(photos.path_join(label + ".png")) == OK, "capture " + label)

func _fixture(rules: Dictionary) -> Dictionary:
	return {"phase": Rules.LOBBY, "rules": rules, "you": 1, "host": 1,
			"players": [{"name": "Ведущий", "id": 1, "slot": 0, "ready": true},
			{"name": "Ворон", "id": 2, "slot": Wire.TEAM_SIZE, "ready": false}],
			"can_start": false, "hint": "", "round_id": 1}

func _key(code: Key) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.pressed = true
	menu.handle(e)

func _press(at: Vector2, down: bool, canceled := false) -> void:
	var e := InputEventScreenTouch.new()
	e.pressed = down
	e.position = at
	e.canceled = canceled
	menu.handle(e)

func _tap(key: String) -> void:
	var r := page.button(key) if page.visible else menu.button(key)
	_check(r.has_area(), "missing " + key)
	var pos := r.get_center()
	if key == "arena":
		pos.x = r.end.x - 90 * menu._scale
	_press(pos, true)
	_press(pos, false)

func _swipe(delta: Vector2, canceled := false) -> void:
	var start := menu.button("choice0").get_center()
	_press(start, true)
	var drag := InputEventScreenDrag.new()
	drag.position = start + delta
	menu.handle(drag)
	_press(drag.position, false, canceled)

func _maps() -> void:
	var arenas: Array = []
	for i in Rules.Options.ARENAS.size():
		if Rules.arena_capacity(i) > 0:
			arenas.append(i)
	menu.update_state(_fixture(Rules.defaults()))
	_tap("options")
	_tap("arena")
	_check(page._maps, "map list")
	await _capture("arenas")
	for extent: Vector2 in [Vector2(420, 240), Vector2(480, 270), Vector2(585, 270)]:
		view.size = extent
		var seen := [page.button("back")]
		for i in Rules.Options.ARENAS.size():
			var rect := page.button("map%d" % i)
			if i not in arenas:
				_check(not rect.has_area(), "future arena shown")
				continue
			_check(Rect2(Vector2.ZERO, extent).encloses(rect) and rect.size.y >= 28, "map size")
			for other: Rect2 in seen:
				_check(not rect.intersects(other), "overlap")
			seen.append(rect)
		_key(KEY_ESCAPE)
		for id: int in arenas:
			_tap("arena")
			_tap("map%d" % id)
			_check(not page._maps and Rules.arena(page._draft) == id, "wrong map")
			_check(page.button("full").has_area() == (Rules.arena_capacity(id) < 6), "capacity mismatch")
		_key(KEY_ENTER)
		_check(page._maps, "open with Enter")
		_key(KEY_0)
		_check(Rules.arena(page._draft) == 0, "direct map key")
		_tap("arena")
	view.size = root.get_visible_rect().size
	menu.close_overlay()
	menu.close_overlay()
	_check(events.is_empty(), "browsing changed server rules")

func _cards() -> void:
	var rules := Rules.defaults()
	rules.arena = 2
	menu.update_state(_fixture(rules))
	_check(menu._summary(rules).contains(Rules.arena_title(2)), "stale Full description")
	var published := menu._catalog
	var long_list: Array[int] = published.duplicate()
	for i in maxi(0, 14 - published.size()):
		long_list.append(published[i % published.size()])
	menu._catalog = long_list
	_tap("presets")
	_swipe(Vector2(-90, 0), true)
	_swipe(Vector2(-30, 0))
	_swipe(Vector2(-65, 80))
	_check(menu._choosing and menu._preset_page == 0 and events.is_empty(), "canceled swipe activated card")
	var total := menu._preset_pages()
	for i in total:
		_check(menu._preset_page == i, "next page")
		if i * 3 < published.size():
			await _capture("cards_%d" % i)
		for slot in Lobby.CHOICES.size():
			var at := i * Lobby.CHOICES.size() + slot
			var rect := menu.button(Lobby.CHOICES[slot])
			_check(rect.has_area() == (at < long_list.size()), "ghost card")
			if at < long_list.size():
				_check(menu._choice(slot) == long_list[at], "wrong card")
		_swipe(Vector2(-100, 1))
	_check(menu._preset_page == 0 and menu._page == 0, "end wrap")
	_swipe(Vector2(102, 3))
	_check(menu._preset_page == total - 1, "back wrap")
	_key(KEY_RIGHT)
	_check(menu._preset_page == 0, "keyboard next")
	_tap("back")
	menu._catalog = published
	for id: int in published:
		var r := Rules.preset(id)
		menu.update_state(_fixture(r))
		_tap("options")
		if Rules.shop_enabled(r):
			_tap("guns")
			_check(page._get_value("single_primary") == Rules.single_primary(r), "class restriction")
		_tap("back")
	_check(events.is_empty(), "browsing sent server command")

func _squad_sizes() -> void:
	for id in [Rules.POINT, Rules.MOVING, Rules.FLAGS, Rules.CHARGE_FIVE]:
		var options := Rules.squad_sizes(id)
		for count in range(1, 7):
			var r := Rules.preset(id)
			r.size = count
			_check(Rules.valid(r) == options.has(count), "squad bounds")
			if not options.has(count):
				continue
			_check(Rules.capacity(r) <= Rules.arena_capacity(Rules.arena(r)), "plan capacity")
			menu.update_state(_fixture(r))
			_tap("size")
			var larger := r.duplicate()
			larger.size = options[(options.find(count) + 1) % options.size()]
			_check(events == [["config", larger]], "host cycles one legal size %s" % str(events))
			events.clear()
			var guest := _fixture(r)
			guest.you = 2
			menu.update_state(guest)
			_check(not menu.button("size").has_area(), "read-only guest")
	for id in [Rules.LONG_DUEL, Rules.PAYLOAD]:
		menu.update_state(_fixture(Rules.preset(id)))
		_check(not menu.button("size").has_area(), "fixed card read-only")

func _run() -> void:
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	root.content_scale_size = Vector2i(480, 270)
	root.add_child(view)
	view.size = root.get_visible_rect().size
	view.add_child(menu)
	menu.action.connect(func(what: String, args: Dictionary): events.append([what, args]))
	await _maps()
	await _cards()
	_squad_sizes()
	if failures == 0:
		print("PASS ", checks, " catalogue checks, ", Rules.presets().size(), " published cards")
	quit(1 if failures else 0)
