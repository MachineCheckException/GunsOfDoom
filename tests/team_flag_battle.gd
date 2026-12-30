extends "res://tests/team_drill.gd"
## Short deterministic scrimmages. This test harness owns loose/captured
## state, to exercise the planner before the complete mode is enabled.
var taken := 0
var delivered := 0
var recovered := 0
var lost := 0
var kills := 0

func _exercise() -> void:
	var teams := [_spawn(0, 3), _spawn(1, 3)]
	var homes: Array[Vector3] = [goals.red, goals.yellow]
	var loose := homes.duplicate()
	var returns_at := [0, 0]
	var runners: Array[Room.Fighter] = [null, null]
	var refresh := true
	var previous := delivered
	var pickups := taken
	for i in (8400 if extended else 4550):
		if i % 35 == 0 or refresh:
			for side in 2:
				var slot := runners[side].slot if runners[side] else -1
				tactics.flag(side, loose[side], loose[1 - side], slot)
			refresh = false
		_tick()
		for side in 2:
			var away := 1 - side
			var carrier := runners[side]
			if carrier and carrier.body.hp <= 0:
				loose[away] = carrier.body.position
				returns_at[away] = i + 1050
				runners[side] = null
				lost += 1
				refresh = true
			if returns_at[side] and i >= returns_at[side]:
				loose[side] = homes[side]
				returns_at[side] = 0
				refresh = true
			for member: Room.Fighter in teams[side]:
				if member.body.hp <= 0:
					continue
				var feet := member.body.position
				if returns_at[side] and feet.distance_to(loose[side]) < 0.9:
					loose[side] = homes[side]
					returns_at[side] = 0
					recovered += 1
					refresh = true
				if not runners[side] and loose[away].is_finite() and feet.distance_to(loose[away]) < 0.9:
					runners[side] = member
					loose[away] = Vector3.INF
					returns_at[away] = 0
					taken += 1
					refresh = true
			carrier = runners[side]
			if carrier and loose[side] == homes[side] and carrier.body.position.distance_to(homes[side]) < 0.9:
				runners[side] = null
				loose[away] = homes[away]
				delivered += 1
				refresh = true
		if delivered - previous >= 2:
			break
	var frags := room.scores[0] + room.scores[1]
	kills += frags
	print("FLAG FIGHT arena=",arena," captures=",delivered-previous," pickups=",taken-pickups," kills=",frags)
	_check(frags > 0, "no firefight")
	_check(taken > pickups, "no flag was taken")
	if trial == maps.size() - 1:
		_check(taken > 0 and delivered > 0 and lost > 0, "missing pickup, delivery or drop in series")

func _result() -> String:
	return "FLAG BATTLES pickups=%d deliveries=%d drops=%d recoveries=%d kills=%d" % [taken, delivered, lost, recovered, kills]
