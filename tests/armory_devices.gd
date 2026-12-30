extends "res://tests/armory_ui.gd"
## Device and shield ids overlap on the wire. Even a tab or inventory change
## during a press must never commit a different item from the one shown.
const Gear = preload("res://logic/ordnance.gd")
const Catalog = preload("res://logic/device_catalog.gd")

var shop := Armory.new()
var bought: Array[int] = []
var checks := 0

func _check(ok: bool, message: String) -> void:
	checks += 1
	super._check(ok, message)

func _at(rect: Rect2) -> Vector2:
	_check(rect.has_area(), "missing shop target")
	return shop._origin + rect.get_center() * shop._scale

func _switch(id: int) -> void:
	_tap(shop.handle, _at(shop.control(id)))

func _choose(kind: int) -> void:
	_tap(shop.handle, _at(shop.device_button(kind)))

func _geometry(host: Control) -> void:
	var all: Array[int] = []
	for kind in range(Gear.FRAG, Gear.BARRIER + 1):
		all.append(kind)
	for extent: Vector2 in [Vector2(420, 240)] + SIZES:
		host.size = extent
		for left in [false, true]:
			shop.left_handed = left
			shop.devices = []
			var first := shop.weapon_button(1)
			var next := shop.control(Armory.NEXT)
			var close := shop.back
			_check(not shop.control(Armory.DEVICES).has_area(), "no devices allowed")
			_key(shop.handle, KEY_TAB)
			_check(not shop._device_tab, "hidden tab shortcut")
			for count in range(1, all.size() + 1):
				shop.devices = all.slice(0, count)
				var buttons: Array[Rect2] = [close, first, shop.control(Armory.WEAPONS), shop.control(Armory.DEVICES)]
				if shop.pages() > 1:
					buttons.append(shop.control(Armory.NEXT))
					buttons.append(shop.control(Armory.PREV))
				_layout(shop.card, buttons)
				_switch(Armory.DEVICES)
				_check(shop._device_tab and not shop.weapon_button(1).has_area(), "device tab")
				_check(not shop.control(Armory.NEXT).has_area(), "pagination hidden")
				buttons = [shop.back, shop.control(Armory.WEAPONS), shop.control(Armory.DEVICES)]
				for kind in shop.devices:
					var box := shop.device_button(kind)
					buttons.append(box)
					_check(shop._target(_at(box)) == Armory.DEVICE_BASE + kind, "unique target")
				_layout(shop.card, buttons)
				_switch(Armory.WEAPONS)
				_check(not shop._device_tab and shop.weapon_button(1) == first, "weapons retained")
			shop.devices = []
			_check(shop.back == close and shop.control(Armory.NEXT) == next, "default layout restored")
	shop.left_handed = false

func _transactions() -> void:
	shop.devices = [Gear.SMOKE, 999, 0, Gear.FRAG, Gear.FRAG]
	_check(shop.devices == [Gear.SMOKE, Gear.FRAG], "unique catalog in server order")
	shop.credits = 500
	_tap(shop.handle, _at(shop.weapon_button(Ballistics.LIGHT_SHIELD)))
	_tap(shop.handle, _at(shop.weapon_button(Ballistics.HEAVY_SHIELD)))
	_check(choices == [Ballistics.LIGHT_SHIELD, Ballistics.HEAVY_SHIELD] and bought.is_empty(), "shield namespace")
	choices.clear()
	shop.armor = 25
	if shop.pages() > 1:
		_switch(Armory.NEXT)
	var page := shop._page
	await _capture("weapons")
	_switch(Armory.DEVICES)
	shop.credits = Catalog.price(Gear.SMOKE)
	await _capture("pair")
	_choose(Gear.FRAG)
	_key(shop.handle, KEY_L)
	_key(shop.handle, KEY_H)
	_key(shop.handle, KEY_9)
	_key(shop.handle, KEY_PAGEDOWN)
	_check(choices.is_empty() and bought.is_empty() and shop._page == page, "locked choices and weapon keys ignored")
	_choose(Gear.SMOKE)
	_check(bought == [Gear.SMOKE] and shop.device == 0 and shop.credits == Catalog.price(Gear.SMOKE), "intent only")
	bought.clear()
	shop.device = Gear.SMOKE
	shop.credits = 300
	_choose(Gear.SMOKE)
	_check(bought.is_empty() and shop._pending == Armory.NONE, "no duplicate")
	var frag := _at(shop.device_button(Gear.FRAG))
	_press(shop.handle, frag, true)
	_key(shop.handle, KEY_TAB)
	_press(shop.handle, _at(shop.device_button(Gear.SMOKE)), false)
	_check(shop._device_tab and shop._pending == Armory.NONE, "drag cannot commit")
	_choose(Gear.FRAG)
	_check(shop._pending == Gear.FRAG + Armory.DEVICE_BASE and bought.is_empty(), "replacement held")
	_check(not shop.control(Armory.WEAPONS).has_area() and not shop.device_button(Gear.FRAG).has_area(), "modal")
	await _capture("swap")
	_switch(Armory.CANCEL)
	_check(shop._pending == Armory.NONE and bought.is_empty(), "cancel")
	_choose(Gear.FRAG)
	var ok := _at(shop.control(Armory.CONFIRM))
	_press(shop.handle, ok, true)
	shop.credits -= 1
	_press(shop.handle, ok, false)
	_check(shop._pending == Armory.NONE and bought.is_empty(), "credit changed")
	_choose(Gear.FRAG)
	_press(shop.handle, ok, true)
	shop.device = 0
	_press(shop.handle, ok, false)
	_check(shop._pending == Armory.NONE and bought.is_empty(), "slot changed")
	shop.device = Gear.SMOKE
	_choose(Gear.FRAG)
	_key(shop.handle, KEY_ESCAPE)
	_check(shop._pending == Armory.NONE and canceled == 0, "back cancels first")
	_key(shop.handle, KEY_2)
	# Repeated identical snapshots must not dismiss a pending confirmation.
	shop.devices = [Gear.SMOKE, Gear.FRAG]
	shop.device = Gear.SMOKE
	shop.credits = 299
	_switch(Armory.CONFIRM)
	_check(bought == [Gear.FRAG] and choices.is_empty(), "commit only requested device")
	bought.clear()
	_switch(Armory.WEAPONS)
	_check(shop._page == page, "restore weapon page")
	_key(shop.handle, KEY_TAB)
	_key(shop.handle, KEY_RIGHT)
	_key(shop.handle, KEY_ENTER)
	_key(shop.handle, KEY_ENTER)
	_check(bought == [Gear.FRAG] and choices.is_empty(), "keyboard replacement")
	bought.clear()
	shop.credits = 0
	shop.free_prices = true
	_key(shop.handle, KEY_KP_2)
	shop.free_prices = false
	shop.free_roam = true
	_choose(Gear.FRAG)
	_check(bought == [Gear.FRAG, Gear.FRAG] and shop._pending == Armory.NONE, "free modes")
	bought.clear()
	shop.devices = [Gear.FRAG, Gear.SMOKE, Gear.FLASH, Gear.MEDKIT]
	await _capture("four")
	shop.devices = [Gear.FRAG, Gear.SMOKE, Gear.FLASH, Gear.MEDKIT, Gear.FIRE, Gear.KNIFE, Gear.MINE, Gear.BARRIER]
	shop.left_handed = true
	await _capture("eight")
	shop.free_roam = false
	shop.credits = 75
	await _capture("prices")
	shop.device = 0
	shop.credits = 500
	for kind in shop.devices:
		_choose(kind)
	_check(bought == shop.devices and choices.is_empty(), "eight individual devices")
	bought.clear()
	shop.device = Gear.SMOKE
	_choose(Gear.FRAG)
	shop.devices = []
	_key(shop.handle, KEY_TAB)
	_check(shop._pending == Armory.NONE and not shop._device_tab and bought.is_empty(), "rules revoked mid purchase")
	shop.devices = [Gear.SMOKE, Gear.FRAG]
	_switch(Armory.DEVICES)
	shop.focus_weapon(Ballistics.PISTOL)
	_check(not shop._device_tab and shop._focus == Ballistics.PISTOL, "open a gun directly")
	_switch(Armory.DEVICES)
	shop.hide()
	shop.show()
	_check(not shop._device_tab, "new visit opens current weapon")
	_key(shop.handle, KEY_ESCAPE)
	_check(canceled == 1, "close")

func _run() -> void:
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	var host := Control.new()
	root.add_child(host)
	host.add_child(shop)
	shop.selected.connect(func(id: int): choices.append(id))
	shop.device_selected.connect(func(kind: int): bought.append(kind))
	shop.canceled.connect(func(): canceled += 1)
	_geometry(host)
	host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await process_frame
	await _transactions()
	host.queue_free()
	await process_frame
	if not failures:
		print("PASS armory devices: %d checks, 1..8 devices, touch=%s" % [checks, mobile])
	quit(1 if failures else 0)
