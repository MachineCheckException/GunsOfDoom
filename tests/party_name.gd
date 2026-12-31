extends SceneTree
## Push events through the viewport: real LineEdit focus and text submission,
## no user preferences, virtual server, or physical keyboard required.
const Scene = preload("res://scenes/dust_run.tscn")
const Run = preload("res://logic/dust_run.gd")
var client: Run
var label := ""
var events := 0

func _initialize() -> void:
	set_meta("dust_started", true)
	_run.call_deferred()

func _key(k: Key, unicode: int = 0) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = k
	event.keycode = k
	event.unicode = unicode
	event.pressed = true
	root.push_input(event, true)
	event.pressed = false
	root.push_input(event, true)

func _tap(at: Vector2) -> void:
	var event: InputEvent = InputEventScreenTouch.new() if client.mobile else InputEventMouseButton.new()
	if not client.mobile:
		event.button_index = MOUSE_BUTTON_LEFT
	event.position = at
	for pressed in [true, false]:
		event.pressed = pressed
		root.push_input(event, true)

func _run() -> void:
	client = Scene.instantiate()
	client.automated = true
	root.add_child(client)
	client.set_process_input(true)
	client.party.requested.disconnect(client._find_friends)
	client.party.requested.connect(_receive)
	await process_frame
	_tap(client.front.button("play").get_center())
	_tap(client.front.button("friends").get_center())
	await process_frame
	var gate := client.party.gate
	_tap(gate.button("nearby").get_center())
	gate.input.text = ""
	_tap(gate.input.get_rect().get_center())
	await process_frame
	if not gate.input.has_focus() or not gate.input.is_editing():
		printerr("FAIL nickname keyboard focus")
		quit(1)
		return
	_key(KEY_N, 0x041D)
	_key(KEY_I, 0x0438)
	_key(KEY_K, 0x043A)
	_key(KEY_1, 49)
	_key(KEY_2, 50)
	_key(KEY_BACKSPACE)
	_key(KEY_9, 57)
	await process_frame
	_key(KEY_ENTER, 13)
	await process_frame
	if events == 1 and label == "Ник19" and client.mode == Run.Mode.FRIENDS and not gate.input.has_focus():
		print("PASS: nickname focus, Cyrillic, digits, backspace and single submit, touch=", client.mobile)
		quit(0)
	else:
		printerr("FAIL nickname input ", events, " submitted ", label)
		quit(1)

func _receive(nick: String) -> void:
	label = nick
	events += 1
