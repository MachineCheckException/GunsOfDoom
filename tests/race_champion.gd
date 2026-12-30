extends "res://tests/gun_race.gd"
## Server-driven opening role in the example three-person evening.

func _ready_round(card: int) -> void:
	check(room.act(1, "lobby", {}).is_empty(), "back to lobby")
	check(room.act(1, "config", Rules.preset(card)).is_empty(), "choose next card")
	for peer in room.members:
		if peer > 1:
			check(room.act(peer, "ready", {"ready": true}).is_empty(), "ready")
	check(room.act(1, "start", {}).is_empty(), "start")
	room.tick = room.start_tick
	room.step(DT)
	check(room.phase == Rules.LIVE, "next match live")

func _run() -> void:
	await physics_frame
	room.admit(1, "Первый")
	_begin(Rules.QUICK_RACE, 3)
	var champion: int = room.members[3].id
	for i in room.rules.limit:
		room.tick += 70
		_kill(room.fighters[3], room.fighters[2])
	room.step(DT)
	check(room.phase == Rules.RESULTS and room.race_champion == champion, "previous champion")
	var reservation := room.suspend(3, 900)
	check(room.reclaim(reservation, 33, 1400), "reconnect before card")
	# Simulate a full rotation already favouring the other two players.
	room.role_starts[Rules.JUGGER] = {champion: 1}
	_ready_round(Rules.JUGGER)
	var owner := room.fighters[33]
	check(room.variant.status.star == owner.slot and owner.body.weapon == Guns.RIVET, "identity, not peer")
	check(room.variant.following_race and room.variant.status.detail.contains("гонки"), "reason")
	check(room.role_starts[Rules.JUGGER][champion] == 2 and room.race_champion == 0, "one turn counted")
	check(not Packet.state(Packet.packets(room.state())[0], champion).is_empty(), "role notice on wire")
	room._finish(Rules.LIMIT, owner.slot)
	_ready_round(Rules.JUGGER)
	check(not room.variant.following_race and room.variant.status.star != owner.slot, "ordinary rotation resumes")
	room._finish(Rules.LIMIT, room.variant.status.star)
	_ready_round(Rules.GUN_GAME)
	_kill(room.fighters[33], room.fighters[2])
	room.tick = room.start_tick + 300 * 70
	room.step(DT)
	check(room.phase == Rules.RESULTS and room.race_champion == champion, "timed race winner")
	room.depart(33)
	check(room.race_champion == 0, "departure revokes pending role")
	room.admit(4, "Новый")
	_ready_round(Rules.QUICK_RACE)
	room.tick = room.start_tick + 300 * 70
	room.step(DT)
	check(room.phase == Rules.RESULTS and room.race_champion == 0, "no priority after a tie")
	_ready_round(Rules.QUICK_RACE)
	_kill(room.fighters[2], room.fighters[1])
	room._finish(Rules.TIME, room.fighters[2].slot)
	_ready_round(Rules.INFECTED_BOTS)
	check(room.race_champion == 0, "intervening match expires privilege")
	if not failed:
		print("PASS race champion ", checks, " identity, leave, tie, expiry and rotation")
	quit(int(failed))
