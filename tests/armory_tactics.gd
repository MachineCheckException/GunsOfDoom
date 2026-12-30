extends "res://tests/armory_pages.gd"
## Switch the card contents in place, keeping the visible buttons and quotes.
const Gear = preload("res://logic/ordnance.gd")

func _copy() -> void:
	var unique := {}
	_check(Armory.TACTICS.size() == Armory.PROFILES.size(), "every thumbnail needs a counter")
	for title: String in Armory.TACTICS:
		var entry: Array = Armory.TACTICS[title]
		_check(entry.size() == 3 and entry[0].ends_with(" м"), "missing distance " + title)
		_check(panel.measure(entry[0],12,true) <= 66, "distance too wide " + title)
		for index in [1,2]:
			_check(not entry[index].is_empty() and panel.measure(entry[index],9) <= 66, "advice too wide " + title)
		var hint: String = entry[1] + " " + entry[2]
		_check(not unique.has(hint), "repeated advice " + title)
		unique[hint] = true
	for which in range(1,Guns.WEAPON_COUNT + 1):
		_check(Armory.TACTICS.has(Guns.weapon_name(which)), "missing weapon " + str(which))
		var cost := Guns.price(which)
		if cost > 0:
			panel.credits = cost - 1
			_check(not panel._available(which), "below quote")
			panel.credits = cost
			_check(panel._available(which), "exact quote")
	panel.credits = 400

func _pages() -> void:
	_copy()
	panel.devices = [Gear.FRAG, Gear.SMOKE]
	for extent: Vector2 in SIZES:
		view.size = extent
		for left in [false, true]:
			panel.left_handed = left
			panel.focus_weapon(1)
			for page in panel.pages():
				var first := panel._first()
				var original := _box(first)
				var targets := [Armory.DETAILS, Armory.WEAPONS, Armory.DEVICES, Armory.CLOSE, Guns.LIGHT_SHIELD, Guns.HEAVY_SHIELD]
				if panel.pages() > 1:
					targets.append_array([Armory.PREV,Armory.NEXT])
				for id in range(first,first+panel._count()):
					targets.append(id)
				_geometry(targets)
				_check(not panel._numbers, "tactics visible first")
				_tap(Armory.DETAILS)
				_check(panel._numbers and selected.is_empty() and panel._pending == Armory.NONE, "toggle spent points")
				_check(_box(first) == original and panel._page == page, "toggle moved cards")
				panel.focus_weapon(first)
				_key(KEY_I)
				_check(not panel._numbers and panel._focus == first, "hotkey lost focus")
				_key(KEY_ENTER)
				_check(selected == [first], "hotkey changed selection")
				selected.clear()
				if panel.pages() > 1:
					_key(KEY_BRACKETRIGHT)
	view.size = root.get_visible_rect().size
	panel.left_handed = false

func _navigation() -> void:
	panel.focus_weapon(1)
	var toggle := _box(Armory.DETAILS).get_center()
	_pointer(toggle,true)
	_key(KEY_I)
	_pointer(toggle,false,true)
	_check(not panel._numbers and selected.is_empty(), "canceled press")
	_pointer(_box(1).get_center(),true)
	_pointer(toggle,false)
	_check(not panel._numbers and selected.is_empty(), "drag off weapon")
	_pointer(toggle,true)
	_pointer(_box(1).get_center(),false)
	_check(not panel._numbers and selected.is_empty(), "drag onto weapon")
	_key(KEY_I)
	_key(KEY_TAB)
	_check(panel._device_tab and not panel.control(Armory.DETAILS).has_area(), "unexpected gadget toggle")
	_key(KEY_I)
	_key(KEY_TAB)
	_check(panel._numbers, "gadget shortcut leaked")
	_key(KEY_I)

func _slots() -> void:
	panel.owned_mask = Guns.STARTER_MASK | 1
	panel.single_primary = true
	panel.focus_weapon(3)
	_tap(3)
	_check(panel._pending == 3 and not panel.control(Armory.DETAILS).has_area(), "toggle during confirmation")
	_key(KEY_I)
	_check(not panel._numbers and selected.is_empty() and panel._pending == 3, "confirmation bypass")
	_tap(Armory.CANCEL)
	_tap(Armory.DETAILS)
	_tap(3)
	_tap(Armory.CONFIRM)
	_check(selected == [3] and panel.credits == 400 and panel.owned_mask == Guns.STARTER_MASK | 1, "wrong replacement")
	selected.clear()
	_tap(Armory.DETAILS)
	panel.allowed_mask = Guns.SHOP_MASK
	panel.owned_mask = Guns.STARTER_MASK | Guns.BLADE_MASK
	panel.armor = 25
	panel.single_primary = false

func _pictures() -> void:
	panel.focus_weapon(1)
	for page in panel.pages():
		await _capture("tips-%d" % (page+1))
		_tap(Armory.DETAILS)
		await _capture("stats-%d" % (page+1))
		_key(KEY_I)
		_key(KEY_BRACKETRIGHT)
	panel.left_handed = true
	panel.credits = 175
	await _capture("short")
	panel.credits = 400
	panel.single_primary = true
	panel.owned_mask |= 1
	panel.current_weapon = 1
	await _capture("replace")
	panel.free_prices = true
	await _capture("practice")
