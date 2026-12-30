extends "res://logic/match_variant.gd"
## Award one second of control per team, regardless of the number standing
## inside. Keep fractions per side so a defender can't inherit enemy time.
const RADIUS := 3.2
const STEP_HEIGHT := 1.65
const PERIOD := 45 * HZ
const PREVIEW := 5 * HZ
const EXTRA := 20 * HZ
const TARGET := 90
const TITLES := ["В ЦЕНТР", "КРАСНЫЕ", "ЖЁЛТЫЕ", "СПОР"]
var sites: Array[Vector3] = []
var index := 0
var rotate_at := 0
var stop_at := 0
var overtime := false
var movement := false
var control: Array[int] = [0, 0]
var participation := {}
var last_stage := -1
var next_order := 0
var _alone := 0

func begin() -> void:
	custom_clock = true
	custom_score = true
	var plan := Layout.objectives(room.layout.arena)
	movement = Rules.scenario(room.rules) == Rules.MOVING
	sites = [plan.center, plan.a, plan.b]
	rotate_at = room.start_tick + PERIOD
	stop_at = room.start_tick + room.rules.minutes * 60 * HZ
	status = {"title": "НА ТОЧКУ", "stage": 0, "detail": "Удерживайте круг · до 90 очков",
			"marks": [sites[0]], "points": {}, "until": rotate_at if movement else stop_at}

func joined() -> void:
	for f in room.fighters.values():
		status.points[f.slot] = 0

func leave(f, _member: Dictionary) -> void:
	participation.erase(f.slot)
	status.points[f.slot] = 0

func before() -> void:
	if movement and not overtime:
		if room.tick >= rotate_at and room.tick < stop_at:
			index = (index + 1) % sites.size()
			status.marks = [sites[index]]
			rotate_at += PERIOD
			status.until = mini(stop_at, rotate_at)
			next_order = 0
			last_stage = -1
		elif rotate_at < stop_at and room.tick >= rotate_at - PREVIEW and status.marks.size() == 1:
			status.marks.append(sites[(index + 1) % sites.size()])
			last_stage = -1
	if room.tick >= next_order:
		for team in 2:
			tactics.point(team, sites[index])
		next_order = room.tick + HZ / 2

static func inside(feet: Vector3, center: Vector3) -> bool:
	var offset := feet - center
	return absf(offset.y) <= STEP_HEIGHT and offset.x * offset.x + offset.z * offset.z <= RADIUS * RADIUS

func after() -> void:
	var present := 0
	var members := 0
	for f in room.fighters.values():
		if (f.bot or f.id > 0) and f.body.hp > 0 and not f.eliminated and inside(f.body.position, sites[index]):
			present |= 1 << f.team
			members |= 1 << f.slot
	if present in [1, 2]:
		var team := present - 1
		control[team] += 1
		for f in room.fighters.values():
			if members & (1 << f.slot):
				var time: int = participation.get(f.slot, 0) + 1
				participation[f.slot] = time % HZ
				if time == HZ:
					status.points[f.slot] = status.points.get(f.slot, 0) + 1
		if control[team] == HZ:
			control[team] = 0
			room.scores[team] += 1
			publish()
			if room.scores[team] >= TARGET:
				finish(team, "90 секунд контроля")
				return
	if room.tick >= stop_at and not overtime and present == 3:
		overtime = true
		stop_at = room.tick + EXTRA
		status.until = stop_at
		last_stage = -1
	if overtime:
		_alone = 0 if present == 3 else _alone + 1
	room._seconds = ceili(maxi(0, stop_at - room.tick) / float(HZ))
	if room.tick >= stop_at or _alone >= HZ:
		finish(room._leader(), "Дополнительное время" if overtime else "По времени удержания")
		return
	if last_stage != present:
		last_stage = present
		status.stage = present
		status.title = "ОВЕРТАЙМ" if overtime else TITLES[present]
		if status.marks.size() == 2:
			status.detail = "Скоро смена · смотрите 2"
		elif overtime:
			status.detail = "Вытесните соперника из круга"
		elif present == 3:
			status.detail = "Обе команды в круге · счёт стоит"
		else:
			status.detail = "Без противника в круге · +1/с"
		publish()
