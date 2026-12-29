extends SceneTree
## Fixed-seed, accelerated team simulation. Includes one serialization per
## snapshot, with no socket, rendering or client running in the timed loop.
## Check score integrity against the individual fighters' totals.
const Match = preload("res://logic/team_match.gd")
const Wire = preload("res://logic/net_wire.gd")
const SEED_ID := 1314
const WARMUP := 350
const LENGTH := 4900
var arena := Match.new()
var codec
var bytes := 0
var frames := 0

func _initialize() -> void:
	var map := StaticBody3D.new()
	var hull := CollisionShape3D.new()
	hull.shape = Match.MAP_SHAPE
	map.add_child(hull)
	root.add_child(map)
	root.add_child(arena)
	arena.outgoing.connect(_packet)
	if arena.has_signal("snapshot_ready"):
		codec = load("res://logic/net_frame.gd")
		arena.connect("snapshot_ready", _snapshot)

func _packet(data: PackedByteArray, reliable: bool) -> void:
	if not reliable:
		bytes += data.size()
		frames += 1

func _snapshot(tick: int, fighters: Array, scores: Array[int]) -> void:
	_packet(codec.encode(tick, fighters, scores), false)

func _physics_process(delta: float) -> bool:
	if arena.get_physics_process_delta_time() <= 0:
		return false
	arena._rng.seed = SEED_ID
	for slot in Wire.TEAM_SLOTS:
		arena._create_fighter(-slot - 1, slot)
		arena._brains[slot]._pilot._rng.seed = SEED_ID + slot * 213
	var samples := PackedInt64Array()
	samples.resize(LENGTH)
	var sum := 0
	for i in range(-WARMUP, LENGTH):
		if i == 0:
			frames = 0
			bytes = 0
		arena.tick += 1
		var start := Time.get_ticks_usec()
		arena._advance(delta)
		var elapsed := Time.get_ticks_usec() - start
		if i >= 0:
			samples[i] = elapsed
			sum += elapsed
	samples.sort()
	print("SIM_RESULT ", JSON.stringify({
		"ticks": LENGTH, "scores": arena.scores, "frames": frames,
		"frame_bytes": float(bytes) / maxi(1, frames),
		"mean_us": float(sum) / LENGTH, "p50_us": samples[LENGTH >> 1],
		"p95_us": samples[floori(LENGTH * 0.95)], "p99_us": samples[floori(LENGTH * 0.99)],
		"max_us": samples[-1],
	}))
	var credits: Array[int] = [0, 0]
	var deaths := 0
	for fighter: Match.Fighter in arena.fighters.values():
		credits[fighter.team] += fighter.kills
		deaths += fighter.deaths
	if frames != LENGTH >> 1 or bytes == 0 or credits != arena.scores or credits.min() < 1 \
			or deaths != credits[0] + credits[1] or arena.fighters.size() != Wire.TEAM_SLOTS:
		printerr("FAIL simulation sample count or deterministic score")
		quit(1)
	else:
		print("PASS: fixed-seed 30v30 simulation with snapshot encoding")
		quit()
	return false
