extends SceneTree
## Validate persisted results, including headless timing semantics and CSV.
var errors := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		printerr("PROBE_CHECK ", label)
		errors += 1

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1:
		printerr("Pass report directory after --")
		quit(2)
		return
	var root_dir := args[0]
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(root_dir.path_join("summary.json")))
	var rows := FileAccess.open(root_dir.path_join("samples.csv"), FileAccess.READ)
	if not parsed is Dictionary or not rows:
		printerr("Missing summary or samples")
		quit(2)
		return
	var data: Dictionary = parsed
	check(data.package == "org.duskrelay.avdprobe" and data.complete and data.success and
			not data.interrupted and data.errors.is_empty(), "run integrity")
	var plans := {"full":[3,30], "quick":[3,30], "long":[2,900], "low15":[1,900], "high15":[1,900],
			"checks":[3,0], "continuity":[2,0]}
	check(data.profiles.size() == plans[data.plan][0], "profile count")
	var duration: int = plans[data.plan][1]
	var headings := rows.get_csv_line()
	var last := {}
	var totals := {}
	while not rows.eof_reached():
		var values := rows.get_csv_line()
		if values.size() == 1 and values[0].is_empty():
			break
		check(values.size() == headings.size(), "bad CSV line")
		if values.size() != headings.size():
			continue
		var key := values[0]
		check(values[1].to_float() > last.get(key,-1.0), "CSV order")
		last[key] = values[1].to_float()
		totals[key] = totals.get(key,0) + values[3].to_int()
		check(values[headings.find("actors")] == "59", "roster")
		if data.headless:
			check(values[headings.find("fps")].is_empty(), "headless must not claim FPS")
	check(last.size() == (data.profiles.size() if duration else 0), "CSV profiles")
	var seen := []
	for p: Dictionary in data.profiles:
		check(p.success and p.controls.errors.is_empty() and p.controls.actions.size() == 8 and p.tier not in seen, "gestures")
		seen.append(p.tier)
		for action: Dictionary in p.controls.actions:
			check(action.shot_tick == 1 and action.hit_tick == 5 and action.drift_ticks == 0, "response ticks")
		if data.plan in ["full","continuity"]:
			check(p.recovery.runs.size() == 6 and p.churn.pairs.size() == 10 and not p.recovery.errors and not p.churn.errors, "lifecycle")
			for pair: Dictionary in p.churn.pairs:
				check(not pair.models and not pair.voices and not pair.peers and not pair.queued, "stale room")
		if not duration:
			continue
		var b: Dictionary = p.battle
		check(b.seconds >= duration and last.get(p.tier,0) >= duration and b.actors == 59 and b.shots == 2 * b.ticks,
				"duration, simulation and events")
		check(b.window_seconds == minf(120,duration*.5) and b.errors.is_empty(), "window")
		if data.headless:
			check(b.overall.is_empty() and b.measurement == "simulation" and b.ticks == duration * 70, "simulation mode")
		else:
			check(b.overall.frames == totals[p.tier] and b.overall.frames == b.fire.frames + b.smoke.frames + b.explosions.frames,
					"frame accounting")
			check(b.first.frames > 0 and b.last.frames > 0 and b.overall.p95_ms >= b.overall.median_ms, "percentiles")
	print("PASS " if not errors else "FAIL ", "probe files ", data.plan, " ", seen, " errors=",errors)
	quit(int(errors > 0))
