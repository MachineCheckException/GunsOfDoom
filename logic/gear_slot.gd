extends "res://logic/arena_canvas.gd"
## One equipment slot. Inventory and permission belong to the match.
## This overlay owns only the initiating pointer until release or cancel.
const Icons = preload("res://logic/gear_icons.gd")
const Gear = Icons.Gear
const Hint = preload("res://logic/device_preview.gd")
const Layout = preload("res://logic/touch_layout.gd")
const NONE := -1
const KEYBOARD := -2
const THROWABLE := [Gear.FRAG,Gear.SMOKE,Gear.FLASH,Gear.FIRE,Gear.KNIFE]
signal used(kind: int)

var kind := 0
var count := 0
var usable := false
var progress := -1.0
var center := Vector2.ZERO
var cancel_area := Rect2()
var _mobile := false
var _touch: Control
var _layout: Layout
var _field: Hint.Devices
var _actor: Hint.Runner
var _marker: Hint
var _view
var _holder := NONE
var _over_cancel := false
var _previewing := false

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	resized.connect(_resize)
	visibility_changed.connect(_visibility)
	_resize()

func bind(mobile: bool, touch_or_layout, view = null) -> void:
	cancel()
	_mobile = mobile
	_touch = touch_or_layout as Control
	_layout = touch_or_layout as Layout
	_view = view
	_resize()

func placement(field: Hint.Devices, actor: Hint.Runner) -> void:
	if _field == field and _actor == actor:
		return
	cancel()
	if is_instance_valid(_marker):
		_marker.queue_free()
	_marker = null
	_field = field
	_actor = actor

func _exit_tree() -> void:
	placement(null,null)

func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT,NOTIFICATION_APPLICATION_PAUSED]:
		cancel()

func _visibility() -> void:
	if not is_visible_in_tree():
		cancel()

func _resize() -> void:
	cancel()
	_layout_slot()
	queue_redraw()

func _layout_slot() -> void:
	if _touch:
		# Saving the HUD editor swaps its draft into the touch panel.
		_layout = _touch.get("touch_layout")
	var shown := kind != 0 and (count > 0 or progress >= 0)
	if _mobile:
		shown = shown and _layout != null and _layout.points.has("gear") and _layout.enabled("gear")
	if visible != shown:
		visible = shown
	if not shown:
		return
	var next := _layout.points.gear as Vector2 if _mobile else Vector2(size.x - 216, size.y - 23)
	if _touch:
		if modulate.a != _touch.modulate.a:
			modulate.a = _touch.modulate.a
	if center != next:
		cancel()
		center = next
		queue_redraw()
	if _mobile:
		var width := 79.0
		var left := center.x - width - 29 if center.x >= _layout.safe.get_center().x else center.x + 29
		var start := Vector2(left,center.y-18).clamp(_layout.safe.position,_layout.safe.end-Vector2(width,36))
		cancel_area = Rect2(start.round(),Vector2(width,36))

func present(item: int, amount := 1, available := true, fraction := -1.0) -> void:
	var next := item if Icons.NAMES.has(item) else 0
	var number := maxi(0,amount) if next else 0
	var fill := snappedf(clampf(fraction,0,1),.01) if fraction >= 0 and next else -1.0
	var ready_now := available and number > 0 and fill < 0
	if next != kind or number != count or not ready_now:
		cancel()
	if next != kind or number != count or ready_now != usable or fill != progress:
		kind = next
		count = number
		usable = ready_now
		progress = fill
		queue_redraw()
	_layout_slot()

func preparing() -> bool:
	return _holder != NONE

func _hide_preview() -> void:
	if is_instance_valid(_marker) and _marker.visible:
		_marker.hide()
		queue_redraw()
	if _previewing:
		if is_instance_valid(_view):
			_view.hide_preview()
		_previewing = false

func cancel() -> void:
	_hide_preview()
	if not preparing():
		return
	_holder = NONE
	_over_cancel = false
	queue_redraw()

func preview(origin: Vector3, dir: Vector3, space: PhysicsDirectSpaceState3D, mask: int) -> void:
	if not preparing() or _over_cancel:
		_hide_preview()
		return
	if kind in [Gear.MINE,Gear.BARRIER] and is_instance_valid(_field) and is_instance_valid(_actor):
		if not is_instance_valid(_marker) or _marker.is_queued_for_deletion():
			_marker = Hint.new()
			_field.add_child(_marker)
		var last := _marker.valid
		var shown := _marker.visible
		_marker.show_at(_field,_actor,kind,dir)
		if shown != _marker.visible or last != _marker.valid:
			queue_redraw()
		return
	if kind not in THROWABLE or not is_instance_valid(_view):
		_hide_preview()
		return
	_view.preview(kind,origin,dir,space,mask)
	_previewing = true

func _take(id: int) -> void:
	if not usable or preparing():
		return
	_holder = id
	_over_cancel = false
	queue_redraw()

func _release(confirmed: bool) -> void:
	var selected := kind
	var commit := confirmed and usable and preparing()
	cancel()
	if commit:
		used.emit(selected)

func handle(event: InputEvent) -> bool:
	if not is_visible_in_tree() or not kind:
		return false
	if event is InputEventKey:
		var code: int = event.physical_keycode if event.physical_keycode else event.keycode
		if code == KEY_ESCAPE and event.pressed and preparing():
			cancel()
			return true
		if code != KEY_X:
			return false
		if not event.echo:
			if event.pressed:
				_take(KEYBOARD)
			elif _holder == KEYBOARD:
				_release(not event.is_canceled())
		return true
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_RIGHT and event.pressed and preparing():
			cancel()
			return true
		return false
	if not _mobile or (not event is InputEventScreenTouch and not event is InputEventScreenDrag):
		return false
	var id: int = event.index
	if event is InputEventScreenTouch and event.pressed and not event.canceled:
		if _layout.hit("gear",event.position):
			_take(id)
			return true
		return false
	if id != _holder:
		return false
	var canceled := cancel_area.has_point(event.position) or not _layout.safe.has_point(event.position)
	if event is InputEventScreenDrag:
		if _over_cancel != canceled:
			_over_cancel = canceled
			if canceled:
				_hide_preview()
			queue_redraw()
	else:
		_release(not canceled and not event.canceled)
	return true

func _badge(p: Vector2) -> void:
	if not is_instance_valid(_marker) or not _marker.visible:
		return
	draw_circle(p,8.5,COAL,true,-1,true)
	if _marker.valid:
		stroke(p,[Vector2(-4,0),Vector2(-1,3),Vector2(4,-3)],Hint.READY,1.8)
	else:
		for n: int in [-1,1]:
			var d := Vector2(3.2,3.2*n)
			draw_line(p-d,p+d,Hint.BLOCKED,1.9,true)

func _draw() -> void:
	if not kind:
		return
	var held := preparing()
	if _mobile:
		Icons.button(self,kind,center,held and not _over_cancel,usable or progress >= 0)
		if progress > 0:
			draw_arc(center,20,-PI*.5,TAU*progress-PI*.5,40,ORANGE,2.4,true)
		if count > 1:
			var badge := center + Vector2(12,12)
			draw_circle(badge,7.3,COAL,true,-1,true)
			caption(badge.x,badge.y,str(count),10,CHALK,MID,true)
		if held:
			_badge(center+Vector2(13,-13))
			draw_rect(cancel_area,DANGER if _over_cancel else COAL)
			draw_rect(cancel_area,DANGER,false,1.3)
			var p := cancel_area.get_center()
			caption(p.x,p.y,"Отмена",13,COAL if _over_cancel else CHALK,MID,true)
		return
	var x := center.x - 14
	var y := center.y
	var box := Rect2(x,y-12,119,24)
	var ink := ORANGE if held else (CHALK if usable else LIGHT)
	cut(box,COAL if held else FIELD)
	keycap(x+14,y,"X",ink)
	Icons.icon(self,kind,Vector2(x+35,y),ink,.84)
	var title: String = Icons.NAMES[kind]
	if count > 1:
		title += " ×%d" % count
	var px := 12
	while px > 8 and measure(title,px,true) > 68:
		px -= 1
	caption(x+78,y,title,px,ink,MID,true)
	if progress > 0:
		draw_rect(Rect2(x+4,y+9,110*progress,2),ORANGE)
	if held:
		_badge(Vector2(x+116,y-10))
		cut(Rect2(x,y-38,119,22),COAL)
		caption(x+59,y-27,"Esc   Отмена",11,CHALK,MID,true)
