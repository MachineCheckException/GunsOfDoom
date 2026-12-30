extends "res://tests/party_lobby.gd"
## Published FFA cards can fill seats with bots, including odd counts.
func _run() -> void:
	var view := Control.new()
	root.add_child(view)
	view.add_child(panel)
	panel.action.connect(func(what, args): events.append({"what": what, "args": args}))
	for extent: Vector2 in SIZES:
		view.size = extent
		var state := _fixture(3, 1, true)
		state.rules = Rules.preset(Rules.ROYALE)
		for n in 7:
			panel.update_state(state)
			_check(not panel._teams() and panel._value("limit") == "Один выживший", "wrong goal")
			_check(not panel.button("red").has_area() and not panel.button("bots").has_area(), "team edits")
			_check(panel.button("size").size.y >= 27.99, "seat control")
			_tap("size")
			state.rules.size = 6 + n
			_expect("config", state.rules)
		state = _fixture(9, 1, true)
		state.rules = Rules.preset(Rules.ROYALE)
		panel.update_state(state)
		_tap("size")
		state.rules.size = 9
		_expect("config", state.rules)
		panel.update_state(state)
		_tap("size", true)
		state.rules.size = 12
		_expect("config", state.rules)
		state.you = 2
		panel.update_state(state)
		_check(not panel.button("size").has_area() and panel._value("size") == "12", "guest edits")
		_tap("primary")
		_expect("ready", {"ready": true})
	if not photos.is_empty():
		var game = load("res://scenes/dust_run.tscn").instantiate()
		game.automated = true
		root.add_child(game)
		game.front.hide()
		panel.reparent(game.get_node("Interface"), false)
		panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		view.free()
		var state := _fixture(2, 1, true)
		state.rules = Rules.preset(Rules.ROYALE)
		await _capture("royale", state)
	if not failed:
		print("PASS ROYALE LOBBY checks=", checks, " touch=", mobile)
	quit(1 if failed else 0)
