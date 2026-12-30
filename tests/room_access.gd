extends SceneTree
## Exercise the same GUI routing as the game without a socket or a player profile.
const Access = preload("res://logic/room_access.gd")
const Gate = preload("res://logic/party_gate.gd")
const DEFAULT := "https://rooms.example.com"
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
	_check(Access.endpoint("  HTTPS://Rooms.Example.COM/ ") == DEFAULT, "URL normalization")
	for bad in ["", "http://example.org", "http://localhost.example.com", "https://", "ftp://games",
			"https://u:p@club.com", "https://host:0", "https://host:99999", "https://host:+12",
			"https://club.com/path", "https://host?x", "https://host#tag", "https://host..com",
			"https://256.1.1.1", "https://bad host", "https://-club.example.com", "https://host:"]:
		_check(Access.endpoint(bad).is_empty(), "invalid endpoint accepted")

func _geometry() -> void:
	for dimensions in [Vector2(420, 240), Vector2(480, 270), Vector2(585, 270), Vector2(480, 360)]:
		view.size = dimensions
		gate.begin(false)
		for page in ["nearby", "internet", "server", "waiting"]:
			if page == "internet":
				_tap("internet")
			elif page == "server":
				_tap("server")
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

func _server() -> void:
	ProjectSettings.set_setting("dusk/rooms/endpoint", "")
	gate.begin(false)
	gate.input.text = "Ник"
	_tap("internet")
	_tap("create")
	_check(gate.server_input.is_editing() and events.is_empty(), "missing broker attempted to connect")
	gate.server_input.text = "http://club.example.com"
	_tap("save")
	_check(gate.endpoint().is_empty() and not gate._message.is_empty(), "invalid broker accepted")
	gate.server_input.text = CUSTOM
	_tap("back")
	_check(gate.endpoint().is_empty() and events.is_empty(), "cancel saved draft or left game")
	_tap("server")
	gate.server_input.text = "https://" + "a".repeat(57) + ".example.org:8443"
	_tap("save")
	_check(gate.measure(gate._short_address(), 12) <= 246 and gate._short_address().ends_with(".example.org:8443"),
			"abridged address lost domain or port")
	_tap("server")
	gate.server_input.text = CUSTOM
	_key(KEY_ENTER, 13)
	_check(gate.endpoint() == CUSTOM and gate._path.is_empty(), "server editor Enter")
	ProjectSettings.set_setting("dusk/rooms/endpoint", DEFAULT)
	gate.begin(false)
	_check(gate.endpoint() == DEFAULT, "session override persisted or project default ignored")
	_tap("internet")
	_tap("server")
	_key(KEY_ESCAPE)
	_check(gate.server_input.visible and not gate.server_input.is_editing(), "first Back should dismiss keyboard")
	_key(KEY_ESCAPE)
	_check(gate.code_input.visible and not gate.server_input.visible and events.is_empty(), "second Back should cancel server edit")

func _profile() -> void:
	# Override the path after begin(false), never read or write friends.cfg.
	var path := "user://room-test-%d-%d.cfg" % [OS.get_process_id(), Time.get_ticks_usec()]
	gate._path = path
	_tap("create")
	_expect(["internet", "Ник", ""])
	var cfg := ConfigFile.new()
	_check(cfg.load(path) == OK and not cfg.has_section_key("rooms", "endpoint"), "project default persisted")
	_tap("server")
	gate.server_input.text = " " + CUSTOM + "/"
	_tap("save")
	gate.code_input.text = "ABC234"
	_tap("join")
	_expect(["internet", "Ник", "ABC234"])
	_tap("nearby")
	_tap("join")
	_expect(["lan", "Ник"])
	_check(cfg.load(path) == OK and cfg.get_value("rooms", "endpoint", "") == CUSTOM, "LAN removed stored endpoint")
	_check(cfg.get_section_keys("rooms") == PackedStringArray(["endpoint"]), "invite persisted to disk")
	_tap("internet")
	_tap("server")
	gate.server_input.text = ""
	_tap("save")
	cfg.clear()
	_check(cfg.load(path) == OK and not cfg.has_section_key("rooms", "endpoint") and gate.endpoint() == DEFAULT,
			"clearing the override did not restore project default")
	gate._path = ""
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func _entry() -> void:
	gate.begin(false)
	gate.input.text = " Ник! "
	gate.code_input.text = ""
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
		_check(not gate.input.visible and not gate.code_input.visible and not gate.server_input.visible, "fields during connection")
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
	await _capture("wifi")
	_tap("internet")
	gate.code_input.text = ""
	await _capture("internet")
	gate.code_input.text = "ABC234"
	gate.internet_error("closed")
	await _capture("error")
	_tap("server")
	await _capture("address")
	gate.server_input.text = "https://" + "a".repeat(57) + ".example.org"
	_tap("save")
	await _capture("long")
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
	_server()
	_profile()
	_entry()
	if not photos.is_empty():
		await _pictures()
	if not failed:
		print("PASS: ", checks, " room access, entry, endpoint, error recovery and privacy checks, touch=", mobile)
	quit(1 if failed else 0)
