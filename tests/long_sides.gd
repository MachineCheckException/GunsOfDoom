extends SceneTree
## Paired Long matches on the server clock, including the normal results/rematch flow.
## --pairs N --seed N --report path.json. No clients, sockets or saved profiles.
const Party = preload("res://logic/party_match.gd")
const Long = preload("res://logic/arena_long.gd")
const Rules = Party.Rules
const Wire = Party.Wire
const HZ := int(Wire.HZ)
const DT := 1.0 / Wire.HZ
const PLAYERS := [101, 102]

class MeasuredRoom extends Party:
	signal respawned(f: Fighter)

	func _start_life(f: Fighter, index: int, at: Vector3, heading: float) -> void:
		super._start_life(f, index, at, heading)
		if f.deaths > 0:
			# Catch exposure at the actual spawn, before the other player can move.
			respawned.emit(f)

var room: MeasuredRoom
var failed := false
var samples: Array[Dictionary] = []
var current := {}
var actors: Array[Party.Fighter] = []
var lives := {}
var last_shot := 0

func _room() -> MeasuredRoom:
	return MeasuredRoom.new()

func _initialize() -> void:
	room = _room()
	var map := StaticBody3D.new()
	var hull := CollisionShape3D.new()
	hull.shape = Party.MAP_SHAPE
	map.add_child(hull)
	root.add_child(map)
	root.add_child(room)
	room.admit(101, "Игрок А")
	room.admit(102, "Игрок Б")
	_act(101, "config", Rules.preset(Rules.LONG_DUEL))
	room.outgoing.connect(_packet)
	room.respawned.connect(_spawn)
	_run.call_deferred()

func _check(ok: bool, why: String) -> void:
	if not ok and not failed:
		printerr("FAIL Long round=", room.round_id, " tick=", room.tick, " ", why)
		failed = true

func _act(peer: int, verb: String, args := {}) -> void:
	var error := room.act(peer, verb, args)
	_check(error.is_empty(), verb + " " + error)

func _arg(flag: String, fallback: String) -> String:
	var args := OS.get_cmdline_user_args()
	var index := args.find(flag)
	if index < 0:
		return fallback
	if index + 1 == args.size() or args[index + 1].begins_with("--"):
		_check(false, "missing value for " + flag)
		return fallback
	return args[index + 1]

func _start(sample: int) -> void:
	# Same spawn RNG for both legs. Each pilot keeps their own RNG after the swap.
	room._rng.seed = sample
	if room.phase == Rules.LOBBY:
		_act(102, "ready", {"ready": true})
		_act(101, "start")
	else:
		_act(102, "again")
		_act(101, "again")
	_check(room.phase == Rules.COUNTDOWN and room.scores == [0, 0], "fresh countdown")
	while room.phase == Rules.COUNTDOWN and not failed:
		room.tick += 1
		room.step(DT)
	await physics_frame
	_check(room.phase == Rules.LIVE and room.fighters.size() == 2, "two players")
	if failed:
		return
	actors.assign([room.fighters[101], room.fighters[102]])
	actors.sort_custom(func(a, b): return a.team < b.team)
	_check(actors[0].team == 0 and actors[1].team == 1, "one player per side")
	if not samples.is_empty():
		_check(samples.back().red_peer != actors[0].id, "rematch must swap sides")
	current = {"seed": sample, "red_peer": actors[0].id, "shots": [0, 0], "hits": [0, 0],
			"frags": [0, 0], "lives": [], "moved": -1, "sight": -1, "shot": -1, "hit": -1,
			"outside": 0, "dead": 0, "hidden": 0, "visible": 0}
	last_shot = room.tick - HZ * 2
	for f in actors:
		# The card stays a human-only 1v1. Attach a standard pilot to each existing
		# seat after the countdown, retaining its identity, kit and respawn rules.
		f.bot = true
		room._setup_brain(f, false)
		room._brains[f.slot]._pilot._rng.seed = sample * 1000003 + f.id
		_spawn(f)
	room._invalidate_contacts()

func _spawn(f: Party.Fighter) -> void:
	var other := actors[1 - f.team]
	var pos := f.body.position
	var exposed := other.body.hp > 0 and room.layout.exposed(room._space, other.body.eye(), pos)
	_check(not exposed, "unsafe spawn")
	_check(f.last_spawn / 4 == f.team and pos.distance_to(room.layout.feet(f.last_spawn)) < 0.05, "base")
	_check(f.body.hp == 100 and f.body.weapon == 1 and f.body.magazines[0] == 30 and f.body.armor == 0
			and f.body.owned_mask == (1 | Party.Ballistics.STARTER_MASK) and f.body.credits == 0, "spawn kit")
	var life := {"team": f.team, "spawn": f.last_spawn, "exposed": exposed,
			"start": f.life_start - room.start_tick, "died": false, "seen": -1, "hurt": -1}
	lives[f.team] = life
	current.lives.append(life)

func _packet(data: PackedByteArray, _reliable: bool) -> void:
	var now := room.tick - room.start_tick
	match data[0]:
		Wire.Kind.SHOT:
			current.shots[Wire.side(data[1])] += 1
			last_shot = room.tick
			if current.shot < 0:
				current.shot = now
		Wire.Kind.HURT:
			current.hits[Wire.side(data[2])] += 1
			var hurt: Dictionary = lives[Wire.side(data[1])]
			if hurt.hurt < 0:
				hurt.hurt = now - hurt.start
			if current.hit < 0:
				current.hit = now
		Wire.Kind.FRAG:
			var victim := Wire.side(data[5])
			var life: Dictionary = lives[victim]
			_check(not life.died and data[6] == actors[1 - victim].slot + 1, "one valid kill per death")
			current.frags[1 - victim] += 1
			life.died = true
			life.ticks = now - life.start

func _observe() -> void:
	var now := room.tick - room.start_tick
	if room.tick - last_shot >= 2 * HZ:
		current.outside += 1
	if actors[0].body.hp <= 0 or actors[1].body.hp <= 0:
		current.dead += 1
		return
	if current.moved < 0:
		for f in actors:
			var diff := f.body.position - room.layout.feet(f.last_spawn)
			if Vector2(diff.x, diff.z).length() > 0.05:
				current.moved = now
				break
	var visible := false
	for f in actors:
		if room.layout.exposed(room._space, actors[1 - f.team].body.eye(), f.body.position):
			visible = true
			var life: Dictionary = lives[f.team]
			if life.seen < 0:
				life.seen = now - life.start
	if visible:
		current.visible += 1
		if current.sight < 0:
			current.sight = now
	else:
		current.hidden += 1

func _play() -> void:
	while room.phase == Rules.LIVE and not failed:
		room.tick += 1
		room.step(DT)
		if room.phase == Rules.LIVE or room._reason == Rules.LIMIT:
			_observe()
		_check(room.tick - room.start_tick <= 300 * HZ, "5 minute cap")
	if failed:
		return
	var end := room.state()
	var duration := room.tick - room.start_tick
	var win := -1 if end.red == end.yellow else int(end.red < end.yellow)
	_check(end.phase == Rules.RESULTS and end.winner == win and end.players.size() == 2, "result")
	_check(current.frags == [end.red, end.yellow], "score from FRAG packets")
	for row: Dictionary in end.players:
		var side := Wire.side(row.slot)
		_check(row.kills == current.frags[side] and row.deaths == current.frags[1 - side], "personal score")
	_check((end.reason == Rules.LIMIT and maxi(end.red, end.yellow) == 10)
			or (end.reason == Rules.TIME and duration == 300 * HZ and maxi(end.red, end.yellow) < 10), "end condition")
	_check(current.moved > 0 and current.sight >= current.moved and current.hit >= current.shot
			and current.shot > 0 and end.red + end.yellow > 0, "no engagement")
	for life: Dictionary in current.lives:
		if not life.died:
			life.ticks = duration - life.start
	current.ticks = duration
	current.observed = current.dead + current.hidden + current.visible
	_check(current.observed == duration - int(end.reason == Rules.TIME), "all live ticks accounted")
	current.winner = win
	current.reason = "time" if end.reason == Rules.TIME else "limit"
	samples.append(current)
	print("LONG seed=%d red=%d score=%d-%d sight=%.2fs time=%.2fs" % [current.seed, current.red_peer,
			end.red, end.yellow, (current.sight - current.moved) * DT, duration * DT])

func _distribution(values: Array) -> Dictionary:
	values.sort()
	var result := {}
	for p: int in [0, 25, 50, 75, 90, 100]:
		var x := float(values.size() - 1) * p / 100.0
		result["p%d" % p] = snappedf(lerpf(values[floori(x)], values[ceili(x)], fposmod(x, 1)), 0.0001)
	return result

# Keep the exact leg and life for reproducing outliers, even if the same
# player uses this spawn several times. Incomplete lives count only observed events.
func _record_respawn(record: Dictionary, m: Dictionary, life: Dictionary) -> void:
	record.respawns += 1
	record.censored += int(not life.died and life.ticks < 2 * HZ)
	record.seen_2s += int(life.seen >= 0 and life.seen <= 2 * HZ)
	for event in ["hurt", "death"]:
		var age: int = life.hurt if event == "hurt" else (life.ticks if life.died else -1)
		if age < 0:
			continue
		record[event + "_2s"] += int(age <= 2 * HZ)
		var key := "fastest_" + str(event)
		if record[key].is_empty() or age < record[key].ticks:
			record[key] = {"seed": m.seed, "red_peer": m.red_peer, "start": life.start, "ticks": age}

func _summary() -> Dictionary:
	var points := [0, 0, 0, 0, 0, 0, 0, 0]
	var exits: Array[Dictionary] = []
	for i in Long.SPAWNS.size():
		exits.append({"respawns": 0, "censored": 0, "seen_2s": 0, "hurt_2s": 0,
				"death_2s": 0, "fastest_hurt": {}, "fastest_death": {}})
	var wins := [0, 0, 0]
	var pairs := [0, 0, 0, 0]
	var counts := {"starts": [0, 0], "exposed": [0, 0], "deaths": [0, 0], "early": [0, 0],
			"seen_2s": [0, 0], "hurt_2s": [0, 0], "respawns": [0, 0],
			"censored": [0, 0], "shots": [0, 0], "hits": [0, 0], "frags": [0, 0]}
	var series := {"respawn_seen_red_s": [], "respawn_seen_yellow_s": [],
			"respawn_hurt_red_s": [], "respawn_hurt_yellow_s": [], "sight_s": [], "shot_s": [], "hit_s": [], "duration_s": [],
			"outside_pct": [], "dead_pct": [], "hidden_pct": [], "visible_pct": [], "life_at_death_s": []}
	for i in samples.size():
		var m := samples[i]
		wins[m.winner if m.winner >= 0 else 2] += 1
		if i % 2:
			var previous: int = samples[i - 1].winner
			var type := 3 if mini(previous, m.winner) < 0 else (previous if previous == m.winner else 2)
			pairs[type] += 1
		for key in ["shots", "hits", "frags"]:
			for team in 2:
				counts[key][team] += m[key][team]
		for key in ["sight", "shot", "hit"]:
			series[key + "_s"].append((m[key] - m.moved) * DT)
		for key in ["outside", "dead", "hidden", "visible"]:
			series[key + "_pct"].append(100.0 * m[key] / m.observed)
		series.duration_s.append(m.ticks * DT)
		for life: Dictionary in m.lives:
			points[life.spawn] += 1
			counts.starts[life.team] += 1
			counts.exposed[life.team] += int(life.exposed)
			if life.start > 0:
				_record_respawn(exits[life.spawn], m, life)
				counts.respawns[life.team] += 1
				for key in ["seen", "hurt"]:
					if life[key] >= 0:
						var color := "yellow" if life.team else "red"
						series["respawn_%s_%s_s" % [key, color]].append(life[key] * DT)
						counts[key + "_2s"][life.team] += int(life[key] <= 2 * HZ)
			if life.died:
				counts.deaths[life.team] += 1
				counts.early[life.team] += int(life.ticks <= 2 * HZ)
				series.life_at_death_s.append(life.ticks * DT)
			elif life.ticks < 2 * HZ:
				counts.censored[life.team] += 1
	for key in series:
		series[key] = {} if series[key].is_empty() else _distribution(series[key])
	return {"wins_red_yellow_draw": wins, "pairs_red_yellow_split_draw": pairs,
			"spawns": points, "by_side": counts, "by_respawn": exits, "distribution": series}

func _run() -> void:
	await physics_frame
	var pairs := _arg("--pairs", "32").to_int()
	var base := _arg("--seed", "150107").to_int()
	var path := _arg("--report", "")
	_check(pairs > 0 and pairs <= 1000 and base > 0 and base <= 2147483647, "invalid pairs or seed")
	if failed:
		quit(1)
		return
	for i in pairs * 2:
		if failed:
			break
		await _start(base + i / 2)
		if not failed:
			_play()
		await physics_frame
	if not failed:
		var summary := _summary()
		if not path.is_empty():
			var file := FileAccess.open(path, FileAccess.WRITE)
			_check(file != null, "cannot write " + path)
			if file:
				file.store_line(JSON.stringify({"wire": Wire.REVISION, "engine": Engine.get_version_info().string,
						"arena": Long.REVISION, "hz": HZ, "summary": summary, "matches": samples}, "\t"))
				file.close()
		print("LONG summary ", JSON.stringify(summary))
		var sight: Dictionary = summary.distribution.sight_s
		_check(sight.p0 >= 3 and sight.p100 <= 8, "first sight outside 3–8 s")
	if not failed:
		print("PASS Long ", pairs, " pairs, swapped sides, full score and respawn records")
	quit(int(failed))
