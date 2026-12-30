extends "res://logic/arena_canvas.gd"
## First-person view for eliminated room members. The live room, network
## snapshot and interpolated actor must agree before the lens can open.
const Mode = preload("res://logic/first_person.gd").Mode
const Wire = preload("res://logic/net_wire.gd")
const Rules = preload("res://logic/party_rules.gd")
const Labels = preload("res://logic/party_labels.gd")
const Runner = preload("res://logic/runner.gd")
const Actor = preload("res://logic/rival.gd")
const SWIPE := 38.0

var active := false
var camera := Camera3D.new()
var target := -1
var _run
var _actor: Actor
var _life := -1
var _preferred := -1
var _states: Dictionary[int, Dictionary] = {}
var _roster: Dictionary[int, Dictionary] = {}
var _slots: Array[int] = []
var _boxes: Dictionary[String, Rect2] = {}
var _finger := -1
var _held := ""
var _start := Vector2.ZERO
var _name := ""
var _status := ""
var _index := ""
var _summary := ""
var _round_clock := ""

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	resized.connect(_layout)
	camera.name = "Eyes"
	camera.fov = Runner.HIP_FOV
	camera.cull_mask = 0
	add_child(camera)
	process_priority = 10 # After remote interpolation, before rendering.
	set_process(false)
	hide()

func sync(run, eliminated: bool) -> void:
	if run.last_duel.active or not eliminated or not run.friends or not run.online or run.connecting or run.runner.hp > 0 \
			or run.arena.room_state.get("phase") != Rules.LIVE:
		stop()
		return
	if not active:
		_run = run
		active = true
		run.action.dismiss(true)
		_redraw_hud()
		camera.near = run.runner.camera.near
		camera.far = run.runner.camera.far
		camera.make_current()
		_layout()
	# Keep the world closed under pause, settings and the scoreboard. Never
	# fall back to the corpse camera until the player can actually respawn.
	visible = run.mode == Mode.PLAY
	if not visible:
		_cancel()
		_release()
		return
	_collect(run.arena.room_state)
	var room: Dictionary = run.arena.room_state
	var clock := _observer_clock(room, run.local_team)
	if _round_clock != clock:
		_round_clock = clock
		queue_redraw()
	var slot := _preferred
	if not _states.has(slot):
		slot = _slots.front() if not _slots.is_empty() else -1
	_select(slot)
	if target == -1:
		var line := "Красные    %d  :  %d    Жёлтые" % run.team_scores if run.team_mode \
				else "Убийства   %d       Смерти   %d" % [run.kills, run.deaths]
		if Rules.scenario(room.get("rules", {})) == Rules.SURVIVAL:
			line = "Волна %d из 5" % room.objective.stage
		if _summary != line:
			_summary = line
			queue_redraw()

# Use only public information when the selected camera changes. A private
# plant in progress must never be exposed to an observing defender.
static func _observer_clock(room: Dictionary, side: int) -> String:
	var r: Dictionary = room.get("rules", {})
	var seconds: int = room.get("seconds", 0)
	var clock := Rules.clock(seconds)
	if room.has("bracket"):
		return room.objective.title + "    ·    " + clock if seconds else "Пауза  ·  ждём игрока"
	if Rules.scenario(r) == Rules.ROYALE:
		return "Живы %d    ·    %s    ·    %s" % [room.red, room.objective.title, clock]
	if Rules.charge(r) and side in [0, 1]:
		var phase: int = room.get("objective", {}).get("stage", 1)
		var action: String = ["Красные", "Жёлтые"][side] + "  ·  " + Labels.role(room, side)
		if phase == 3 or phase == 4:
			action += "  ·  Заряд"
		return action + "  ·  " + clock
	if Rules.chamber(r):
		return "Один патрон  ·  " + clock
	if Rules.scenario(r) == Rules.SURVIVAL:
		return "Волна %d из 5" % room.objective.stage
	return ""

func stop() -> void:
	if not active:
		return
	_release()
	_cancel()
	_states.clear()
	_slots.clear()
	_roster.clear()
	_preferred = -1
	active = false
	hide()
	if camera.current:
		_run.runner.camera.make_current()
	_redraw_hud()
	_run = null

func _redraw_hud() -> void:
	_run.hud.queue_redraw()
	if _run.mobile:
		_run.touch.release_all()

func _present(row: Dictionary) -> bool:
	return not row.is_empty() and not row.get("left", false) and not row.get("away", false)

func _collect(room: Dictionary) -> void:
	_slots.clear()
	_states.clear()
	_roster.clear()
	var mode: int = room.get("rules", {}).get("mode", -1)
	var local: int = _run.local_slot
	if local < 0 or local >= Wire.TEAM_SLOTS or mode not in [Rules.TEAMS, Rules.FFA]:
		return
	var team := Wire.side(local) if mode == Rules.TEAMS else -1
	var capacity: int = room.rules.get("size", 0)
	if _run.local_team != team or room.get("you", -1) != _run.arena._member \
			or local % Wire.TEAM_SIZE >= capacity or (team < 0 and local >= capacity):
		return
	for row: Dictionary in room.get("players", []):
		if _roster.has(row.slot):
			return
		_roster[row.slot] = row
	var me: Dictionary = _roster.get(local, {})
	if not _present(me) or me.id <= 0 or me.id != room.you:
		return
	var dead := false
	var out: int = room.get("objective", {}).get("out", 0) if Rules.scenario(room.rules) == Rules.ROYALE else 0
	for state: Dictionary in _run.peers:
		var slot: int = state.slot
		if slot == local:
			dead = state.hp <= 0 and state.life == _run.life and state.team == team
			continue
		if state.hp <= 0 or state.team != team or slot < 0 or slot >= Wire.TEAM_SLOTS:
			continue
		# The reliable elimination can arrive before the final movement frame.
		if out & (1 << slot):
			continue
		if slot % Wire.TEAM_SIZE >= capacity or (slot >= capacity if team < 0 else Wire.side(slot) != team):
			continue
		var row: Dictionary = _roster.get(slot, {})
		if not _present(row) or row.id == me.id or (row.id == 0) != state.bot:
			continue
		var actor: Actor = _run.avatars.get(slot)
		if _valid(actor, state):
			_slots.append(slot)
			_states[slot] = state
	if not dead:
		_slots.clear()
		_states.clear()
	_slots.sort()

func _valid(actor: Actor, state: Dictionary) -> bool:
	return is_instance_valid(actor) and not actor.is_queued_for_deletion() and actor.alive \
			and actor.slot == state.slot and actor.team == state.team and actor.life == state.life

func _release() -> void:
	if is_instance_valid(_actor) and _actor.life >= 0 and not _actor.is_queued_for_deletion():
		_actor.show()
	_actor = null
	_life = -1
	camera.cull_mask = 0
	set_process(false)
	if target != -1:
		target = -1
		_cancel()
		queue_redraw()

func _select(slot: int) -> void:
	var actor: Actor = _run.avatars.get(slot)
	if not _states.has(slot) or not _valid(actor, _states[slot]):
		_release()
		return
	var state := _states[slot]
	if _actor != actor or slot != target or _life != state.life:
		_release()
		target = slot
		_preferred = slot
		_actor = actor
		_life = state.life
		_actor.hide()
		# A fresh actor has not necessarily had a render tick yet.
		_pose(state.position + Runner.Peek.offset(state.yaw, state.get("peek", 0)), float(state.crouched), state.yaw, state.pitch)
		camera.cull_mask = _run.runner.camera.cull_mask
		set_process(true)
		queue_redraw()
	var nick: String = _roster[slot].name
	var status := "%d HP   ·   %s" % [state.hp, Runner.Ballistics.weapon_name(state.weapon)]
	var count := "%d / %d" % [_slots.find(target) + 1, _slots.size()]
	if nick != _name or status != _status or count != _index:
		_name = nick
		_status = status
		_index = count
		queue_redraw()

func _process(_delta: float) -> void:
	if not _valid(_actor, _states[target]):
		_release()
		return
	var motion := _actor._remote
	_pose(_actor.global_position + _actor.peek_shift(), _actor._duck, motion.yaw, motion.pitch)

func _pose(feet: Vector3, duck: float, yaw: float, pitch: float) -> void:
	camera.global_position = feet + Vector3.UP * lerpf(Runner.EYE, Runner.LOW_EYE, duck)
	camera.rotation = Vector3(clampf(pitch, -1.55, 1.55), -PI / 2.0 - yaw, 0)

func _choose(key: String) -> void:
	if key == "pause":
		_run.change_mode(Mode.PAUSE)
	elif key == "board":
		# Entering the scoreboard may itself end observation.
		var run = _run
		run.standings()
		if run.arena.room_state.has("bracket"):
			run.party.board.bracket.open()
	elif key in ["prev", "next"] and _slots.size() > 1:
		var step := 1 if key == "next" else -1
		_select(_slots[posmod(_slots.find(target) + step, _slots.size())])

func _cancel() -> void:
	_finger = -1
	_held = ""

func handle(event: InputEvent) -> bool:
	if not active or not visible:
		return false
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode if event.physical_keycode else event.keycode:
			KEY_TAB: _choose("board")
			KEY_ESCAPE: _choose("pause")
			KEY_LEFT, KEY_A, KEY_Q: _choose("prev")
			KEY_RIGHT, KEY_D, KEY_E, KEY_SPACE: _choose("next")
			KEY_M, KEY_F11, KEY_P, KEY_T: return false
	elif event is InputEventMouseButton and event.pressed and not _run.mobile:
		if event.button_index in [MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_WHEEL_UP]:
			_choose("prev")
		elif event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_WHEEL_DOWN]:
			var hit := _hit(event.position) if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED else ""
			_choose("next" if hit.is_empty() else hit)
	elif event is InputEventScreenTouch:
		if event.pressed and not event.canceled and _finger == -1:
			_finger = event.index
			_start = event.position
			_held = _hit(event.position)
			queue_redraw()
		elif _finger == event.index and (event.canceled or not event.pressed):
			var key := _held
			var motion: Vector2 = event.position - _start
			_cancel()
			queue_redraw()
			if not event.canceled:
				if not key.is_empty() and key == _hit(event.position):
					_choose(key)
				elif key.is_empty() and absf(motion.x) >= SWIPE and absf(motion.x) > absf(motion.y) * 1.5:
					_choose("next" if motion.x < 0 else "prev")
	# Consume gameplay controls, including opening the map or placing a ping.
	return true

func _layout() -> void:
	_cancel()
	var area := Rect2(Vector2.ZERO, size)
	if _run and _run.mobile and _run.touch.touch_layout.safe.has_area():
		area = _run.touch.touch_layout.safe
	var width := minf(340.0, area.size.x - 16)
	var x := roundf(area.get_center().x - width / 2.0)
	var y := area.end.y - 58.0
	_boxes["prev"] = Rect2(x, y, 48, 48)
	_boxes["next"] = Rect2(x + width - 48, y, 48, 48)
	_boxes["board"] = Rect2(area.position + Vector2(8, 6), Vector2(82, 36))
	_boxes["pause"] = Rect2(area.end.x - 51, area.position.y + 6, 43, 36)
	queue_redraw()

func button(key: String) -> Rect2:
	if key in ["prev", "next"] and (_slots.size() < 2 or target < 0):
		return Rect2()
	return _boxes.get(key, Rect2())

func _hit(at: Vector2) -> String:
	for key in _boxes:
		if button(key).has_point(at):
			return key
	return ""

func _draw() -> void:
	if not active:
		return
	var left := _boxes.prev
	var right := _boxes.next
	var cx := (left.end.x + right.position.x) * 0.5
	if target < 0:
		draw_rect(Rect2(Vector2.ZERO, size), COAL)
		var title := "Союзников не осталось" if _run.team_mode else "Нет живых игроков"
		caption(cx, size.y * 0.5 - 27, title, 19, CHALK, MID, true)
		caption(cx, size.y * 0.5, _summary, 15, ORANGE, MID, true)
		var waiting := _round_clock if not _round_clock.is_empty() else "Ждём итогов раунда"
		caption(cx, size.y * 0.5 + 25, waiting, 13, LIGHT, MID)
	var board := _boxes.board
	var pause := _boxes.pause
	draw_rect(board, PRESSED if _held == "board" else FIELD)
	var room: Dictionary = _run.arena.room_state
	var cup := room.has("bracket")
	caption(board.get_center().x, board.get_center().y, "Сетка" if cup else "Таблица", 13, CHALK, MID, true)
	draw_rect(pause, PRESSED if _held == "pause" else FIELD)
	for signum: int in [-1, 1]:
		draw_rect(Rect2(pause.get_center() + Vector2(signum * 4 - 2, -7), Vector2(4, 14)), CHALK)
	if target < 0:
		return
	var text := "Наблюдение    " + _index
	if not _round_clock.is_empty():
		text = _round_clock
	var available := 2 * minf(cx - board.end.x, pause.position.x - cx) - 4
	var font_size := 13
	while font_size > 9 and measure(text, font_size, true) + 28 > available:
		font_size -= 1
	var width := measure(text, font_size, true) + 28
	draw_rect(Rect2(cx - width * 0.5, board.position.y, width, 28), FIELD)
	caption(cx, board.position.y + 14, text, font_size, CHALK, MID, true)
	var info := Rect2(left.end.x + 3, left.position.y, right.position.x - left.end.x - 6, left.size.y)
	draw_rect(info, Color("13171bed"))
	var px := 17
	while px > 10 and measure(_name, px, true) > info.size.x - 12:
		px -= 1
	caption(cx, info.position.y + 15, _name, px, CHALK, MID, true)
	caption(cx, info.position.y + 34, _status, 12, ORANGE, MID, true)
	if _slots.size() > 1:
		for key: String in ["prev", "next"]:
			var box := button(key)
			var dx := 4 if key == "prev" else -4
			draw_rect(box, PRESSED if key == _held else Color("1e2329ed"))
			stroke(box.get_center(), PackedVector2Array([Vector2(dx,-8), Vector2(-dx,0), Vector2(dx,8)]), CHALK, 2.5)
		var hint := "Смахните в сторону" if _run.mobile else "Колесо мыши или клавиши A и D"
		caption(cx, info.position.y - 11, hint, 11, CHALK, MID, true, true)
