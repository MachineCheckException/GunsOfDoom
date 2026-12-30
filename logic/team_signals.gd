extends "res://logic/arena_canvas.gd"
## Only the server's objective snapshot can reveal a hostile position.
## Ordinary markers, relay roles and base labels never read enemy movement.
const Mode = preload("res://logic/first_person.gd").Mode
const Rules = preload("res://logic/party_rules.gd")
const Wire = preload("res://logic/objective_wire.gd")
const MAP_FRAME := Rect2(128, 26, 224, 220)
var _run
var _scenario := -1
var _marks := PackedVector3Array()
var _relay := -1
var _until := 0

func _ready() -> void:
	name = "TeamSignals"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hide()
	set_process(false)

func bind(run) -> void:
	_run = run

func reset() -> void:
	_scenario = -1
	_relay = -1
	_until = 0
	set_process(false)
	_marks.clear()
	if _run.mode == Mode.MAP:
		_run.hud.queue_redraw()

func sync() -> void:
	var room: Dictionary = _run.arena.room_state
	_marks.clear()
	_relay = -1
	_until = 0
	_scenario = -1
	if _run.friends and room.get("phase") == Rules.LIVE:
		var status: Dictionary = room.get("objective", {})
		_scenario = Rules.scenario(room.get("rules", {}))
		if _scenario == Rules.RELAY:
			if _run.local_team in [0, 1]:
				_relay = status.get("star" if _run.local_team == 0 else "carrier", -1)
		elif _scenario != Rules.HUNT or status.get("star", -1) >= 0:
			if _scenario == Rules.HUNT:
				_until = status.get("until", 0)
			for mark: Vector3 in status.get("marks", []):
				if mark.is_finite() and mark.length() <= 250.0:
					_marks.append(mark)
				if _scenario == Rules.HUNT or _marks.size() == Wire.SPOTS:
					break
	set_process(_until > 0 and not _marks.is_empty())
	if _run.mode == Mode.MAP:
		_run.hud.queue_redraw()

func _process(_delta: float) -> void:
	if _until and _run.arena._server_tick >= _until:
		_marks.clear()
		_until = 0
		set_process(false)
		if _run.mode == Mode.MAP:
			_run.hud.queue_redraw()

func objectives() -> PackedVector3Array:
	if not _run.online or not _run.friends or (_until and _run.arena._server_tick >= _until):
		return PackedVector3Array()
	if _scenario != Rules.RELAY:
		return _marks
	# Both role ids are public, but only a living ally may be highlighted.
	if _relay >= 0 and _run.local_team in [0, 1]:
		for peer: Dictionary in _run.peers:
			if peer.slot == _relay and peer.team == _run.local_team and peer.hp > 0:
				return PackedVector3Array([_run.runner.position if _relay == _run.local_slot else peer.position])
	return PackedVector3Array()

func _target(hud, center: Vector2, number: int) -> void:
	if _scenario == Rules.RELAY:
		hud.draw_arc(center, 10.0, 0, TAU, 28, COAL, 4)
		hud.draw_arc(center, 10.0, 0, TAU, 28, BLUE, 2)
		return
	hud.draw_circle(center, 9.0, COAL)
	if _scenario == Rules.HUNT:
		hud.draw_arc(center, 5, 0, TAU, 18, DANGER, 1.6)
		for axis in [Vector2.RIGHT, Vector2.UP, Vector2.LEFT, Vector2.DOWN]:
			hud.draw_line(center + axis * 3, center + axis * 8, DANGER, 1.6)
	else:
		hud.draw_arc(center, 7, 0, TAU, 24, ORANGE, 1.5)
		hud.caption(center.x, center.y, str(number), 10, CHALK, MID, true)

func draw_map(hud) -> void:
	var marks := objectives()
	if marks.is_empty():
		return
	var title := "Цели"
	var subtitle := ""
	if _scenario == Rules.HUNT:
		title = "Лидер"
		subtitle = "Последняя засечка"
	elif _scenario == Rules.RELAY:
		title = "Эстафета"
		subtitle = "Вы стреляете" if _relay == _run.local_slot else "Ваш стрелок"
	hud.caption(367, 57, title, 13, CHALK, LEFT, true)
	if not subtitle.is_empty():
		hud.caption(367, 72, subtitle, 10, LIGHT)
	var frame := MAP_FRAME.grow(-4)
	for i in marks.size():
		var point: Vector2 = hud._project(marks[i])
		var distance := roundi(marks[i].distance_to(_run.runner.position))
		var y := (81 if subtitle.is_empty() else 96) + i * 22
		_target(hud, point.clamp(frame.position, frame.end).round(), i + 1)
		_target(hud, Vector2(377, y), i + 1)
		hud.caption(395, y, "%d м" % distance, 12, CHALK)
