extends SceneTree
## Exercise the same GUI routing as the game without a socket or a player profile.
const Access = preload("res://logic/room_access.gd")
const Gate = preload("res://logic/party_gate.gd")
const Directory = preload("res://logic/room_directory.gd")
const DEFAULT := "https://dusk.game.techtiraz.com"
const CUSTOM := "https://club.example.com:8443"

class Form extends Control:
	var gate := Gate.new()
	func _ready() -> void:
		add_child(gate)
	func _input(event: InputEvent) -> void:
		gate.handle(event)

var view := Form.new()
var gate := view.gate
var mobile := false
var photos := ""
var events := []
var failed := false
var checks := 0

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	mobile = "--touch" in args
	if "--photos" in args:
		photos = ProjectSettings.globalize_path(args[args.find("--photos") + 1])
		DirAccess.make_dir_recursive_absolute(photos)
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		printerr("FAIL room access: ", label)
		failed = true

func _expect(value: Array) -> void:
	_check(events == [value], "unexpected request count or arguments")
	events.clear()

func _key(k: Key, unicode := 0, shift := false) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = k
	event.keycode = k
	event.unicode = unicode
	event.shift_pressed = shift
	for pressed in [true, false]:
		event.pressed = pressed
		root.push_input(event, true)

func _tap(key: String, release := "", canceled := false) -> void:
	var event: InputEvent = InputEventScreenTouch.new() if mobile else InputEventMouseButton.new()
	if not mobile:
		event.button_index = MOUSE_BUTTON_LEFT
	var box := gate.button(key)
	_check(box.has_area(), "missing button " + key)
	event.position = box.get_center()
	event.pressed = true
	root.push_input(event, true)
	if not release.is_empty():
		event.position = gate.button(release).get_center()
	event.canceled = canceled
	event.pressed = false
	root.push_input(event, true)

func _formats() -> void:
	for code in ["ABC234", "abc-234", " a B c 2 3 4 "]:
		_check(Access.code(code) == "ABC234", "code normalization")
	for bad in ["", "abc", "ABC23!", "ABC230", "ABCDE1", "ABC2I4", "AOC234", "АВС234", "ABC2345"]:
		_check(Access.code(bad).is_empty(), "ambiguous or invalid code accepted")
	for url in [DEFAULT, CUSTOM, "http://127.0.0.1:32190", "http://localhost", "https://[::1]:443"]:
		_check(Access.endpoint(url) == url, "valid endpoint rejected")
	_check(Access.endpoint("  HTTPS://Dusk.Game.Techtiraz.COM/ ") == DEFAULT, "URL normalization")
	for bad in ["", "http://example.org", "http://localhost.example.com", "https://", "ftp://games",
			"https://u:p@club.com", "https://host:0", "https://host:99999", "https://host:+12",
			"https://club.com/path", "https://host?x", "https://host#tag", "https://host..com",
			"https://256.1.1.1", "https://bad host", "https://-club.example.com", "https://host:"]:
		_check(Access.endpoint(bad).is_empty(), "invalid endpoint accepted")

func _geometry() -> void:
	for dimensions in [Vector2(420, 240), Vector2(480, 270), Vector2(585, 270), Vector2(480, 360)]:
		view.size = dimensions
		gate.begin(false)
		for page in ["internet", "nearby", "waiting"]:
			if page == "nearby":
				_tap("nearby")
			elif page == "waiting":
				gate.wait_for("Подключение…")
			var seen: Array[Rect2] = []
			for key: String in gate._keys():
				var box := gate.button(key)
				_check(Rect2(Vector2.ZERO, dimensions).encloses(box), "clipped field " + key)
				_check(box.size.y >= 32 and box.size.x >= 32, "small tap zone " + key)
				for old in seen:
					_check(not old.intersects(box), "overlapping controls")
				seen.append(box)
	view.size = root.get_visible_rect().size
	_check(events.is_empty(), "page navigation emitted a request")

func _profile() -> void:
	# A private copy of a pre-0.32.1 profile, including unrelated settings.
	var path := "user://room-test-%d-%d.cfg" % [OS.get_process_id(), Time.get_ticks_usec()]
	var cfg := ConfigFile.new()
	cfg.set_value("player", "nick", "Ник")
	cfg.set_value("rooms", "endpoint", CUSTOM)
	cfg.set_value("rooms", "keep", 42)
	_check(cfg.save(path) == OK, "profile fixture")
	ProjectSettings.set_setting("dusk/rooms/endpoint", CUSTOM)
	gate.begin(false)
	gate.input.text = ""
	gate._path = path
	gate._load_profile()
	cfg.clear()
	_check(gate.input.text == "Ник", "nickname after migration")
	_check(cfg.load(path) == OK and not cfg.has_section_key("rooms", "endpoint"), "legacy server persisted")
	_check(cfg.get_value("rooms", "keep", 0) == 42, "unrelated field lost")
	_check(gate._remote and gate.code_input.visible, "friends starts on Internet")
	_check(Directory.ENDPOINT == DEFAULT, "production room directory")
	_check(gate.get_node_or_null("RoomServer") == null and gate._fields.size() == 2, "server field retained")
	for key in ["server", "address", "save"]:
		_check(not gate.button(key).has_area() and not gate._keys().has(key), "server action reachable")
	_tap("create")
	_expect(["internet", "Ник", ""])
	gate.code_input.text = "ABC234"
	_tap("join")
	_expect(["internet", "Ник", "ABC234"])
	_tap("nearby")
	_tap("join")
	_expect(["lan", "Ник"])
	cfg.clear()
	_check(cfg.load(path) == OK and cfg.get_section_keys("rooms") == PackedStringArray(["keep"]), "invite or server saved")
	gate._path = ""
	ProjectSettings.set_setting("dusk/rooms/endpoint", null)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func _entry() -> void:
	gate.begin(false)
	gate.input.text = " Ник! "
	gate.code_input.text = ""
	_key(KEY_LEFT)
	_key(KEY_RIGHT)
	_check(gate.code_input.visible, "keyboard switch to internet")
	_tap("join")
	_check(events.is_empty() and not gate._message.is_empty(), "empty code created room")
	gate.code_input.text = "A2I38O"
	_tap("join")
	_check(events.is_empty(), "ambiguous code created room")
	gate.code_input.text = ""
	_tap("create", "join")
	_tap("create", "", true)
	_check(events.is_empty(), "drag or canceled tap created room")
	_tap("create")
	_expect(["internet", "Ник", ""])
	_tap("nickname")
	_key(KEY_ENTER, 13)
	_check(gate.code_input.is_editing() and events.is_empty(), "nickname Enter should advance to code")
	_key(KEY_A, 97)
	_key(KEY_B, 98)
	_key(KEY_C, 99)
	_key(KEY_2, 50)
	_key(KEY_3, 51)
	_key(KEY_4, 52)
	_key(KEY_ENTER, 13)
	_expect(["internet", "Ник", "ABC234"])
	for reason: String in Access.ERRORS:
		gate.wait_for("Подключение…")
		_check(not gate.input.visible and not gate.code_input.visible, "fields during connection")
		gate.internet_error(reason)
		_check(gate.input.text == "Ник" and gate.code_input.text == "abc234" and gate.code_input.visible,
				"broker rejection cleared input")
		_check(gate._message == Access.message(reason), "untranslated error")
	gate.internet_error("Нет связи")
	_check(gate._message == "Нет связи", "custom message lost")
	_tap("code")
	gate.code_input.text = "abc-234"
	_tap("join")
	_expect(["internet", "Ник", "ABC234"])
	gate.wait_for("Подключение…")
	_key(KEY_ENTER, 13)
	_check(events.is_empty(), "stray Enter canceled a connection")
	_tap("back")
	_expect(["cancel"])
	gate.internet_error("closed")
	_key(KEY_LEFT)
	_check(not gate.code_input.visible and gate._message.is_empty(), "LAN blocked by internet error")
	_key(KEY_TAB)
	_check(gate.input.is_editing(), "Tab did not enter nickname")
	_key(KEY_TAB, 0, true)
	_key(KEY_ENTER, 13)
	_expect(["lan", "Ник"])
	_key(KEY_ESCAPE)
	_expect(["cancel"])

func _capture(label: String) -> void:
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	var frame := root.get_texture().get_image()
	_check(frame.save_png(photos.path_join("access_" + label + ".png")) == OK, "screenshot")

func _pictures() -> void:
	gate.begin(false)
	gate.input.text = "Нидарин"
	_tap("nearby")
	await _capture("wifi")
	_tap("internet")
	gate.code_input.text = ""
	await _capture("internet")
	gate.code_input.text = "ABC234"
	gate.internet_error("closed")
	await _capture("error")
	gate.wait_for("Подключение…")
	await _capture("connecting")

func _run() -> void:
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	root.add_child(view)
	view.size = root.get_visible_rect().size
	gate.requested.connect(func(nick): events.append(["lan", nick]))
	gate.internet.connect(func(nick, code): events.append(["internet", nick, code]))
	gate.canceled.connect(func(): events.append(["cancel"]))
	await process_frame
	_formats()
	_geometry()
	_profile()
	_entry()
	if not photos.is_empty():
		await _pictures()
	if not failed:
		print("PASS: ", checks, " room access, entry, endpoint, error recovery and privacy checks, touch=", mobile)
	quit(1 if failed else 0)
