extends Node3D
## Shared 70 Hz simulation. Duel, local practice and team play use identical
## input validation, ballistics, hit volumes and respawn timers.
signal outgoing(data: PackedByteArray, reliable: bool)
signal snapshot_ready(server_tick: int, fighters: Array, team_scores: Array[int])
const MatchDevices = preload("res://logic/match_devices.gd")
var devices: MatchDevices
signal income(peer_id: int, reason: int, amount: int)
const FloorGear = preload("res://logic/floor_gear.gd")
const HitZones = preload("res://logic/hit_zones.gd")
const Runner = preload("res://logic/runner.gd")
const Ballistics = preload("res://logic/ballistics.gd")
const Command = preload("res://logic/controls.gd")
const Sound = preload("res://logic/sound.gd")
const Wire = preload("res://logic/net_wire.gd")
const InputWindow = preload("res://logic/net_input.gd")
const Spawns = preload("res://logic/net_spawns.gd")
const PLAYER_SCENE := preload("res://scenes/player.tscn")
const MAP_SHAPE := preload("res://art/dust_ii/collision.res")
const RESPAWN_DELAY := 2.5
const MAX_REWIND := 12
const VISUAL_DELAY := Wire.VIEW_TICKS
const MAX_BACKLOG := 8
const MAX_RECOVERY := 3

class HitHistory:
	# The rewind window includes the current tick. Stamp each slot to
	# distinguish a wrapped index from a tick before this fighter spawned.
	const SIZE := MAX_REWIND + 1
	var _boxes := PackedVector4Array()
	var _shifts := PackedVector3Array()
	var _ticks := PackedInt64Array()

	func _init() -> void:
		_boxes.resize(SIZE)
		_shifts.resize(SIZE)
		_ticks.resize(SIZE)
		clear()

	func clear() -> void:
		_ticks.fill(-1)

	func record(at: int, feet: Vector3, low: bool, shift := Vector3.ZERO) -> void:
		var index := at % SIZE
		_boxes[index] = Vector4(feet.x, feet.y, feet.z, Runner.CROUCHED if low else Runner.STANDING)
		_shifts[index] = shift
		_ticks[index] = at

	func sample(at: int, now: int) -> Vector4:
		var index := at % SIZE
		return _boxes[index] if at >= 0 and _ticks[index] == at else _boxes[now % SIZE]

	func shift_at(at: int, now: int) -> Vector3:
		var index := at % SIZE
		return _shifts[index] if at >= 0 and _ticks[index] == at else _shifts[now % SIZE]

class Fighter:
	var id: int
	var slot: int
	var team := -1
	var bot := false
	var aim_enabled := false
	var held_aim := false
	var body: Runner
	var sent_items := 0
	var sent_to := 0
	var kills := 0
	var deaths := 0
	var damage := 0
	var assists := 0
	# One bit for each attacker who dealt real damage during this life.
	var contributors := 0
	var respawn_bonus := false
	var life := 0
	var life_start := 0
	var respawn := 0.0
	var eliminated := false
	var cause_weapon := 0
	var cause_zone := 0
	var last_spawn := -1
	var last_packet := 0
	var ack := 0
	var received := 0
	var view_tick := 0
	var idle := 0
	var skipped := 0
	var recover_until := 0
	var queue: Array[Dictionary] = []
	var history := HitHistory.new()

var fighters: Dictionary[int, Fighter] = {}
var tick := 0
var scores: Array[int] = []
var score_on_kill := true
var _sound := Sound.new()
var _rng := RandomNumberGenerator.new()
var _life_id := 0
var slot_lives := PackedInt64Array()
var _space: PhysicsDirectSpaceState3D
var _window := InputWindow.new()
var ground := FloorGear.new()
var friendly_fire := false
const Planks = preload("res://logic/wood_panel.gd")
var _shot_ray := PhysicsRayQueryParameters3D.new()
var _cover_hit := Callable()
var _cover_damage: Dictionary[RID, int] = {}
var _firing: Array[Fighter] = []

func _ready() -> void:
	slot_lives.resize(Wire.TEAM_SLOTS)
	_rng.randomize()
	_sound.muted = true
	add_child(_sound)
	_space = get_world_3d().direct_space_state
	_shot_ray.collision_mask = 1

func _create_fighter(id: int, slot := -1) -> Fighter:
	var f := Fighter.new()
	f.id = id
	if slot < 0:
		f.slot = 0 if fighters.is_empty() else 1 - int(fighters.values()[0].slot)
	else:
		f.slot = slot
		f.team = Wire.side(slot)
		f.bot = id < 0
	var actor := PLAYER_SCENE.instantiate()
	actor.set_script(Runner)
	actor.name = "Runner%d" % f.slot
	actor.get_node("Camera").current = false
	add_child(actor)
	f.body = actor
	f.body.mantle.blocked = _mantle_blocked.bind(f.body)
	f.body.reset_inventory()
	fighters[id] = f
	print("JOIN slot=", f.slot, " players=", fighters.size())
	_spawn(f)
	return f

func _mantle_blocked(point: Vector3, self_body: Runner) -> bool:
	for f: Fighter in fighters.values():
		if f.body != self_body and f.body.hp > 0 and (f.body.mantle.overlaps(point, f.body.position) \
				or (f.body.mantle.remaining and f.body.mantle.overlaps(point, f.body.mantle.landing))):
			return true
	return false

func _detach_fighter(f: Fighter) -> void:
	if devices and not devices.party:
		devices.flight.forget(f.slot)
	# A respawn keeps credit for helping against other targets. A change
	# of owner must remove it before the same slot can be reused.
	fighters.erase(f.id)
	f.respawn_bonus = false
	f.contributors = 0
	var keep := ~(1 << f.slot)
	for other: Fighter in fighters.values():
		other.contributors &= keep

func _other(f: Fighter) -> Fighter:
	for other: Fighter in fighters.values():
		if other != f:
			return other
	return null

func _spawn_index(f: Fighter, opponent: Runner) -> int:
	return Spawns.choose(_space, _rng, opponent, f.last_spawn, f.body.position)

func _spawn(f: Fighter) -> void:
	var enemy := _other(f)
	var opponent: Runner = enemy.body if enemy else null
	var index := _spawn_index(f, opponent)
	_start_life(f, index, Spawns.feet(index), Spawns.POINTS[index].w)

func _start_life(f: Fighter, index: int, position_at: Vector3, yaw: float) -> void:
	f.last_spawn = index
	f.contributors = 0
	f.body.lose_loadout()
	f.body.reset(position_at)
	f.body.yaw = yaw
	f.body.pitch = -0.025
	f.body.update_camera()
	_life_id += 1
	f.life = _life_id
	slot_lives[f.slot] = f.life
	f.life_start = tick
	f.ack = 0
	f.received = 0
	f.view_tick = tick
	f.last_packet = Time.get_ticks_msec()
	f.respawn = 0
	f.eliminated = false
	f.cause_weapon = 0
	f.cause_zone = 0
	f.idle = 10
	f.skipped = 0
	f.recover_until = 0
	f.history.clear()
	f.queue.clear()
	f.held_aim = false
	if f.respawn_bonus:
		f.respawn_bonus = false
		_reward(f, Ballistics.Income.RESPAWN)
	print("SPAWN slot=", f.slot, " life=", f.life, " point=", index, " position=", f.body.position)

# Reliable requests contain no client-supplied prices or balance. The current
# life rejects a delayed purchase, the ownership bit makes repeats harmless.
func buy(f: Fighter, data: PackedByteArray) -> bool:
	if f.bot or f.id <= 0 or data.size() != 6 or data[0] != Wire.Kind.BUY or data.decode_u32(1) != f.life:
		return false
	return f.body.purchase(data[5])

func _inputs(f: Fighter, data: PackedByteArray) -> void:
	if f.body.hp <= 0 or data.size() < 9 or data.decode_u32(1) != f.life:
		return
	var last := data.decode_u32(5)
	if last <= f.received or last - f.received > 1024:
		return
	var packed := data[0] == Wire.Kind.BATCH
	var count: int
	if packed:
		count = _window.unpack(data, tick, f.aim_enabled)
	else:
		var length := data.size() - 9
		if length > Wire.INPUT_BYTES * Wire.MAX_REDUNDANCY or length % Wire.INPUT_BYTES != 0:
			return
		count = floori(float(length) / Wire.INPUT_BYTES)
	if count == 0 or last < count:
		return
	for i in range(maxi(0, f.received - last + count), count):
		var seq := last - count + i + 1
		var offset := 9 + i * Wire.INPUT_BYTES
		var cmd := _window.command(i) if packed else Wire.decode_input(data, offset, f.aim_enabled)
		var seen := _window.seen_tick(i) if packed else data.decode_u32(offset + 17)
		if not cmd or seen > tick:
			return
		f.last_packet = Time.get_ticks_msec()
		f.received = seq
		f.queue.append({"seq": seq, "cmd": cmd, "seen": seen})
		# Don't fast-forward a suspended phone through an old match.
		if f.queue.size() > MAX_BACKLOG:
			f.queue.pop_front()
			f.skipped = 0

func _bot_primary(_fighter: Fighter) -> int:
	return 1

func _move(f: Fighter, delta: float) -> bool:
	var body := f.body
	if f.eliminated:
		return false
	if body.hp <= 0:
		f.respawn = maxf(0, f.respawn - delta)
		if f.respawn <= 0.0001:
			_spawn(f)
		return false
	var cmd := _next_command(f, delta)
	if cmd == null:
		# After accepting an edge the host owes the remaining rounds, even
		# if the next datagram is late. Do not replay movement or a trigger.
		if body.salvo:
			body.cooldown = maxi(0, body.cooldown - 1)
			body.ballistics.tick(delta, body.velocity, body.is_on_floor(), body.crouched)
			return body.wants_shot(false)
		body.tick_reload(false)
		return false
	if f.bot and body.trigger_locked:
		cmd.shoot = false
	if f.bot and body.reload_ticks == 0:
		# Bots spend real match earnings too. A short purchase delay keeps
		# the opening pistol fights fair and lets players see each switch.
		if body.weapon == Ballistics.PISTOL:
			var primary := _bot_primary(f)
			if body.purchase(primary):
				cmd.switch_to = primary
				cmd.shoot = false
		elif not body.single_primary and body.has_weapon(1) and not body.has_weapon(2):
			body.purchase(2)
	body.run_tick(cmd, delta, _sound)
	# Only the server grants recovery, and only for a tick it actually
	# skipped. Never accelerate weapon timers or resolve two shots at once.
	# At most one extra movement step can be recovered per tick.
	if f.skipped > 0 and tick <= f.recover_until and not f.queue.is_empty() \
			and not cmd.shoot and not body.salvo and not body.mantle.remaining and body.cooldown == 0 and body.reload_ticks == 0 and body.position.y >= -8.0:
		f.skipped -= 1
		cmd = _next_command(f, delta)
		body.run_tick(cmd, delta, _sound)
	if body.position.y < -8.0:
		_die(f, null)
		return false
	return body.wants_shot(cmd.shoot)

func _next_command(f: Fighter, _delta: float) -> Command:
	var body := f.body
	var cmd: Command
	if not f.queue.is_empty():
		var entry: Dictionary = f.queue.pop_front()
		if f.queue.is_empty():
			# Idle heartbeats and a slow client cannot bank unused time.
			f.skipped = 0
		f.idle = 0
		f.ack = entry.seq
		f.view_tick = entry.seen
		cmd = entry.cmd
		f.held_aim = cmd.aim
		cmd.look -= Vector2(body.yaw, body.pitch)
		cmd.look.x = wrapf(cmd.look.x, -PI, PI)
	else:
		f.idle += 1
		# Brief network jitter must not apply the same movement input twice.
		# Past this small grace period, land and brake even if Wi-Fi goes away.
		if f.idle < 6:
			if f.ack > 0:
				if tick > f.recover_until:
					f.skipped = 0
				f.skipped = mini(MAX_RECOVERY, f.skipped + 1)
				f.recover_until = tick + MAX_BACKLOG
			return null
		f.skipped = 0
		cmd = Command.new()
		cmd.synthetic = true
		cmd.crouch = body.crouched
		cmd.aim = f.held_aim and f.idle <= 20
	return cmd

func _advance(delta: float) -> void:
	if fighters.is_empty():
		return
	if ground.enabled:
		ground.expire(tick)
	var active := fighters.values()
	for f: Fighter in active:
		if _move(f, delta):
			_firing.append(f)
		f.history.record(tick, f.body.position, f.body.crouched, f.body.peek_shift())
	for f in _firing:
		if f.body.hp > 0:
			_fire(f, active)
	_firing.clear()
	if devices and not devices.party and devices.flight.active():
		devices.step()
	if tick % Wire.STATE_TICKS == 0:
		_snapshot(active)

func _snapshot(active: Array) -> void:
	snapshot_ready.emit(tick, active, scores)

func _broadcast(data: PackedByteArray, reliable := true) -> void:
	outgoing.emit(data, reliable)

func _record_damage(attacker: Fighter, victim: Fighter, amount: int) -> void:
	if amount > 0:
		attacker.damage += amount
		victim.contributors |= 1 << attacker.slot

func _reward(f: Fighter, reason: int) -> void:
	var before := f.body.credits
	match reason:
		Ballistics.Income.KILL:
			f.body.credits = mini(Ballistics.MAX_CREDITS, before + Ballistics.KILL_REWARD)
		Ballistics.Income.ASSIST:
			f.body.credits = mini(Ballistics.MAX_CREDITS, before + Ballistics.ASSIST_REWARD)
		Ballistics.Income.RESPAWN:
			f.body.credits = Ballistics.respawn_credits(before)
	if f.body.credits > before and not f.bot and f.id > 0:
		income.emit(f.id, reason, f.body.credits - before)

func _die(victim: Fighter, attacker: Fighter) -> void:
	# take_hit already reduced HP to zero. The respawn timer marks a death
	# we have processed, including a fall without a credited attacker.
	if victim.eliminated or victim.respawn > 0 or fighters.get(victim.id) != victim:
		return
	if attacker and (attacker == victim or fighters.get(attacker.id) != attacker \
			or (attacker.team >= 0 and attacker.team == victim.team)):
		return
	var weapon := victim.cause_weapon if victim.cause_weapon else (attacker.body.weapon if attacker else 0)
	_broadcast(Wire.frag(tick, victim.slot, attacker.slot if attacker else -1, weapon, victim.cause_zone))
	var helpers := victim.contributors
	victim.contributors = 0
	victim.respawn_bonus = attacker != null
	ground.drop(victim.body, tick, _space)
	victim.body.hp = 0
	victim.body.lose_loadout()
	victim.held_aim = false
	victim.body.peek.reset()
	victim.body.velocity = Vector3.ZERO
	victim.deaths += 1
	victim.respawn = RESPAWN_DELAY
	victim.queue.clear()
	if attacker:
		attacker.kills += 1
		_reward(attacker, Ballistics.Income.KILL)
		if score_on_kill and attacker.team >= 0:
			scores[attacker.team] += 1
		helpers &= ~(1 << attacker.slot)
		if helpers:
			# Dead contributors still belong to the match. Count and pay
			# each assist together so a capped wallet cannot affect rank.
			for helper: Fighter in fighters.values():
				if helpers & (1 << helper.slot):
					helper.assists += 1
					_reward(helper, Ballistics.Income.ASSIST)
	print("KILL attacker=", attacker.slot if attacker else -1, " victim=", victim.slot, " life=", victim.life)

func _fire(f: Fighter, active: Array) -> void:
	var body := f.body
	if not body.can_fire():
		return
	body.update_camera()
	var start := body.shot_origin()
	if Ballistics.in_flight(body.weapon):
		if not devices:
			devices = MatchDevices.new(self, false)
		# No rewind or immediate ray damage. The moving target can
		# dodge or take cover until the projectile actually reaches it.
		if not devices.flight.can_launch(body.weapon, f.slot):
			# A full flight queue rejects this press. Do not launch later
			# into a different sight line while the same button is held.
			body.trigger_locked = Ballistics.needs_release(body.weapon)
			return
		var direction := body.shot_directions()[0]
		if devices.flight.launch(body.weapon, f.slot, start, direction, f.team):
			var visual := PackedVector3Array([start + direction])
			_broadcast(Wire.shot(f.slot, start, visual, body.weapon, body.ammo()))
			body.kick_weapon()
		return
	# Freeze the target volumes for the whole volley. A pellet can hit
	# only the first enemy along its ray, and the wall is the upper bound.
	var viewed := clampi(f.view_tick - VISUAL_DELAY, tick - MAX_REWIND, tick)
	var targets: Array[Fighter] = []
	var boxes: Array[Vector4] = []
	var shifts := PackedVector3Array()
	for enemy: Fighter in active:
		if enemy == f or enemy.body.hp <= 0 or f.view_tick < enemy.life_start:
			continue
		if not friendly_fire and f.team >= 0 and f.team == enemy.team:
			continue
		targets.append(enemy)
		boxes.append(enemy.history.sample(viewed, tick))
		shifts.append(enemy.history.shift_at(viewed, tick))
	# A shotgun volley is one event per victim. Keep each pellet's own
	# damage multiplier and display the zone that dealt the most damage.
	var damage: Dictionary[Fighter, Vector3i] = {}
	var ends := PackedVector3Array()
	var before := body.ammo()
	var directions := body.shot_directions()
	var reach := Ballistics.shot_range(body.weapon)
	body.kick_weapon()
	_shot_ray.from = start
	for dir in directions:
		var stop := start + dir * reach
		_shot_ray.to = stop
		var hit := Planks.trace(_space, _shot_ray, body.weapon)
		if not hit.is_empty():
			stop = hit.position
		var nearest := start.distance_to(stop)
		var contact: Fighter
		var zone := HitZones.BODY
		for i in boxes.size():
			var impact := HitZones.intersect(start, dir, boxes[i], shifts[i])
			if impact.x >= 0 and impact.x < nearest:
				nearest = impact.x
				zone = int(impact.y)
				contact = targets[i]
		if contact:
			stop = start + dir * nearest
			var power := Ballistics.damage(body.weapon, nearest, zone)
			if body.weapon == Ballistics.BLADE:
				# The first unobstructed ray contact, including the target's
				# back arc. The attacker cannot declare a critical hit.
				var toward := Vector2(dir.x, dir.z).normalized()
				var back := toward.dot(Vector2.from_angle(contact.body.yaw)) > 0.65
				power = 110 if back else 45
				zone = HitZones.BODY
			power = _direct_damage(f, contact, zone, Planks.damage(hit, nearest, power))
			if power > 0:
				var totals: Vector3i = damage.get(contact, Vector3i.ZERO)
				totals[zone] += power
				damage[contact] = totals
		elif _cover_hit.is_valid() and hit.has("rid"):
			var power := Ballistics.damage(body.weapon, nearest, HitZones.BODY)
			_cover_damage[hit.rid] = _cover_damage.get(hit.rid, 0) + Planks.damage(hit, nearest, power)
		ends.append(stop)
	# Resolve all pellets before removing cover. The last pellet of one
	# volley must not pass through the hole made by its first.
	if not _cover_damage.is_empty():
		for rid: RID in _cover_damage:
			_cover_hit.call({"rid": rid}, _cover_damage[rid])
		_cover_damage.clear()
	_broadcast(Wire.shot(f.slot, start, ends, body.weapon, before))
	for enemy: Fighter in damage:
		var totals := damage[enemy]
		_apply_hit(f, enemy, totals.x + totals.y + totals.z, totals.max_axis_index(), start)

func _direct_damage(_attacker: Fighter, _target: Fighter, _zone: int, power: int) -> int:
	return power

func _apply_hit(f: Fighter, enemy: Fighter, power: int, zone: int, start: Vector3) -> void:
	if power <= 0 or enemy.body.hp <= 0:
		return
	var allied := f.team >= 0 and f.team == enemy.team
	if allied and not friendly_fire:
		return
	var armor_before := enemy.body.armor
	var amount := enemy.body.take_hit(power)
	if not allied:
		_record_damage(f, enemy, amount)
	var shield := 0
	if armor_before > 0:
		shield = Wire.SHIELD_HIT if enemy.body.armor > 0 else Wire.SHIELD_BROKEN
	var lethal := enemy.body.hp == 0
	_broadcast(Wire.hurt(enemy.slot, f.slot, amount, start, zone, lethal, shield, allied))
	if lethal and allied:
		# No score, kill streak, weapon advance, damage credit or assist.
		_die(enemy, null)
	elif lethal:
		enemy.cause_weapon = f.body.weapon
		enemy.cause_zone = zone
		_die(enemy, f)

static func cylinder_distance(origin: Vector3, dir: Vector3, target: Vector4) -> float:
	# Intersect the finite standing/crouching cylinder and its end caps.
	var start := Vector2(origin.x - target.x, origin.z - target.z)
	var along := Vector2(dir.x, dir.z)
	var a := along.length_squared()
	var b := start.dot(along)
	var c := start.length_squared() - Runner.RADIUS * Runner.RADIUS
	var entry := 0.0
	var exit := INF
	if a < 0.000001:
		if c > 0:
			return -1.0
	else:
		var discriminant := b * b - a * c
		if discriminant < 0:
			return -1.0
		var root := sqrt(discriminant)
		entry = maxf(0.0, (-b - root) / a)
		exit = (-b + root) / a
	if absf(dir.y) < 0.000001:
		if origin.y < target.y or origin.y > target.y + target.w:
			return -1.0
	else:
		var low := (target.y - origin.y) / dir.y
		var high := (target.y + target.w - origin.y) / dir.y
		entry = maxf(entry, minf(low, high))
		exit = minf(exit, maxf(low, high))
	return entry if exit >= entry else -1.0
