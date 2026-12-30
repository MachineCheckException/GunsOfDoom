extends RefCounted
## Record a bounded, local map replay. The reliable elimination supplies the
## exact last tick. Earlier volleys are aligned to the latest received pose,
## never presented as a recording of someone else's first-person view.
const Rules = preload("res://logic/party_rules.gd")
const Wire = preload("res://logic/net_wire.gd")
const Layout = preload("res://logic/arena_layout.gd")
const PLAN = preload("res://art/dust_ii/overview.png")
const WINDOW := int(3 * Wire.HZ)
const STEP := 6
const MAX_FRAMES := int(WINDOW / STEP) + 2
const MAX_SHOTS := 42
const GAP := 16
const MIN_TICKS := 42

class Frame:
	var tick := 0
	var pose := PackedVector4Array()
	var stance := PackedVector4Array() # pitch, crouch, weapon, signed peek
	var life := PackedInt64Array()

	func _init() -> void:
		pose.resize(Wire.TEAM_SLOTS)
		stance.resize(Wire.TEAM_SLOTS)
		life.resize(Wire.TEAM_SLOTS)

# Avoid a script instance per shot. A normal volley needs only one endpoint.
class Shots:
	var cursor := -1
	var count := 0
	var ticks := PackedInt64Array()
	var weapons := PackedByteArray()
	var origins := PackedVector3Array()
	var tips := PackedVector3Array()
	var pellets: Dictionary[int, PackedVector3Array] = {}

	func _init() -> void:
		ticks.resize(MAX_SHOTS)
		weapons.resize(MAX_SHOTS)
		origins.resize(MAX_SHOTS)
		tips.resize(MAX_SHOTS)

	func push(tick: int, weapon: int, origin: Vector3, ends: PackedVector3Array) -> void:
		cursor = (cursor + 1) % MAX_SHOTS
		count = mini(count + 1, MAX_SHOTS)
		ticks[cursor] = tick
		weapons[cursor] = weapon
		origins[cursor] = origin
		tips[cursor] = ends[0]
		if ends.size() > 1:
			pellets[cursor] = ends
		else:
			pellets.erase(cursor)

var _phase := -1
var _round := -1
var _start := 0
var _last := -STEP
var _frames: Array[Frame] = []
var _volleys: Dictionary[int, Shots] = {}
var _clip := {}

func reset() -> void:
	_phase = -1
	_round = -1
	_start = 0
	_last = -STEP
	_frames.clear()
	_volleys.clear()
	_clip = {}

func update(state: Dictionary) -> void:
	var phase: int = state.get("phase", -1)
	if phase not in [Rules.LIVE, Rules.RESULTS]:
		reset()
		return
	if _round != state.round_id or _start != state.start_tick:
		reset()
		_round = state.round_id
		_start = state.start_tick
	_phase = phase
	if phase == Rules.RESULTS:
		_frames.clear()
		_volleys.clear()

func available(state: Dictionary) -> Dictionary:
	if _phase != Rules.RESULTS or state.get("phase") != Rules.RESULTS or state.get("round_id") != _round:
		return {}
	return _clip

func sample(states: Array) -> void:
	if _phase != Rules.LIVE or states.is_empty():
		return
	var tick: int = states[0].tick
	if tick < _start or tick - _last < STEP:
		return
	_last = tick
	var frame: Frame = _frames.pop_front() if _frames.size() >= MAX_FRAMES else Frame.new()
	frame.tick = tick
	frame.life.fill(0)
	for state: Dictionary in states:
		if state.hp <= 0:
			continue
		var point: Vector3 = state.position
		frame.pose[state.slot] = Vector4(point.x, point.y, point.z, state.yaw)
		frame.stance[state.slot] = Vector4(state.get("pitch", 0.0), int(state.get("crouched", false)), state.get("weapon", 1), state.get("peek", 0))
		frame.life[state.slot] = state.life
	_frames.append(frame)

func shot(tick: int, slot: int, origin: Vector3, ends: PackedVector3Array, weapon: int) -> void:
	if _phase != Rules.LIVE or tick < _start or slot < 0 or slot >= Wire.TEAM_SLOTS or ends.is_empty():
		return
	if not _volleys.has(slot):
		_volleys[slot] = Shots.new()
	_volleys[slot].push(tick, weapon, origin, ends)

func _track(end: int, killer: int, victim: int) -> Array[Frame]:
	var frames: Array[Frame] = []
	var life := Vector2i.ZERO
	var last := end
	for i in range(_frames.size() - 1, -1, -1):
		var frame := _frames[i]
		if frame.tick > end:
			continue
		if end - frame.tick > WINDOW or last - frame.tick > GAP:
			break
		# A more recent unreliable snapshot can arrive before the kill.
		if not frame.life[killer] or not frame.life[victim]:
			if frames.is_empty():
				continue
			break
		var ids := Vector2i(frame.life[killer], frame.life[victim])
		if not frames.is_empty() and ids != life:
			break
		if not frames.is_empty():
			var previous := frames.back() as Frame
			if _jumped(frame, previous, killer) or _jumped(frame, previous, victim):
				break
		frames.append(frame)
		life = ids
		last = frame.tick
	frames.reverse()
	return frames

# Quick play has no lobby or end-of-round packet. Store only samples
# already received on this device. A gap or a missing shot means no view.
func sample_quick(states: Array) -> void:
	if _phase != Rules.LIVE:
		reset()
		_phase = Rules.LIVE
	sample(states)

func last_duel(event: Dictionary, local: int, life: int) -> Dictionary:
	if _phase != Rules.LIVE or event.victim != local or event.attacker < 0 or event.attacker == local:
		return {}
	var frames := _track(event.tick, event.attacker, local)
	if frames.is_empty() or frames.back().life[local] != life or event.tick - frames.front().tick < MIN_TICKS:
		return {}
	var shots: Shots = _volleys.get(event.attacker)
	if not shots:
		return {}
	var origin := Vector3.INF
	var triggers := PackedInt64Array()
	var start: int = maxi(frames.front().tick, event.tick - 92)
	for offset in shots.count:
		var j := posmod(shots.cursor - offset, MAX_SHOTS)
		var at := shots.ticks[j]
		if at < start:
			break
		if at > event.tick + GAP:
			continue
		if not origin.is_finite() and shots.weapons[j] == event.weapon and absi(at - event.tick) <= GAP:
			origin = shots.origins[j]
			at = event.tick
		triggers.append(mini(event.tick, at))
	if not origin.is_finite():
		return {}
	# Copy both tracks now, before the ring buffer starts reusing samples.
	var track: Array[Dictionary] = []
	for frame in frames:
		if frame.tick + STEP < start:
			continue
		var left := frame.pose[event.attacker]
		var right := frame.pose[local]
		var eyes := frame.stance[event.attacker]
		var body := frame.stance[local]
		track.append({"at": frame.tick, "eyes": Vector3(left.x, left.y, left.z) + Wire.Runner.Peek.offset(left.w, eyes.w) + Vector3.UP * (Wire.Runner.LOW_EYE if eyes.y else Wire.Runner.EYE),
			"yaw": left.w, "pitch": eyes.x, "position": Vector3(right.x, right.y, right.z), "heading": right.w,
			"tilt": body.x, "low": body.y, "gun": int(body.z), "peek": body.w})
	if track.size() < 2 or track.back().eyes.distance_to(origin) > 2.4:
		return {}
	return {"life": life, "start": start, "end": event.tick, "origin": origin, "frames": track, "shots": triggers}

func _jumped(a: Frame, b: Frame, slot: int) -> bool:
	var gap := a.pose[slot] - b.pose[slot]
	return Vector3(gap.x, gap.y, gap.z).length_squared() > 3.5 * 3.5

func _pose(plane: Layout, body: Vector4) -> Vector3:
	var uv := plane.map_uv(Vector3(body.x, body.y, body.z))
	return Vector3(uv.x, uv.y, body.w)

func record(event: Dictionary, plane: Layout, local: int) -> void:
	if _phase != Rules.LIVE or not event.mine or event.attacker < 0 or event.tick < _start \
			or local not in [event.attacker, event.victim]:
		return
	_clip = {}
	var frames := _track(event.tick, event.attacker, event.victim)
	if frames.is_empty() or event.tick - frames.front().tick < MIN_TICKS:
		return
	var tracks := [PackedVector3Array(), PackedVector3Array()]
	var stamps := PackedInt64Array()
	var volleys: Array[Dictionary] = []
	var start: int = frames.front().tick
	for frame in frames:
		stamps.append(frame.tick)
		tracks[0].append(_pose(plane, frame.pose[event.attacker]))
		tracks[1].append(_pose(plane, frame.pose[event.victim]))
	var final := false
	for i in 2:
		var shots: Shots = _volleys.get(event.attacker if i == 0 else event.victim)
		if not shots:
			continue
		for offset in shots.count:
			var j := posmod(shots.cursor - offset, MAX_SHOTS)
			var tick := shots.ticks[j]
			if tick < start:
				break
			if tick > event.tick + GAP:
				continue
			var stamp: int = mini(event.tick, tick)
			if not i and not final and shots.weapons[j] == event.weapon and absi(tick - event.tick) <= GAP:
				stamp = event.tick
				final = true
			var ends := PackedVector2Array()
			if shots.pellets.has(j):
				for endpoint in shots.pellets[j]:
					ends.append(plane.map_uv(endpoint))
			else:
				ends.append(plane.map_uv(shots.tips[j]))
			volleys.append({"tick": stamp, "side": i, "from": plane.map_uv(shots.origins[j]), "ends": ends})
	if not final:
		return # Missing the resolving shot. Keep the ordinary summary.
	_clip = {"start": start, "end": event.tick, "time": event.tick - _start, "ticks": stamps, "tracks": tracks,
			"shots": volleys, "weapon": event.weapon, "zone": event.zone, "local": int(event.victim == local),
			"names": [event.killer.name, event.down.name], "map": plane.overview if plane.overview else PLAN}
