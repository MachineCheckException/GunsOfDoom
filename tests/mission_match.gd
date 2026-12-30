extends SceneTree
## Deterministic phase and failure cases. test_mission.py covers movement,
## combat, both controls and the return handshake through actual ENet peers.
const Room = preload("res://logic/party_match.gd")
const Rules = Room.Rules
const Wire = Room.Wire
const Packet = preload("res://logic/party_wire.gd")
const Frame = preload("res://logic/net_frame.gd")
const Mission = preload("res://logic/mission_match.gd")
const Deck = Mission.Deck
const DT := 1.0 / Wire.HZ
var room := Room.new()
var mode: Mission
var checks := 0
var failures := 0
var scene := 0
var states := 0
var left: Room.Fighter
var right: Room.Fighter

func _initialize() -> void:
	root.add_child(room)

func _check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		if failures < 20:
			printerr("FAIL mission ",scene," tick=",room.tick," ",why)

func _step(count := 1) -> void:
	for i in count:
		room.tick += 1
		room.step(DT)

func _state() -> Dictionary:
	var parts := Packet.packets(room.state())
	_check(parts.size() == 1, "fragmentation")
	# A reserved host is still the host, but cannot receive packets.
	var viewer := room.host
	for peer in room.members:
		if peer > 0:
			viewer = room.members[peer].id
			break
	var shown := Packet.state(parts[0], viewer)
	_check(shown.has("objective") and shown.objective.stage == mode.status.stage, "status missing")
	_check(shown.players.size() == 2 and shown.objective.marks == mode.status.marks, "roster or marks")
	if room.phase == Rules.LIVE:
		var team := room.fighters.values()
		var raw := Wire.state(room.tick, team, room.scores)
		var compact := Frame.encode(room.tick, team, room.scores)
		_check(Wire.players(raw, true).size() == team.size(), "invalid player states")
		_check(Frame.players(compact, true).size() == team.size(), "invalid compact states")
	states += 1
	return shown

func _start() -> void:
	room.set_smoke_test(func(_a: Vector3, _b: Vector3) -> bool: return true)
	for peer in room.members.keys():
		room.depart(peer)
	room._rng.seed = 713415
	var rules := Rules.preset(Rules.MISSION)
	_check(Rules.valid(rules) and Rules.capacity(rules) == 2 and Rules.minimum(rules) == 2, "card")
	_check(Rules.co_op(rules) and Rules.arena(rules) == Room.Layout.SPILLWAY, "arena choice")
	_check(not Rules.shop_enabled(rules) and Rules.fixed_weapon(rules) == 1, "fixed PULSE")
	var invalid := Rules.defaults()
	invalid.arena = Room.Layout.SPILLWAY
	_check(not Rules.valid(invalid) and Rules.poll_arenas(rules).is_empty(), "ordinary arena")
	_check(room.admit(100, "Первый") == 1, "host")
	_check(room.act(100, "config", rules).is_empty(), "configure")
	_check(not room.act(100, "start", {}).is_empty(), "start alone")
	_check(room.admit(101, "Второй") == 2 and room.admit(102, "Лишний") == 0, "capacity")
	_check(not room.act(101, "team", {"team": 1}).is_empty(), "switch side")
	_check(room.act(101, "ready", {"ready": true}).is_empty(), "ready")
	_check(room.act(100, "start", {}).is_empty(), "start")
	_step(Room.COUNTDOWN_TICKS)
	mode = room.variant
	left = room.fighters[100]
	right = room.fighters[101]
	_check(room.devices == null and room.phase == Rules.LIVE, "unexpected shopping")
	_check(room.fighters.size() == 6 and room.layout.arena == Room.Layout.SPILLWAY, "guards")
	for f in [left, right]:
		_check(f.team == 0 and not f.bot and f.body.weapon == 1 and f.body.hp == 100, "kit")
		_check(f.body.position.distance_to(Deck.START[f.slot]) < .02, "start position")
	for f in room.fighters.values():
		_check(f.body.collision_mask == Room.Layout.mask(Room.Layout.SPILLWAY), "wrong floor")
	var state := _state()
	_check(state.objective.marks == [Deck.FUSE] and state.yellow == Mission.ATTEMPTS and state.red == 1,
			"phase one")
	_check(state.seconds == Mission.LIMIT / Mission.HZ, "clock")

func _fuse() -> void:
	left.body.position = Deck.FUSE
	_step()
	_check(_state().objective.marks == Deck.SWITCHES and mode.status.points[0] == 1, "no fuse")
	left.body.position = Deck.SWITCHES[1]
	right.body.position = Deck.SWITCHES[0]

func _press(both := true) -> void:
	mode.press(left, both)
	mode.press(right, both)

func _on() -> void:
	_press()
	_step(Mission.SYNC - 1)
	_check(_state().objective.progress == Mission.SYNC - 1 and not mode._online, "short breaker hold")
	_step()
	_check(_state().objective.marks == [Deck.PAD] and mode._online, "checkpoint")
	_check(left.body.hp == 100 and right.body.hp == 100, "hospital")
	_check(not mode.interacting(left) and not mode.interacting(right), "sticky control")

func _finish() -> void:
	left.body.position = Deck.PAD + Vector3.RIGHT * .55
	_step()
	_check(room.phase == Rules.LIVE, "escaped alone")
	right.body.position = Deck.PAD + Vector3.LEFT * .55
	_step()
	var end := _state()
	_check(end.phase == Rules.RESULTS and end.winner == 0 and not end.objective.reason.is_empty(), "finish")
	_check(room.layout.arena == Room.Layout.FULL and room.fighters.is_empty(), "cleanup")

func _hit(target: Room.Fighter, amount := 1000) -> void:
	var guard: Room.Fighter = mode.by_slot(Wire.TEAM_SIZE + 3)
	room._apply_hit(guard, target, amount, 0, guard.body.eye())

func _sync() -> void:
	_start()
	left.body.position = Deck.PAD
	right.body.position = Deck.PAD
	_press()
	_step(2)
	_check(not mode._online and not mode.status.progress and not mode.done, "skipped fuse")
	_press(false)
	_fuse()
	mode.press(left, true)
	_step(Mission.SYNC)
	_check(not mode.status.progress, "one breaker")
	right.body.position = left.body.position
	_press()
	_step(Mission.SYNC)
	_check(not mode.status.progress, "sharing a breaker")
	right.body.position = Deck.SWITCHES[0]
	_step(25)
	_check(mode.status.progress == 25, "no hold")
	_hit(left, 1)
	_step()
	_check(not mode.status.progress and left.body.hp < 100, "damage")
	_step(23)
	right.body.position = Vector3.ZERO
	_step()
	_check(not mode.status.progress, "walked away")
	right.body.position = Deck.SWITCHES[0]
	_step(15)
	mode.press(left, false)
	_step()
	_check(not mode.status.progress, "release")
	_press(false)
	mode.remote_press(left, true)
	mode.remote_press(right, true)
	_step(Mission.HZ)
	_check(not mode.status.progress and not mode.interacting(left), "expired HOLD")
	_press(false)
	_on()
	_finish()
	var state := _state()
	_check(state.objective.points[0] == 3 and state.objective.points[1] == 2, "credit")
	_check(room.act(101, "again", {}).is_empty() and room.act(100, "again", {}).is_empty(), "rematch")
	_step(Room.COUNTDOWN_TICKS)
	mode = room.variant
	_check(_state().objective.stage == Mission.Stage.FUSE and not mode._online, "retained checkpoint")

func _retry(stage: int) -> void:
	_start()
	if stage >= 1:
		_fuse()
	if stage == 2:
		_on()
	var life := left.life
	var partner_life := right.life
	var pos := right.body.position
	var guard: Room.Fighter = mode.by_slot(Wire.TEAM_SIZE)
	room._apply_hit(left, guard, 500, 0, left.body.eye())
	_step()
	_check(room.fighters.size() == 5 and left.kills == 1, "guard removal")
	_hit(left)
	_step(Mission.RETRY - 1)
	var frozen := _state()
	_check(frozen.objective.frozen == 3 and frozen.yellow == Mission.ATTEMPTS - 1, "both retry")
	_hit(right)
	_check(right.body.hp == 100 and right.body.position == pos and left.body.hp == 0, "incomplete retry")
	_step()
	var shown := _state()
	_check(not shown.objective.frozen and left.life != life and right.life != partner_life, "new lives")
	_check(left.body.hp == 100 and right.body.hp == 100 and left.deaths == 1 and right.deaths == 0,
			"retry health or stats")
	_check(room.fighters.size() == (4 if stage == 2 else 6), "guard count")
	for f in [left, right]:
		var place: Vector3 = (Deck.CHECKPOINT if stage == 2 else Deck.START)[f.slot]
		_check(f.body.position.distance_to(place) < .02, "wrong retry position")
	if stage == 2:
		_check(shown.objective.stage == Mission.Stage.EXIT and shown.objective.points[0] == 2, "forgot relay")
	else:
		_check(shown.objective.stage == Mission.Stage.FUSE and not shown.objective.points[0], "kept fuse")
		_fuse()
		_on()
	_finish()

func _loss() -> void:
	_start()
	for n in Mission.ATTEMPTS:
		_hit(right)
		_step(Mission.RETRY)
	_check(room.phase == Rules.RESULTS and _state().winner == 1, "attempt limit")
	_start()
	room.tick = mode._deadline - 2
	_step()
	_check(_state().seconds == 1, "deadline")
	_step()
	_check(_state().winner == 1 and room.phase == Rules.RESULTS, "timeout")

func _break() -> void:
	_start()
	_fuse()
	_press()
	_step(Mission.SYNC - 2)
	var limit := mode._deadline
	var reserved := room.suspend(100, 1000)
	var life := left.life
	_step(98)
	var view := _state()
	_check(view.host == room.host and view.you != room.host, "guest sees reserved leader")
	_check(view.objective.frozen == 3 and not view.objective.progress and mode._deadline == limit + 98,
			"missing pause")
	_hit(right)
	_check(right.body.hp == 100 and room.reclaim(reserved, 105, 2500), "rejoin")
	_step(4)
	_check(_state().objective.frozen == 0 and room.fighters[105] == left and left.life == life,
			"new controller")
	_press(false)
	_on()
	_hit(left)
	_step(12)
	reserved = room.suspend(101, 2600)
	_step(150)
	_check(mode._retry_at - room.tick == Mission.RETRY - 12, "skipped retry")
	_check(room.reclaim(reserved, 106, 5500), "reclaim during retry")
	_step(Mission.RETRY - 12)
	_check(_state().objective.stage == Mission.Stage.EXIT and left.life != life, "checkpoint reset")
	_finish()

func _departure() -> void:
	_start()
	room.depart(100)
	var result := _state()
	_check(result.winner == -1 and result.reason == Rules.LEFT and result.players[1].left, "partner left")
	_start()
	var reserved := room.suspend(101, 1200)
	_step()
	room.expire_reservations(1200 + Room.RETURN_MS)
	_check(room.reservations.is_empty() and _state().winner == -1 and room.phase == Rules.RESULTS,
			"reservation expiry")
	_start()
	reserved = room.suspend(101, 1200)
	mode._pause_left = 3
	var deadline := mode._deadline
	_step(20)
	_check(mode._deadline == deadline + 3 and mode._paused, "endless pause")
	room.tick = mode._deadline
	_step()
	_check(_state().winner == 1 and room.phase == Rules.RESULTS, "idle room")

func _physics_process(_dt: float) -> bool:
	if room.get_physics_process_delta_time() <= 0.0:
		return false
	scene += 1
	match scene:
		1: _sync()
		2, 3, 4: _retry(scene - 2)
		5: _loss()
		6: _break()
		7: _departure()
		_:
			if not failures:
				print("PASS MISSION checks=",checks," states=",states)
			quit(1 if failures else 0)
	return false
