extends Node
## Standalone offline probe. The Android export has a distinct package and
## no internet permission. Desktop harnesses opt into simulated touch.
const Battle = preload("res://tools/avd_probe/battle.gd")
const Drill = preload("res://tools/avd_probe/control_drill.gd")
const ProbePanel = preload("res://tools/avd_probe/panel.gd")
const Cycles = preload("res://tools/avd_probe/arena_cycles.gd")
const Resume = preload("res://tools/avd_probe/resume_drill.gd")
const LEVELS := ["low", "medium", "high"]
const PLANS := {
	"quick": [[0,1,2],30], "long": [[0,2],900], "low15": [[0],900], "high15": [[2],900],
	"checks": [[0,1,2],0], "full": [[0,1,2],30], "continuity": [[0,2],0],
}
const HEADERS := ["tier","second","ticks","frames","fps","median_ms","p95_ms","max_ms","over_100","actors",
	"projected","unblocked","shots","clouds","blasts","draw_calls","primitives","static_bytes","texture_bytes",
	"video_bytes","nodes","resources","battery_pct","power_state","thermal_c"]
var panel := ProbePanel.new()
var data := {}
var plan := ""
var tier := ""
var seconds := 0
var active
var csv: FileAccess
var folder := "user://probe"
var captures := ""
var headless := DisplayServer.get_name() == "headless"
var manual := "--manual-draw" in OS.get_cmdline_user_args()
var last_draw := 0
var completed := false
var started := 0
var _interrupted := false

func _arg(key: String, fallback := "") -> String:
	var args := OS.get_cmdline_user_args()
	var i := args.find(key)
	return args[i+1] if i >= 0 and i+1 < args.size() else fallback

func _ready() -> void:
	var canvas := CanvasLayer.new()
	canvas.layer = 112
	add_child(canvas)
	canvas.add_child(panel)
	plan = _arg("--probe", ProjectSettings.get_setting("probe/plan","quick"))
	if not OS.has_feature("android"):
		folder = _arg("--probe-out", folder)
		captures = _arg("--probe-photos")
		if not captures.is_empty():
			DirAccess.make_dir_recursive_absolute(captures)
	started = Time.get_ticks_usec()
	last_draw = started
	data = {"format":1, "plan":plan, "started_utc":Time.get_datetime_string_from_system(true),
		"platform":OS.get_name(), "revision":ProjectSettings.get_setting("probe/revision","unversioned"),
		"package":ProjectSettings.get_setting("probe/package","desktop"), "renderer":RenderingServer.get_video_adapter_name(),
		"godot":Engine.get_version_info().string, "manual_draw":manual, "headless":headless, "fps_limit":60,
		"transport":"in_memory", "input":"scripted_touch", "audio":"muted", "debug":OS.is_debug_build(), "profiles":[], "errors":[],
		"interrupted":false, "complete":false, "success":false}
	if not PLANS.has(plan) or (not OS.has_feature("android") and "--touch" not in OS.get_cmdline_user_args()):
		_fault("select a probe profile and --touch")
		get_tree().quit(2)
		return
	seconds = PLANS[plan][1]
	if DirAccess.make_dir_recursive_absolute(folder) != OK:
		_fault("result directory unavailable")
		get_tree().quit(2)
		return
	csv = FileAccess.open(folder.path_join("samples.csv"), FileAccess.WRITE)
	if not csv:
		_fault("samples.csv unavailable")
		get_tree().quit(2)
		return
	csv.store_csv_line(PackedStringArray(HEADERS))
	if not headless:
		Engine.max_fps = 60
		if not manual:
			RenderingServer.frame_post_draw.connect(_frame)
	_emit("BEGIN", data)
	_save()
	_suite.call_deferred()

func _emit(event: String, state: Dictionary) -> void:
	print("AVD_PROBE ", event, " ", JSON.stringify(state))

func _fault(message: String) -> void:
	data.errors.append(message)
	_emit("ERROR", {"tier":tier, "message":message})

func _save() -> void:
	var dest := folder.path_join("summary.json")
	var tmp := dest + ".tmp"
	var file := FileAccess.open(tmp, FileAccess.WRITE)
	if file:
		file.store_line(JSON.stringify(data, "  "))
		file.flush()
		var ok := file.get_error() == OK
		file.close()
		if ok and DirAccess.rename_absolute(tmp, dest) == OK:
			return
	_fault("summary.json unavailable")

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED and not completed and OS.has_feature("android") and not data.is_empty():
		data.interrupted = true
		if not _interrupted:
			_fault("app suspended; frame measurements are interrupted")
		_interrupted = true
		if csv:
			csv.flush()
		_save()
	elif what == NOTIFICATION_APPLICATION_RESUMED:
		last_draw = Time.get_ticks_usec()

func _physics_process(_delta: float) -> void:
	if active:
		active.tick()

func _process(delta: float) -> void:
	if headless or manual:
		if not headless:
			RenderingServer.force_draw(false,delta)
		_frame()
	elif active and Time.get_ticks_usec() - last_draw > 30000000:
		_fault("renderer produced no frame for 30 s")
		active.complete = true
		last_draw = Time.get_ticks_usec()

func _frame() -> void:
	last_draw = Time.get_ticks_usec()
	if active:
		active.frame(last_draw)

func _wait_for(job) -> void:
	await get_tree().physics_frame
	last_draw = Time.get_ticks_usec()
	active = job
	while not job.complete:
		await get_tree().process_frame
	active = null

func _sample(row: Dictionary) -> void:
	row.tier = tier
	var fields := PackedStringArray()
	for key in HEADERS:
		fields.append("" if row[key] == null else str(row[key]))
	csv.store_csv_line(fields)
	var second := floori(row.second)
	if second % 5 == 0 or second >= seconds:
		csv.flush()
		_emit("SAMPLE", row)
	var fps := "simulation" if row.fps == null else "%.1f fps   p95 %.1f ms" % [row.fps,row.p95_ms]
	panel.update("%s    %d/%d s    %s    %d actors" % [tier.to_upper(),second,seconds,fps,row.actors], row.second / seconds)

func _photo(label: String) -> void:
	if headless or captures.is_empty():
		return
	for i in 2:
		await get_tree().process_frame
		RenderingServer.force_draw(false)
	get_viewport().get_texture().get_image().save_png(captures.path_join(label + ".png"))

func _profile(level: int) -> void:
	tier = LEVELS[level]
	var errors_before: int = data.errors.size()
	panel.update(tier.to_upper() + "   /   testing touch input",0)
	var controls := Drill.new()
	controls.setup(self,level,2,headless)
	await _wait_for(controls)
	var response := controls.result()
	for error in response.errors:
		_fault(tier + " controls " + error)
	_emit("INPUT", {"tier": tier, "flash": response.flash, "confirmation": response.confirmation,
		"count":response.actions.size(), "errors":response.errors.size()})
	controls.dispose()
	await get_tree().process_frame
	var row := {"tier":tier,"controls":response}
	if seconds:
		panel.update(tier.to_upper() + "   /   warming 60 operators",0)
		var fight := Battle.new()
		fight.setup(self,level,seconds,headless)
		fight.sample.connect(_sample)
		await _wait_for(fight)
		row.battle = fight.result()
		for error in row.battle.errors:
			_fault(tier + " battle " + error)
		await _photo(tier)
		fight.dispose()
		await get_tree().process_frame
		var r: Dictionary = row.battle
		_emit("BATTLE", {"tier":tier,"seconds":r.seconds,"overall":r.overall,"first":r.first,"last":r.last,
			"shots":r.shots,"clouds":r.clouds,"blasts":r.blasts,"actors":r.actors,"unblocked":r.unblocked,
			"ticks":r.ticks,"physics_hz":r.physics_hz,"scale":r.scale,"size":r.size,"errors":r.errors.size()})
	if plan in ["full","continuity"]:
		panel.update(tier.to_upper() + "    /    restoring 6 sessions", 0)
		var recovery := Resume.new()
		row.recovery = await recovery.run(self, level, tier)
		if row.recovery.errors or row.recovery.runs.size() != 6:
			_fault(tier + " session restoration")
		await get_tree().process_frame
		panel.update(tier.to_upper() + "    /    10 arena changes and rematches", .5)
		var cycles := Cycles.new()
		row.churn = await cycles.run(self, level, tier)
		if row.churn.errors or row.churn.pairs.size() != 10:
			_fault(tier + " rematch lifecycle")
		await get_tree().process_frame
	row.success = data.errors.size() == errors_before
	data.profiles.append(row)
	_save()

func _suite() -> void:
	for level: int in PLANS[plan][0]:
		await _profile(level)
	csv.flush()
	if csv.get_error() != OK:
		_fault("samples.csv failed during write")
	csv.close()
	csv = null
	completed = true
	data.complete = true
	data.wall_seconds = (Time.get_ticks_usec() - started) / 1000000.0
	data.success = data.errors.is_empty()
	_save()
	data.success = data.errors.is_empty()
	if RenderingServer.frame_post_draw.is_connected(_frame):
		RenderingServer.frame_post_draw.disconnect(_frame)
	panel.show_report(data)
	_emit("DONE", {"success":data.success,"errors":data.errors.size(),"profiles":data.profiles.size(),
		"wall_seconds":data.wall_seconds,"summary":folder.path_join("summary.json")})
	await _photo("report")
	if headless or "--probe-quit" in OS.get_cmdline_user_args():
		get_tree().quit(0 if data.success else 1)
	else:
		Engine.max_fps = 10
		set_physics_process(false)
		set_process(false)
