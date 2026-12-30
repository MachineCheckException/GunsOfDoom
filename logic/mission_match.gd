extends "res://logic/match_variant.gd"
## Two runners, one fuse and two independent breakers. The checkpoint belongs
## to this round only. A new match always starts with the intake unpowered.
const Deck = Layout.Intake
enum Stage { FUSE, RELAY, EXIT }
const LIMIT := 4 * 60 * HZ
const ATTEMPTS := 3
const RETRY := 3 * HZ
const SYNC := 2 * HZ
const REACH := 1.4
const TITLE := ["Затвор", "Два пульта", "Выход"]
const DETAILS := ["Вода прибывает. Найдите предохранитель",
	"Включите оба пульта одновременно",
	"Точка сохранена. Вместе к выходу"]
var attempts := ATTEMPTS
var _deadline := 0
var _retry_at := 0
var _pause_left := 0
var _paused := false
var _online := false
var _interrupted := false
var _ray := PhysicsRayQueryParameters3D.new()

func begin() -> void:
	custom_clock = true
	custom_score = true
	own_departures = true
	room.ground.enabled = false
	_ray.collision_mask = Layout.mask(Layout.SPILLWAY)
	_deadline = room.tick + LIMIT
	# A series of disconnects must not keep an unattended match open.
	_pause_left = room.RETURN_MS * HZ / 1000
	status = {"stage": Stage.FUSE, "points": {0: 0, 1: 0}, "progress": 0, "total": SYNC,
			"marks": [Deck.FUSE], "frozen": 0}

func joined() -> void:
	_paused = not room.reservations.is_empty()
	_guards()
	_report(false)

func spawn(f) -> bool:
	f.body.world_mask(_ray.collision_mask)
	if f.bot:
		var i: int = f.slot - Wire.TEAM_SIZE
		var point: Vector3 = Deck.POSTS[i]
		var face: Vector3 = Deck.LOOK[i] - point
		room._start_life(f, 2 + i % 2, point, atan2(face.z, face.x))
	else:
		var posts := Deck.CHECKPOINT if _online else Deck.START
		room._start_life(f, f.slot, posts[f.slot], 0.0)
	return true

func kit(f) -> bool:
	if not f.bot:
		return false
	f.body.equip_fixed(Guns.PISTOL, false)
	f.body.movement_scale = .75
	return true

func _guards() -> void:
	for i in range(2 if _online else 0, Deck.POSTS.size()):
		var slot: int = Wire.TEAM_SIZE + i
		room._create_fighter(-1 - slot, slot)
		room.bot_order(slot, Deck.POSTS[i], 60, float(LIMIT) / HZ, &"hold", Deck.LOOK[i])
	room._invalidate_contacts()

func _retire(reset: bool) -> void:
	# A shot iterates a stable fighter list. Remove actors only between ticks.
	for f in room.fighters.values():
		if f.bot and (reset or f.eliminated):
			room._detach_fighter(f)
			f.body.queue_free()

func _restart() -> void:
	_retry_at = 0
	_retire(true)
	if not _online:
		status.stage = Stage.FUSE
		status.points = {0: 0, 1: 0}
	for f in room.fighters.values():
		f.respawn_bonus = false
		room._spawn(f)
	_guards()
	_report()

func frozen(_f) -> bool:
	return done or _paused or _retry_at > 0

func vulnerable(f) -> bool:
	return not frozen(f) and not f.eliminated

func _stop_controls() -> void:
	status.progress = 0
	for f in room.fighters.values():
		if not f.bot:
			release(f)
	room._invalidate_contacts()

func disconnected(_f) -> void:
	if done:
		return
	_paused = true
	_stop_controls()
	_report(false)

func leave(_f, _member: Dictionary) -> void:
	if not done:
		_end(-1, "Напарник вышел. Задание отменено")

func struck(_attacker, victim, _amount: int) -> void:
	if not victim.bot:
		_interrupted = true

func death(victim, _attacker) -> void:
	victim.eliminated = true
	victim.respawn = 0
	if victim.bot or frozen(victim):
		return
	attempts -= 1
	_stop_controls()
	if attempts == 0:
		_end(1, "У отряда закончились попытки")
		return
	_retry_at = room.tick + RETRY
	_report()

func _end(side: int, reason: String) -> void:
	finish(side, reason)
	status.title = "Вышли" if side == 0 else ("Отмена" if side < 0 else "Потеряны")
	status.detail = ""
	status.marks = []
	status.until = 0
	status.frozen = 0
	status.progress = 0
	room.scores[1] = attempts

func before() -> void:
	if _paused and room.reservations.is_empty():
		_paused = false
		_stop_controls()
		_report()
	if _paused and _pause_left > 0:
		_pause_left -= 1
		_deadline += 1
		if _retry_at:
			_retry_at += 1
	room._seconds = maxi(0, ceili(float(_deadline - room.tick) / HZ))
	if room.tick >= _deadline:
		_end(1, "Затвор затоплен. Время вышло")
	elif not _paused and _retry_at and room.tick >= _retry_at:
		_restart()

func _near(f, at: Vector3, reach: float) -> bool:
	if f.body.hp <= 0 or f.body.mantle.remaining or absf(f.body.position.y - at.y) > 0.4 \
			or f.body.position.distance_squared_to(at) > reach * reach:
		return false
	_ray.from = f.body.eye()
	_ray.to = at + Vector3.UP * .9
	return room._space.intersect_ray(_ray).is_empty()

func _sync(left, right) -> void:
	var ready: bool = not _interrupted and interacting(left) and interacting(right) \
			and not left.body.reload_ticks and not right.body.reload_ticks
	# The two seats are interchangeable, but one station cannot count twice.
	if ready:
		ready = (_near(left, Deck.SWITCHES[0], REACH) and _near(right, Deck.SWITCHES[1], REACH)) \
				or (_near(left, Deck.SWITCHES[1], REACH) and _near(right, Deck.SWITCHES[0], REACH))
	if not ready:
		if status.progress:
			status.progress = 0
			_report()
		return
	status.progress += 1
	if status.progress >= SYNC:
		_online = true
		status.stage = Stage.EXIT
		for f in [left, right]:
			status.points[f.slot] += 1
			f.body.hp = 100
			f.contributors = 0
		_stop_controls()
		_report()
	elif status.progress == 1 or status.progress % 7 == 0:
		_report()

func after() -> void:
	_retire(false)
	if frozen(null):
		return
	var left = by_slot(0)
	var right = by_slot(1)
	match status.stage:
		Stage.FUSE:
			for f in [left, right]:
				if _near(f, Deck.FUSE, 1.1):
					status.points[f.slot] += 1
					status.stage = Stage.RELAY
					_stop_controls()
					_report()
					break
		Stage.RELAY:
			_sync(left, right)
		Stage.EXIT:
			if _near(left, Deck.PAD, 1.55) and _near(right, Deck.PAD, 1.55):
				status.points[0] += 1
				status.points[1] += 1
				_end(0, "Второй контур включён. Оба вышли")
	_interrupted = false

func _report(notify := true) -> void:
	var stage: int = status.stage
	room.scores[0] = stage + 1
	room.scores[1] = attempts
	status.title = TITLE[stage]
	status.detail = DETAILS[stage]
	status.frozen = 3 if frozen(null) else 0
	status.until = _retry_at if _retry_at else _deadline
	status.marks = [[Deck.FUSE], Deck.SWITCHES, [Deck.PAD]][stage]
	if _paused:
		status.title = "Пауза"
		status.detail = "Ждём подключения напарника"
	elif _retry_at:
		status.title = "Повтор"
		status.detail = "Возврат к пультам" if _online else "Возврат ко входу"
	elif stage == Stage.RELAY and status.progress:
		status.detail = "Удерживайте пульты вместе"
	if notify:
		publish()
