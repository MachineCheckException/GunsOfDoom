extends "res://tests/short_modes.gd"
## Replace only the local host in this fixture. The public mode still
## requires a human. All four seats now run regular server bots.
const Escape = preload("res://logic/escape_match.gd")
const HZ := Escape.HZ
func _run() -> void:
	var wins := [0,0,0]
	var exits := [0,0]
	var contested := 0
	var min_duration := 9999
	var max_duration := 0
	var mean := 0
	var samples := 200 if "--extended" in OS.get_cmdline_user_args() else 40
	var times: Array[int] = []
	for game in samples:
		room._rng.seed = 123456 + game
		for i in room._brains.size():
			room._brains[i]._pilot._rng.seed = 934567 + game * 100 + i
		begin(Rules.preset(Rules.ESCAPE),1)
		var mode: Escape = room.variant
		room._replace(room.fighters[1],-1)
		var site := -1
		var drops := 0
		var last := -1
		for i in 300 * HZ:
			room.tick += 1
			room.step(DT)
			var active := Escape.Plan.site(mode.status.stage)
			if active >= 0:
				site = active
			if mode.status.stage == Escape.Plan.DROPPED and last != mode.status.stage:
				drops += 1
			last = mode.status.stage
			if room.phase == Rules.RESULTS:
				break
		var duration := roundi((room.tick-room.start_tick)/float(HZ))
		mean += duration
		times.append(duration)
		if drops: contested += 1
		min_duration = mini(duration, min_duration)
		max_duration = maxi(duration, max_duration)
		wins[(2 if mode.winner<0 else mode.winner)] += 1
		if site>=0 and mode.winner>=0: exits[site] += 1
		print("TRIAL ",game," t=",duration," gate=",site," side=",mode.winner," drops=",drops)
	times.sort()
	check(exits[0] > 0 and exits[1] > 0, "both routes")
	check(wins[0] > 0 and wins[1] > 0, "both winners")
	check(contested > 0 and max_duration <= 300, "interceptions and timeout")
	print("FAIL " if failed else "PASS ", "scrims n=",samples," avg=",mean/float(samples)," low=",min_duration," median=",times[(samples - 1) >> 1]," p95=",times[ceili(samples * 0.95) - 1]," high=",max_duration," contested=",contested," wins=",wins," exits=",exits)
	quit(int(failed))
