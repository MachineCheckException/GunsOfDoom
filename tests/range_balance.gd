extends SceneTree
## Repeatable exercises on the real firing line. The reticle tracks a chosen
## height and counters deterministic recoil. It never removes weapon spread.
## --full runs every combination, --csv /path/report.csv also exports pairs.
const Drill = preload("res://logic/range_drill.gd")
const Gear = Drill.Gear
const Rules = Drill.Rules
const Data = Drill.Data
const Runner = Drill.Runner
const InputFrame = preload("res://logic/controls.gd")
const Sound = preload("res://logic/sound.gd")
const ZONES := ["body", "head", "legs"]
const HEIGHTS := [1.12,1.60,.12]
const LIMIT := Gear.HZ * 8
const HEADER := ["weapon","metres","shield","rail","aim_at","result","shots","hits","pellets","contacts",
		"open_hits","open_shots","reloads","first_hit_to_kill_ticks","trigger_to_kill_ticks","miss_result",
		"miss_shots","miss_hits","miss_reloads","miss_to_kill_ticks","extra_ticks",
		"body_contacts","head_contacts","leg_contacts","damage"]
var actor: Runner
var drill := Drill.new()
var sound := Sound.new()
var space: PhysicsDirectSpaceState3D
var report: FileAccess
var failures := 0
var pairs := 0
var counts := {"kill":0,"timeout":0,"out_of_range":0}
var full := false

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var csv := args.find("--csv")
	full = "--full" in args or csv >= 0
	if csv >= 0:
		if csv+1 < args.size():
			report = FileAccess.open(args[csv+1],FileAccess.WRITE)
		if not report:
			printerr("FAIL provide a writable --csv path")
			quit(1)
			return
		report.store_csv_line(HEADER)
	var gallery := preload("res://art/range/structure.tscn").instantiate()
	gallery.collision_layer = Data.MASK
	root.add_child(gallery)
	var node := preload("res://scenes/player.tscn").instantiate()
	node.set_script(Runner)
	actor = node
	sound.muted = true
	root.add_child(sound)
	root.add_child(actor)
	actor.world_mask.call_deferred(Data.MASK)

func _check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL range balance ", why)

func _point(zone: int, elapsed: float) -> void:
	var gun := actor.weapon
	var lift := Vector3.UP * float(HEIGHTS[zone])
	var sight := drill.target + lift - actor.eye()
	var projectile := gun in [Rules.BOLT,Rules.HAMMER]
	var pitch := 0.0
	for i in (3 if projectile else 1):
		var flat := Vector2(sight.x,sight.z).length()
		pitch = atan2(sight.y,flat)
		if gun == Rules.HAMMER:
			var v2 := Gear.HAMMER_SPEED * Gear.HAMMER_SPEED
			var g := Gear.gravity(gun)
			var disc := v2*v2 - g*(g*flat*flat + 2.0*sight.y*v2)
			if disc >= 0:
				pitch = atan2(v2-sqrt(disc),g*flat)
		if not projectile or not drill.moving:
			break
		var shift := flat / (Gear.speed(gun) * cos(pitch))
		sight = Data.position(drill.metres,elapsed + shift,true) + lift - actor.eye()
	var drift := actor.ballistics.aim()
	actor.yaw = atan2(sight.z,sight.x) - drift.x
	actor.pitch = clampf(pitch - drift.y,-1.49,1.49)

func _trial(gun: int, distance: int, shield: int, moving: bool, zone: int, miss: bool) -> Dictionary:
	var result := {"state":"out_of_range", "shots":0,"hits":0,"contacts":0,"pellets":0,
			"open_hits":0,"open_shots":0,"reloads":0,"ttk":-1,"time":-1,"zones":Vector3i.ZERO,"damage":0}
	if gun not in [Rules.BOLT,Rules.HAMMER] and distance - Drill.Zones.BODY_RADIUS >= Rules.shot_range(gun):
		return result
	_check(drill.configure(gun,distance,shield,moving), "invalid loadout")
	drill.reset(true)
	actor.reset_inventory(true)
	actor.weapon = gun
	actor.reset(Data.START)
	var cmd := InputFrame.new()
	cmd.aim = Rules.supports_aim(gun)
	for i in 44:
		actor.run_tick(cmd,Gear.DT,sound)
	var first := true
	var shots := 0
	var r := drill.report
	for tick in LIMIT:
		cmd.shoot = not actor.trigger_locked
		actor.run_tick(cmd,Gear.DT,sound)
		drill.tick(Gear.DT)
		if r.kills:
			break
		if not actor.wants_shot(cmd.shoot):
			continue
		_point(zone,(tick+1)*Gear.DT)
		if first and miss:
			# Put the full volley into the side wall. Pay the ordinary
			# cadence, magazine, recoil and reload costs of this mistake.
			actor.yaw = 0.0
			actor.pitch = 0.0
		drill.fire(space,actor.eye(),actor.shot_directions())
		actor.kick_weapon()
		shots += 1
		first = false
		result.reloads += int(actor.reload_ticks > 0 and not r.kills)
		if r.kills:
			break
	_check(r.shots == shots and r.hits <= shots and r.contacts <= r.pellets, "accounting")
	_check(not miss or r.hits < shots, "forced miss hit")
	result.state = "kill" if r.kills == 1 else "timeout"
	result.shots = shots
	result.hits = r.hits
	result.contacts = r.contacts
	result.pellets = r.pellets
	result.open_hits = r.opening_hits
	result.open_shots = r.opening_shots
	result.zones = r.zones
	result.damage = r.damage
	if r.kills:
		result.ttk = roundi(r.last_ttk * Gear.HZ)
		result.time = roundi(r.last_time * Gear.HZ)
		_check(result.time >= result.ttk and result.ttk >= 0 and r.damage == 100 + shield, "time or health")
	return result

func _pair(gun: int, distance: int, shield: int, moving: bool, zone: int) -> void:
	var a := _trial(gun,distance,shield,moving,zone,false)
	var b := _trial(gun,distance,shield,moving,zone,true)
	var cost := ""
	if a.time >= 0 and b.time >= 0:
		cost = str(b.time - a.time)
	counts[a.state] += 1
	pairs += 1
	if gun == 1 and distance == 10 and zone == 0 and not moving and shield == 0:
		_check(a.shots == 5 and a.ttk == 40 and b.shots == 6 and cost == "10", "PULSE reference")
	if report:
		var row := PackedStringArray()
		for value in [Rules.weapon_name(gun),distance,shield,int(moving),ZONES[zone],a.state,a.shots,a.hits,
				a.pellets,a.contacts,a.open_hits,a.open_shots,a.reloads,a.ttk,a.time,b.state,b.shots,b.hits,
				b.reloads,b.time,cost,a.zones.x,a.zones.y,a.zones.z,a.damage]:
			row.append(str(value))
		report.store_csv_line(row)

func _physics_process(_dt: float) -> bool:
	if not actor or actor.get_physics_process_delta_time() <= 0:
		return false
	space = actor.get_world_3d().direct_space_state
	for gun in range(1,Rules.WEAPON_COUNT+1):
		if not full:
			_pair(gun,1 if gun == Rules.BLADE else 10,0,false,0)
			_pair(gun,5,50,true,1)
			continue
		for distance in Data.DISTANCES:
			for shield in Data.SHIELDS:
				for moving in [false,true]:
					for zone in 3:
						_pair(gun,distance,shield,moving,zone)
	_check(pairs == Rules.WEAPON_COUNT * (108 if full else 2), "incomplete run")
	if report:
		report.close()
	print("FAIL " if failures else "PASS ", "range balance, pairs=",pairs, " shots-to-kill trials=",counts," errors=",failures)
	quit(1 if failures else 0)
	return true
