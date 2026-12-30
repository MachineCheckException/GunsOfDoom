extends SceneTree
## The actual lobby, rules, elimination, recovery and wire paths, in one
## isolated world. Only intervals with no new inputs are fast-forwarded.
const Room = preload("res://logic/party_match.gd")
const Match = preload("res://logic/tournament_match.gd")
const Phase = Match.Phase
const Rules = Room.Rules
const Wire = Room.Wire
const Packet = preload("res://logic/party_wire.gd")
const DT := 1.0 / Wire.HZ
var room := Room.new()
var mode: Match
var checks := 0
var failures := 0
var largest := 0
var shots := 0
var task := 0

func _initialize() -> void:
	root.add_child(room)
	room.outgoing.connect(func(data: PackedByteArray, _reliable: bool): shots += int(data[0] == Wire.Kind.SHOT))

func _check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		if failures < 12:
			printerr("FAIL tournament ", task, " tick=", room.tick, " ", why)

func _step(count := 1) -> void:
	for i in count:
		room.tick += 1
		room.step(DT)

func _until(remaining := 0) -> void:
	room.tick = mode.status.until - remaining - 1
	_step()

func _snapshot() -> Dictionary:
	var source := room.state()
	var parts := Packet.packets(source)
	_check(parts.size() == 1, "fragmented state")
	largest = maxi(largest, parts[0].size())
	_check(parts[0].size() <= Wire.PACKET_LIMIT, "packet limit")
	var state := Packet.state(parts[0],room.host)
	_check(state.get("bracket",{}) == mode.bracket.snapshot(), "bracket")
	_check(state.get("objective",{}).get("frozen", -1) == mode.status.frozen, "freeze")
	_check(state.get("objective",{}).get("out", -1) == mode.status.out, "spectators")
	_check(state.get("objective",{}).get("detail", "") == mode.status.detail, "instruction")
	return state

func _start(count: int) -> void:
	for id in room.members.keys():
		room.depart(id)
	room._rng.seed = 72+count
	_check(room.admit(100,"Йцукенгшщзхъ") == 1, "host")
	var rules := Rules.preset(Rules.TOURNAMENT)
	_check(Rules.valid(rules) and Rules.capacity(rules) == 8 and Rules.minimum(rules) == 2, "card")
	_check(not Rules.shop_enabled(rules) and not rules.bots, "no bots or buying")
	_check(room.act(100, "config",rules).is_empty(), "configure")
	_check(not room.act(100,"start",{}).is_empty(), "reject single entrant")
	for i in range(1,count):
		var nick := "Йцукенгшщзх" + String.chr(1040+i)
		_check(room.admit(100+i,nick) == i+1, "join")
		_check(room.act(100+i,"ready",{"ready":true}).is_empty(), "ready")
	if count == 8:
		_check(not room.admit(200,"Лишний"), "capacity")
	_check(room.act(100,"start",{}).is_empty(), "start")
	room.tick = room.start_tick - 1
	_step()
	mode = room.variant
	_check(mode and mode.status.stage == Phase.READY, "warmup")
	_check(room.layout.arena == Room.Layout.LONG and room.fighters.size() == count, "single arena")
	_check(not room.admit(201,"Ещё"), "no late substitutions")
	var bad := room.state()
	bad.erase("bracket")
	_check(Packet.state(Packet.packets(bad)[0],room.host).is_empty(), "tournament without draw")
	bad = room.state()
	bad.rules = Rules.preset(Rules.HUNT)
	_check(Packet.state(Packet.packets(bad)[0],room.host).is_empty(), "draw outside tournament")
	_snapshot()

func _alive() -> void:
	var present: Array[int] = []
	for f: Room.Fighter in room.fighters.values():
		var on_floor := f.slot in mode.pair
		_check(f.bot == false and f.team == -1 and f.life > 0, "human FFA seat")
		_check(f.eliminated != on_floor and (f.body.hp > 0) == on_floor, "spectator eliminated")
		_check(bool(mode.status.out & (1 << f.slot)) != on_floor, "spectator mask")
		_check(f.respawn == 0, "no automatic respawn")
		if on_floor:
			present.append(f.last_spawn)
			_check(f.body.hp == 100 and f.body.weapon == 1 and f.body.owned_mask == 1 and f.body.ammo() == 30, "fixed PULSE")
			_check(not room.buy(f, Wire.buy(f.life,2)), "purchase rejected")
	_check(present.size() == 2 and present.has(0) and present.has(4), "opposite spawns")
	var single := Rules.single_weapon(room.rules)
	var players := Wire.players(Wire.state(room.tick, room.fighters.values(), room.scores),true,single)
	_check(players.size() == room.members.size(), "live snapshot")
	var compact := Packet.Frame.encode(room.tick, room.fighters.values(), room.scores)
	_check(Packet.Frame.players(compact,true,single).size() == players.size(), "packed roster")

func _shoot(f: Room.Fighter) -> void:
	var cmd := Room.Command.new()
	cmd.shoot = true
	cmd.move = Vector2.RIGHT
	f.queue.append({"seq": f.ack + 1, "seen":room.tick,"cmd":cmd})

func _play() -> void:
	if mode.status.stage == Phase.BREAK:
		_until()
	_check(mode.status.stage == Phase.READY, "prep")
	_alive()
	var a := mode.by_slot(mode.pair[0]) as Room.Fighter
	var b := mode.by_slot(mode.pair[1]) as Room.Fighter
	var before := shots
	_shoot(a)
	room._apply_hit(a,b,500,0,a.body.eye())
	_step()
	_check(shots == before and not a.queue and b.body.hp == 100, "freeze drains input and blocks damage")
	_until()
	_check(mode.status.stage == Phase.PLAY and room._seconds == 30 and shots == before, "live pair")
	_snapshot()

func _win(side: int) -> void:
	var a := mode.by_slot(mode.pair[side]) as Room.Fighter
	var b := mode.by_slot(mode.pair[1-side]) as Room.Fighter
	var kills := a.kills
	var deaths := b.deaths
	room._apply_hit(a,b,200,0,a.body.eye())
	_step()
	_check(a.kills == kills+1 and b.deaths == deaths+1, "normal elimination")
	_check(b.eliminated and b.respawn == 0 and b.body.hp == 0, "dead stays out")
	_check(mode.status.stage in [Phase.BREAK,Phase.END], "score pause")
	_snapshot()

func _tournament(count: int) -> void:
	_start(count)
	for i in count - 2:
		_play()
		_check(not mode.bracket.final(), "preliminary")
		_win(i%2)
	_play()
	var champion := mode.pair[0]
	var a := mode.by_slot(champion) as Room.Fighter
	var point := a.last_spawn
	_win(0)
	_check(not mode.done and mode.bracket.games[-1].left == 1, "first final win")
	_play()
	_check(a.last_spawn != point and mode.pair[0] == champion, "final switch")
	_win(1)
	_play()
	_check(a.last_spawn == point, "deciding game")
	_win(0)
	var result := _snapshot()
	_check(room.phase == Rules.RESULTS and room.fighters.is_empty(), "clean field")
	_check(result.get("winner",-1) == champion and mode.bracket.winner() == champion, "champion")
	_check(mode.bracket.games[-1].left == 2 and mode.bracket.games[-1].right == 1, "2–1")
	_check(mode.status.points[champion] == 4, "champion leads standings")
	var snapshot := mode.bracket.snapshot()
	for id in room.members:
		if id != 100:
			_check(room.act(id, "again",{}).is_empty(), "request rematch")
	_check(room.act(100,"again",{}).is_empty(), "restart")
	room.tick = room.start_tick-1
	_step()
	mode = room.variant
	_check(mode.bracket.games[-1].left == 0 and mode.bracket.games[-1].right == 0, "new draw")
	_check(snapshot.games[-1].left == 2 and room.round_id == 2, "old bracket frozen")
	_alive()

func _timeouts() -> void:
	_start(2)
	_play()
	var a := mode.by_slot(mode.pair[0]) as Room.Fighter
	var b := mode.by_slot(mode.pair[1]) as Room.Fighter
	var point := a.last_spawn
	_until()
	_check(mode.status.stage == Phase.EXTRA and room._seconds == 10, "tied HP")
	_until()
	_check(mode.status.stage == Phase.BREAK and not mode.bracket.games[0].left, "replay on draw")
	_play()
	_check(a.last_spawn != point, "swap on replay")
	room._apply_hit(a,b,22,0,a.body.eye())
	_until()
	_check(mode.bracket.games[0].left == 1 and not a.kills and not b.deaths, "HP decision without kill")
	_play()
	_until()
	room._apply_hit(a,b,10,0,a.body.eye())
	_step()
	_check(room.phase == Rules.RESULTS and mode.winner == a.slot and not a.kills, "first damage overtime")

func _recovery() -> void:
	_start(2)
	_play()
	_win(0)
	_play()
	var a := mode.by_slot(mode.pair[0]) as Room.Fighter
	var b := mode.by_slot(mode.pair[1]) as Room.Fighter
	room._apply_hit(b,a,32,0,b.body.eye())
	var key := room.suspend(b.id,1000)
	var original := mode.bracket.snapshot()
	var remain: int = mode._saved_time
	var stored := a.body.position
	var life := b.life
	var before := shots
	_check(mode.status.stage == Phase.WAIT and mode.frozen(a) and mode.frozen(b), "immediate pause")
	for i in 12:
		_shoot(a)
		room._apply_hit(a,b,200,0,a.body.eye())
		_step()
	_check(mode.bracket.snapshot() == original and a.body.hp == 68 and b.body.hp == 100, "preserve results and health")
	_check(a.body.position == stored and shots == before and not a.queue, "no movement or shooting during pause")
	_check(room.reclaim(key,312,3000), "reclaim")
	_step()
	_check(mode.status.stage == Phase.RESUME and b.id == 312 and b.life == life and mode.frozen(a), "stable slot")
	_shoot(a)
	_until()
	_check(mode.status.stage == Phase.PLAY and mode.status.until == room.tick+remain, "clock resumed")
	_check(a.body.hp == 68 and a.kills == 1 and b.deaths == 1 and shots == before, "restored ledger")
	_snapshot()
	key = room.suspend(a.id,9000)
	room.expire_reservations(9000 + Room.RETURN_MS)
	_check(room.phase == Rules.RESULTS and mode.winner == b.slot, "timeout forfeits final")
	_check(not room.reclaim(key,412,10000+Room.RETURN_MS), "expired seat")
	_snapshot()

func _queued_exit() -> void:
	_start(4)
	_play()
	var later := mode.by_slot(mode.bracket.games[1].first) as Room.Fighter
	var key := room.suspend(later.id,1000)
	_win(0)
	_until()
	_check(mode.status.stage == Phase.WAIT and mode.pair.has(later.slot), "wait for next pair")
	_check(room.reclaim(key,501,1500), "next pair reconnects")
	_step()
	_check(mode.status.stage == Phase.RESUME, "short restart")
	var again := room.suspend(later.id,2000)
	_check(room.reclaim(again,609,2200), "second reconnect")
	_step()
	_until()
	_check(mode.status.stage == Phase.READY and room._seconds == 3, "original phase after repeated pause")
	_play()
	_win(1)
	var retired := mode.by_slot(mode.bracket.games[-1].first) as Room.Fighter
	room.depart(retired.id)
	_check(room.phase == Rules.RESULTS and room._winner == mode.bracket.games[-1].second, "finalist leaves in interval")
	_snapshot()

func _leaves() -> void:
	_start(5)
	_play()
	var a := mode.by_slot(mode.pair[0]) as Room.Fighter
	var idle: Room.Fighter
	for f in room.fighters.values():
		if f.eliminated:
			idle = f
			break
	var key := room.suspend(idle.id,1000)
	_check(mode.status.stage == Phase.PLAY, "spectator does not pause duel")
	_check(room.reclaim(key,815,1001), "spectator back")
	room.depart(idle.id)
	_check(mode.status.stage == Phase.PLAY and mode.bracket.labels.has(idle.slot), "leaving spectator")
	_snapshot()
	room.depart(a.id)
	_check(mode.status.stage == Phase.BREAK or mode.done, "explicit forfeit")
	_snapshot()
	var steps := 0
	while room.phase == Rules.LIVE and steps < 8:
		_play()
		_win(0)
		steps += 1
	_check(room.phase == Rules.RESULTS, "finished after exits")
	var owner := -1
	for id in room.members:
		if room.members[id].id == room.host:
			owner = id
	_check(room.act(owner,"lobby",{}).is_empty() and not room.state().has("bracket"), "back to room")
	_check(room.act(owner,"config",Rules.defaults()).is_empty(), "switch back to classic")
	for id in room.members.keys():
		room.depart(id)
	_check(room.host == 0 and room.variant == null and room.round_id == 0, "empty and clean")

func _physics_process(_dt: float) -> bool:
	task += 1
	if task <= 7:
		_tournament(task+1)
	elif task == 8:
		_timeouts()
	elif task == 9:
		_recovery()
	elif task == 10:
		_leaves()
	elif task == 11:
		_queued_exit()
	else:
		if not failures:
			print("PASS tournament ",checks," checks, largest room state ",largest," / ",Wire.PACKET_LIMIT," bytes")
		quit(1 if failures else 0)
	return false
