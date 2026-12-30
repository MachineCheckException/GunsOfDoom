extends RefCounted
## One instrumented target. Firearms consume a round in Runner, then the
## range tracks one shot and the exact number of pellet contacts separately.
const Wood = preload("res://logic/wood_panel.gd")
const Gear = preload("res://logic/ordnance.gd")
const Data = preload("res://logic/arena_range.gd")
const Runner = preload("res://logic/runner.gd")
const Rules = preload("res://logic/ballistics.gd")
const Zones = preload("res://logic/hit_zones.gd")
signal impact(amount: int, zone: int, shield: int, lethal: bool)
signal puncture(local: Vector3, normal: Vector3, opening: bool)
signal changed
const THROWABLE := [Gear.FRAG,Gear.SMOKE,Gear.FLASH,Gear.FIRE,Gear.KNIFE]

class GearReport:
	var throws := 0
	var last := 0
	var damage := 0
	var kills := 0
	var flash_ticks := 0

class Report:
	var gear := GearReport.new()
	var shots := 0
	var hits := 0
	var pellets := 0
	var contacts := 0
	var zones := Vector3i.ZERO
	var opening_shots := 0
	var opening_hits := 0
	var current_streak := 0
	var best_streak := 0
	var damage := 0
	var kills := 0
	var last_rounds := 0
	var last_misses := 0
	var last_ttk := -1.0
	var last_time := -1.0
	var last_damage := 0
	var last_zone := -1

	func accuracy() -> int:
		return 0 if shots == 0 else roundi(100.0 * hits / shots)

var weapon := 1
var metres := Data.DEFAULT_DISTANCE
var shield := 0
var moving := false
var wood := false
var target := Vector3(0, 0, -Data.DEFAULT_DISTANCE)
var report := Report.new()
var hp := 100
var armor := 0
var burst := 0
var elapsed := 0.0
var ordnance := Gear.new()
var observer := Vector4.ZERO
var looking := Vector3.FORWARD
var _pending: Dictionary[int, bool] = {}
var _flight_space: PhysicsDirectSpaceState3D
var _next_step := 0.0
var _reports: Dictionary[Vector4i, Report] = {}
var _ray := PhysicsRayQueryParameters3D.new()
var _started := 0.0
var _last_fire := -INF
var _first_shot := -1.0
var _first_hit := -1.0
var _rounds := 0
var _misses := 0

func _init() -> void:
	ordnance.recover_knives = true
	ordnance.damage.connect(_flight_hit)
	ordnance.blinded.connect(_flash_hit)
	ordnance.event.connect(_flight_event)
	_ray.collision_mask = Data.MASK
	_reports[_key()] = report

func _key() -> Vector4i:
	return Vector4i(weapon, metres, shield, int(moving) + int(wood)*2)

func _replace_target() -> void:
	hp = 100
	armor = shield
	_first_shot = -1.0
	_first_hit = -1.0
	_rounds = 0
	_misses = 0

func _begin() -> void:
	_replace_target()
	_started = elapsed
	target = Data.position(metres, 0, moving)
	_last_fire = -INF
	burst = 0
	changed.emit()

func configure(gun: int, distance: int, protection: int, slide: bool) -> bool:
	if not Rules.valid_weapon(gun) or distance not in Data.DISTANCES or protection not in Data.SHIELDS:
		return false
	if gun == weapon and distance == metres and protection == shield and slide == moving:
		return true
	_cancel_flights()
	report.current_streak = 0
	weapon = gun
	metres = distance
	shield = protection
	moving = slide
	_switch_report()
	return true

func set_wood(enabled: bool) -> void:
	if wood == enabled:
		return
	_cancel_flights()
	report.current_streak = 0
	wood = enabled
	_switch_report()

func _switch_report() -> void:
	var key := _key()
	if not _reports.has(key):
		_reports[key] = Report.new()
	report = _reports[key]
	_begin()

func reset(all := false) -> void:
	_cancel_flights()
	if all:
		_reports.clear()
	report = Report.new()
	_reports[_key()] = report
	_begin()

func _advance(time: float) -> void:
	elapsed = time
	if moving:
		target = Data.position(metres, elapsed - _started, true)

func tick(delta: float) -> void:
	var end := elapsed + delta
	# Match the 70 Hz simulation exactly, even if a test advances the drill
	# several frames at a time. The moving board is sampled on every step.
	while ordnance.active() and _next_step <= end + .0000001:
		_advance(_next_step)
		_next_step += Gear.DT
		var board := Vector4(target.x,target.y,target.z,Runner.STANDING)
		var boxes := {1:board}
		if observer.w > 0:
			boxes[0] = observer
		ordnance.step(_flight_space,Data.MASK,boxes,{}, {0:looking,1:Vector3.BACK})
	_advance(end)

func _cancel_flights() -> void:
	# A replacement board belongs to a different exercise. Discard its
	# predecessor's unfinished shots without reporting invented misses.
	for id: int in _pending:
		report.shots -= 1
		report.pellets -= 1
		report.opening_shots -= int(_pending[id])
	_pending.clear()
	ordnance.reset()
	_flight_space = null

func throw_item(kind: int, space: PhysicsDirectSpaceState3D, origin: Vector3, dir: Vector3) -> bool:
	if kind not in THROWABLE or not ordnance.can_launch(kind,0):
		return false
	if not ordnance.active():
		_next_step = elapsed + Gear.DT
	if not ordnance.launch(kind,0,origin,dir):
		return false
	_flight_space = space
	report.gear.throws += 1
	report.gear.last = kind
	if kind == Gear.FLASH:
		report.gear.flash_ticks = 0
	return true

func _flash_hit(victim: int, ticks: int) -> void:
	if victim == 1:
		report.gear.flash_ticks = ticks

func _absorb(amount: int) -> int:
	var blocked := mini(armor, amount)
	armor -= blocked
	hp -= amount - blocked
	return 0 if not blocked else 1 if armor > 0 else 2

func _gear_hit(amount: int, zone: int) -> void:
	# The board has one health bar. The weapon's accuracy, spent rounds and
	# kill timer never include an equipment hit or a tick of burning damage.
	var actual := mini(hp+armor,amount)
	var state := _absorb(actual)
	var lethal := hp <= 0
	report.gear.damage += actual
	if lethal:
		report.gear.kills += 1
		_replace_target()
	impact.emit(actual,zone,state,lethal)

func _flight_hit(_source: int, victim: int, amount: int, zone: int, at: Vector3, kind: int, id: int) -> void:
	# Exposure is visible to the shooter but practice cannot kill them.
	if victim != 1:
		return
	if kind in THROWABLE:
		_gear_hit(amount,zone)
		return
	if not _pending.has(id):
		return
	var opening := _pending[id]
	_pending.erase(id)
	# A splash can damage the board from metres away. Don't put a floating
	# hole at its detonation point. Bolts always produce real entry marks.
	var local := at - target
	var radius := Vector2(local.x,local.z).length()
	if kind == Rules.BOLT:
		_mark(at,zone,opening)
	elif local.y >= Runner.STANDING - Zones.HELMET_HEIGHT:
		var head := Vector3.UP * (Runner.STANDING - Zones.HEAD_RADIUS)
		if absf(local.distance_to(head) - Zones.HEAD_RADIUS) < .001:
			_mark(at,Zones.HEAD,opening)
	elif local.y >= .78 and absf(radius - Zones.BODY_RADIUS) < .001:
		_mark(at,Zones.BODY,opening)
	elif local.y >= 0 and local.y < .78 and absf(radius - .26) < .001:
		_mark(at,Zones.LEGS,opening)
	report.contacts += 1
	report.zones[zone] += 1
	var totals := Vector3i.ZERO
	totals[zone] = amount
	_resolve(totals,opening)

func _flight_event(record: Dictionary) -> void:
	if record.op in [Gear.END,Gear.CLEAR] and _pending.has(record.id):
		var opening := _pending[record.id]
		_pending.erase(record.id)
		_resolve(Vector3i.ZERO,opening)

func _launch(space: PhysicsDirectSpaceState3D, origin: Vector3, dir: Vector3) -> void:
	if not ordnance.active():
		_next_step = elapsed + Gear.DT
	var id := ordnance.launch(weapon,0,origin,dir)
	if id:
		_flight_space = space
		_pending[id] = _fired(1)

func _fired(count: int) -> bool:
	var delay := Rules.PIKE_SETTLE_TIME if weapon == Rules.PIKE else Rules.RESET_TIME
	if elapsed - _last_fire + .000001 >= delay:
		burst = 0
	_last_fire = elapsed
	burst += 1
	report.shots += 1
	report.pellets += count
	if _first_shot < 0:
		_first_shot = elapsed
	_rounds += 1
	var opening := burst <= Rules.PRECISE_ROUNDS
	report.opening_shots += int(opening)
	return opening

func _resolve(totals: Vector3i, opening: bool) -> void:
	var amount := mini(hp + armor, totals.x + totals.y + totals.z)
	report.last_damage = amount
	if amount == 0:
		report.current_streak = 0
		report.last_zone = -1
		_misses += 1
		return
	if _first_hit < 0:
		_first_hit = elapsed
	var state := _absorb(amount)
	report.damage += amount
	report.hits += 1
	report.last_zone = totals.max_axis_index()
	report.opening_hits += int(opening)
	report.current_streak += 1
	report.best_streak = maxi(report.best_streak, report.current_streak)
	var lethal := hp <= 0
	if lethal:
		report.kills += 1
		report.last_rounds = _rounds
		report.last_misses = _misses
		report.last_ttk = elapsed - _first_hit
		report.last_time = elapsed - _first_shot
		# The next shot always counts. Leave the marks on the same board so
		# the player can still read the entire grouping after a lethal hit.
		_replace_target()
	impact.emit(amount, report.last_zone, state, lethal)

func _mark(point: Vector3, zone: int, opening: bool) -> void:
	var local := point - target
	var normal := local - Vector3.UP * clampf(local.y, 0, Runner.STANDING)
	if zone == Zones.HEAD:
		normal = local - Vector3.UP * (Runner.STANDING - Zones.HEAD_RADIUS)
	elif absf(local.y - (Runner.STANDING - Zones.HELMET_HEIGHT)) < .001:
		normal = Vector3.UP
	elif absf(local.y - .78) < .001:
		normal = Vector3.DOWN
	if normal.length_squared() < .000001:
		normal = Vector3.BACK
	puncture.emit(local, normal.normalized(), opening)

func fire(space: PhysicsDirectSpaceState3D, origin: Vector3, directions: PackedVector3Array) -> PackedVector3Array:
	var ends := PackedVector3Array()
	if directions.is_empty():
		return ends
	if weapon in [Rules.BOLT,Rules.HAMMER]:
		_launch(space,origin,directions[0])
		return ends
	var opening := _fired(directions.size())
	var reach := Rules.shot_range(weapon)
	var volume := Vector4(target.x, target.y, target.z, Runner.STANDING)
	var totals := Vector3i.ZERO
	_ray.from = origin
	for dir in directions:
		_ray.to = origin + dir * reach
		var wall := Wood.trace(space, _ray, weapon) if wood else space.intersect_ray(_ray)
		var stop: Vector3 = wall.position if not wall.is_empty() else _ray.to
		var result := Zones.intersect(origin, dir, volume)
		if result.x >= 0 and result.x < origin.distance_to(stop):
			var zone := int(result.y)
			var power := Wood.damage(wall, result.x, Rules.damage(weapon, result.x, zone))
			if weapon == Rules.BLADE:
				# This target faces the firing line (+Z).
				power = 110 if Vector2(dir.x, dir.z).normalized().y > .65 else 45
				zone = Zones.BODY
			stop = origin + dir * result.x
			_mark(stop, int(result.y), opening)
			report.contacts += 1
			report.zones[zone] += 1
			totals[zone] += power
		ends.append(stop)
	_resolve(totals, opening)
	return ends
