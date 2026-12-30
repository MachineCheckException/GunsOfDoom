extends SceneTree
## Exercise the same rig functions as a client, without a socket or display.
const Hands = preload("res://logic/view_weapon.gd")
const Motion = Hands.Motion
const Rival = preload("res://logic/rival.gd")
const Runner = preload("res://logic/runner.gd")
const Ballistics = preload("res://logic/ballistics.gd")
const Wire = preload("res://logic/net_wire.gd")
var player: Runner
var hands: Hands
var failed := false

func _initialize() -> void:
	_drive.call_deferred()

func _check(ok: bool, why: String) -> void:
	if not ok:
		if not failed:
			printerr("FAIL weapon rig: ", why, " weapon=", player.weapon, " reload=", player.reload_ticks)
		failed = true

func _models() -> void:
	_check(Hands.GUNS.size() == Ballistics.WEAPON_COUNT, "asset count")
	var pulse := Hands.PULSE.instantiate()
	var original: Mesh = pulse.find_child("PulseFrame", true, false).mesh
	var total := 0
	for part in Hands._pulse_parts:
		total += part.surface_get_array_index_len(0)
	_check(total == original.surface_get_array_index_len(0), "pulse faces preserved")
	_check(Hands._pulse_parts[1].surface_get_array_index_len(0) == 564 * 3 and
		Hands._pulse_parts[2].surface_get_array_index_len(0) == 216 * 3, "pulse cell and lug isolated")
	pulse.free()
	for id in [3, 4, Ballistics.PISTOL, Ballistics.RIVET]:
		var gun := hands._weapons[id - 1]
		var frame := gun.find_child("*Frame", true, false) as MeshInstance3D
		var cell := gun.find_child("*Magazine", true, false) as MeshInstance3D
		var bolt := gun.find_child("*Bolt", true, false) as MeshInstance3D
		_check(frame and cell and bolt, "rigid assemblies")
		var bounds := frame.mesh.get_aabb()
		_check(absf(bounds.position.z - Hands.MUZZLES[id - 1].z) < 0.004, "flash aligned to barrel")
		if id == Ballistics.PISTOL:
			_check(bounds.size.z < 0.28 and cell.mesh.get_aabb().get_center().z > 0.0, "grip magazine")
		elif id == Ballistics.RIVET:
			var box := cell.mesh.get_aabb()
			_check(bounds.size.z > 1.05 and bounds.end.y > 0.15, "heavy jacket and open optic")
			_check(box.position.x < -0.12 and box.position.y < -0.20 and box.end.y > 0, "box and exposed feed")
		else:
			_check(bounds.size.z < 0.68 if id == 3 else bounds.size.z > 1.15 and bounds.end.y > 0.15,
				"compact receiver or long optic")
		for part in [frame, cell, bolt]:
			_check(part.mesh.get_surface_count() == 1 and part.mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR] != null,
				"single painted surface per part")

func _pistol() -> void:
	player.weapon = Ballistics.PISTOL
	hands.pose(player, 0.0, 0)
	var wrist := hands._support.transform * Hands.HAND_STOP
	_check(wrist.is_equal_approx(Hands.PISTOL_GRIP), "support hand on grip")
	var cadence := Ballistics.cooldown_ticks(player.weapon) / float(Wire.HZ)
	for shot in 2:
		var start := cadence * shot
		player.muzzle = 1.0
		hands.pose(player, start, 0)
		_check(hands._bursts[0].visible and hands._bursts[0].scale.x < 0.5, "short pistol flash")
		player.muzzle = 0.0
		if shot == 1:
			# Auto-reload must not cancel the final casing or slam the slide shut.
			player.reload_ticks = Ballistics.reload_duration(player.weapon) - 2
		hands.pose(player, start + 0.030, 0)
		var spent := hands._brass[shot]
		_check(spent.visible and hands._bolt.position.z > 0.050, "ejection at full slide travel")
		var shell := spent.global_transform
		player.camera.position.x += 0.01
		hands.pose(player, start + 0.030, 0)
		_check(shell.is_equal_approx(spent.global_transform), "case independent of camera")
		player.camera.position.x -= 0.01
		hands.pose(player, start + 0.12, 0)
		_check(is_zero_approx(hands._bolt.position.z), "spring return before next shot")
	player.reload_ticks = 0
	_check(hands._brass[0].visible and hands._brass[1].visible, "overlapping ejections")
	hands.pose(player, 1.0, 0)
	_check(not hands._brass[0].visible and not hands._brass[1].visible, "spent cases retired")

func _rivet() -> void:
	player.weapon = Ballistics.RIVET
	_check(player.ammo() == 100 and Ballistics.reload_duration(player.weapon) == 245, "100-round box, 3.5 s reload")
	var cadence := Ballistics.cooldown_ticks(player.weapon, Ballistics.RAMP_MAX)
	var pool := hands._brass.size()
	var start := hands._round
	for shot in pool:
		var now := 2.0 + float(shot * cadence) / Wire.HZ
		player.muzzle = 1.0
		hands.pose(player, now, 0)
		_check(hands._bursts[0].visible and hands._bursts[0].scale.x > 1, "heavy flash")
		player.muzzle = 0.0
		hands.pose(player, now + 0.025, 0)
		var spent := hands._brass[(start + shot) % pool]
		_check(spent.visible and hands._bolt.position.z > 0.040, "short firing stroke and ejection")
		hands.pose(player, now + float(cadence) / Wire.HZ, 0)
		_check(is_zero_approx(hands._bolt.position.z), "return before the next shot at full rate")
	_check(hands._round == start, "reused brass pool")
	hands.pose(player, 3.0, 0)
	for spent in hands._brass:
		_check(not spent.visible, "pooled case retired")

func _cycle(id: int) -> void:
	player.weapon = id
	# A dry reload includes the full charging stroke.
	player.magazines[id - 1] = 0
	player.muzzle = 1.0
	hands.pose(player, 0.0, 0, 0)
	_check(hands._shown == id and hands._weapons[id - 1].visible, "equipped")
	_check(hands.to_local(hands.muzzle_position()).is_equal_approx(Hands.MUZZLES[id - 1]), "local muzzle")
	_check(hands._bursts[0].visible == (id != 2) and hands._bursts[1].visible == (id == 2), "flash choice")
	player.muzzle = 0.0
	var total := Ballistics.reload_duration(id)
	player.tick_reload(true)
	for tick in range(total + 1):
		var now := tick / Wire.HZ
		hands.pose(player, now, 0, 0)
		var wrist := hands._support.transform * Hands.HAND_STOP
		var action := hands._bolt.position.z
		_check(hands.transform.is_finite() and wrist.is_finite(), "finite transforms")
		if tick == roundi(total * 0.275) and id != 2:
			var grip: Vector3 = hands._magazine.transform * Hands.MAG_GRIPS[id - 1]
			_check(wrist.distance_to(grip) < 0.002 and hands._magazine.position.y < -0.13, "hand follows removal")
		if tick == roundi(total * 0.48):
			if id == 2:
				_check(hands._loading[0].visible and hands._loading[1].visible, "pair of cartridges")
			else:
				var grip: Vector3 = hands._spare.transform * Hands.MAG_GRIPS[id - 1]
				_check(hands._spare.visible and not hands._magazine.visible and wrist.distance_to(grip) < 0.002,
					"fresh magazine held")
			var fixed := hands._support.transform
			hands.pose(player, now, 0, 0)
			_check(hands._support.transform.is_equal_approx(fixed), "pose idempotence")
		if tick == ceili(total * 0.60):
			_check(not hands._loading[0].visible and not hands._spare.visible, "feed complete")
			if id != 2:
				_check(hands._magazine.visible and hands._magazine.transform == Transform3D.IDENTITY, "seated")
		if tick == roundi(total * 0.80):
			_check(action > Hands.BOLT_TRAVEL[id - 1] * 0.97, "bolt or pump rearward")
			if id == Ballistics.RIVET:
				var handle: Vector3 = Hands.BOLT_GRIPS[id - 1] + Vector3.BACK * action
				_check(wrist.distance_to(handle) < 0.002, "support hand follows charging handle")
		if tick == ceili(total * 0.86):
			_check(is_zero_approx(action), "latch closed")
		if tick < total:
			player.tick_reload(false)
	_check(not hands._reloading and player.reload_ticks == 0 and player.ammo() == Ballistics.capacity(id), "ready")
	player.reload_ticks = total / 2
	hands.pose(player, 0.0, 0, 0)
	player.select(id % Ballistics.WEAPON_COUNT + 1, null)
	hands.pose(player, 0.0, 0, 0)
	_check(not hands._spare.visible and not hands._loading[0].visible and not hands._reloading, "cancel by swap")

func _extra(id: int) -> void:
	player.weapon = id
	player.reload_ticks = 0
	player.magazines[id - 1] = Ballistics.capacity(id)
	player.muzzle = 0.0
	player.swap = 0.0
	player.recoil = 0.0
	player.crouched = false
	hands.pose(player, 0.0, 0)
	var home := hands.transform
	_check(hands._shown == id and hands._weapons[id - 1].visible, "extra model equipped")
	_check(hands._support.visible == (id != Motion.BLADE), "prop grip")
	player.crouched = true
	hands.pose(player, 0.14, 0)
	_check(not hands.transform.is_equal_approx(home) and hands._stance > 0.9, "crouched")
	var alternating := id == Motion.TWIN or id == Motion.DOUBLE
	for shot in (2 if alternating else 1):
		var before := player.ammo()
		var at := 1.0 + shot * 0.6
		var emitter := hands.to_local(hands.muzzle_position(before))
		if alternating:
			_check(signf(emitter.x) == (1 if shot == 0 else -1), "barrel before consumption")
		if id != Motion.BLADE:
			player.magazines[id - 1] -= 1
		player.muzzle = 1.0
		hands.pose(player, at, 0)
		_check(hands._bursts[0].visible == (id not in [Motion.BLADE, Motion.BOLT]), "flash type")
		_check(emitter.is_equal_approx(hands.to_local(hands.muzzle_position())), "tracer follows fired barrel")
		player.muzzle = 0.0
		hands.pose(player, at + 0.028, 0)
		match id:
			Motion.BLADE:
				hands.pose(player, at + 0.16, 0)
				_check(hands.position.x < 0 and not hands._bolt, "blade cut")
			Motion.JUDGE:
				hands.pose(player, at + 0.065, 0)
				_check(absf(hands._bolt.rotation.x) > 0.1 and absf(hands._magazine.rotation.z) > 0.1, "hammer and drum")
			Motion.TWIN:
				var moving := hands._motion.bolt if shot == 0 else hands._motion._left_bolt
				var still := hands._motion._left_bolt if shot == 0 else hands._motion.bolt
				_check(moving.position.z > 0.03 and is_zero_approx(still.position.z), "independent slides")
				_check(hands._support.basis.determinant() < 0 and hands._trigger.position.x > 0, "two trigger hands")
			Motion.BOLT:
				_check(not hands._magazine.visible and hands._bolt.scale.z < 0.02, "quarrel left rail")
			Motion.HAMMER:
				_check(not hands._magazine.visible and hands._bolt.position.z > 0.02, "charge fired")
			Motion.TRIDENT, Motion.FANG, Motion.WHISPER:
				_check(hands._bolt.position.z > 0.03, "moving action")
		hands.pose(player, at + 0.51, 0)
	player.weapon = Ballistics.PISTOL
	player.crouched = false
	hands.pose(player, 3.0, 0)
	_check(hands._trigger.transform == Transform3D.IDENTITY and hands._support.mesh == hands._forearm, "normal hands restored")

func _load_extra(id: int) -> void:
	player.weapon = id
	player.swap = 0.0
	player.muzzle = 0.0
	player.magazines[id - 1] = 0
	player.reload_ticks = 0
	var duration := Ballistics.reload_duration(id)
	player.tick_reload(true)
	for tick in range(1, duration + 1):
		player.tick_reload(false)
		var time := tick / float(Wire.HZ)
		hands.pose(player, time, 0)
		var palm := hands._support.transform * Hands.HAND_STOP
		var action := hands._bolt.transform
		var cell := hands._magazine.transform
		_check(palm.is_finite() and action.is_finite() and cell.is_finite(), "finite load pose")
		if id != Motion.TWIN:
			var elbow := hands.transform * hands._support.transform * Hands.ELBOW
			_check(elbow.y < elbow.z - 0.065, "left sleeve clear of view")
		if tick == roundi(duration * 0.25):
			match id:
				Motion.JUDGE:
					_check(cell.origin.x < -0.09 and hands._bolt.rotation.x < -0.35, "open cylinder")
				Motion.DOUBLE:
					var hinge: Vector3 = Hands.BOLT_GRIPS[id - 1]
					_check(hinge.distance_to(action * hinge) < 0.001 and hands._bolt.rotation.x < -0.50, "hinge")
				Motion.TWIN:
					_check(cell.origin.y < -0.09 and hands._motion._left_magazine.position.y > -0.03, "staggered magazines")
				Motion.BOLT:
					var anchor := Vector3(0, 0.037, -0.349)
					_check((action * anchor).distance_to(anchor) < 0.001 and not hands._magazine.visible, "fixed string anchors")
				Motion.HAMMER:
					_check(action.origin.z < -0.15 and not hands._magazine.visible, "exposed chamber")
		if tick == roundi(duration * 0.48):
			if Motion.CONTACTS.has(id):
				_check(palm.distance_to(hands._motion.grip) < 0.001, "wrist follows animated contact")
			elif id != Motion.TWIN:
				_check(hands._spare.visible and not hands._magazine.visible, "spare drawn")
			var wrist := hands._support.transform
			hands.pose(player, time, 0)
			_check(wrist.is_equal_approx(hands._support.transform) and action.is_equal_approx(hands._bolt.transform)
					and cell.is_equal_approx(hands._magazine.transform), "repeatable load after resync")
		if tick == roundi(duration * 0.80) and id in [Motion.TRIDENT, Motion.FANG, Motion.WHISPER]:
			_check(palm.distance_to(action * Hands.BOLT_GRIPS[id - 1]) < 0.002, "charging handle")
	_check(not hands._reloading and player.ammo() == Ballistics.capacity(id), "finished reload")
	_check(hands._magazine.visible and hands._magazine.transform.is_equal_approx(Transform3D.IDENTITY), "loaded")
	player.reload_ticks = duration / 2
	hands.pose(player, 4.0, 0)
	player.weapon = Ballistics.PISTOL
	player.reload_ticks = 0
	hands.pose(player, 4.01, 0)
	_check(not hands._reloading and not hands._spare.visible and hands._support.mesh == hands._forearm, "cancel")
	player.weapon = id
	hands.pose(player, 4.1, 0)
	_check(hands._bolt.transform.is_equal_approx(Transform3D.IDENTITY), "no stale action")
	if id == Motion.TWIN:
		_check(hands._motion._left_magazine.visible and hands._motion._left_bolt.transform.is_equal_approx(Transform3D.IDENTITY), "paired reset")

func _extra_operator(actor: Rival, state: Dictionary, depth: float) -> void:
	for id in range(Hands.Extra.FIRST, Ballistics.WEAPON_COUNT + 1):
		state.weapon = id
		state.tick += 2
		state.life += 1
		state.ammo = Ballistics.capacity(id)
		state.crouched = true
		actor.sync(state, 0)
		_check(actor.weapon == id and actor._guns[id - 1].visible and actor.is_crouched(), "extra operator pose")
		_check(actor._compact == (depth > 20.0), "extra operator LOD")
		if actor._compact:
			var held := actor._guns[id - 1] as MeshInstance3D
			var triangles: int = held.mesh.surface_get_array_index_len(0) / 3
			print(Ballistics.weapon_name(id), " compact triangles ", triangles)
			_check(held.mesh.get_surface_count() == 1 and triangles > 250 and triangles <= 900, "compact budget")
			_check(absf(held.mesh.get_aabb().position.z - Hands.MUZZLES[id - 1].z) < 0.045, "compact muzzle retained")
		var barrel := actor.muzzle_position(state.ammo)
		actor.fire(state.ammo)
		_check(barrel.is_equal_approx(actor.muzzle_position()), "operator muzzle")
		actor._process(2.0 / Wire.HZ)
		_check(actor._flash.visible == (id not in [Motion.BLADE, Motion.BOLT]), "operator flash")
		if id == Motion.BLADE:
			actor._process(0.13)
			if actor._compact:
				_check(actor._arm.rotation.y > 0.42, "distant slash silhouette")
			else:
				var rig := actor._blade_rig
				_check(rig and rig.fist.visible and rig.upper.visible, "operator right arm")
				_check(actor._rack.position.x < 0 and rig.sleeve.basis.get_rotation_quaternion().get_angle() > 0.25, "close slash")
		if id in [Motion.TWIN, Motion.DOUBLE]:
			actor._process(0.13)
			actor.fire()
			_check(actor._flash.position.x < 0.0, "alternating remote barrels")
		if id != Motion.BLADE:
			state.tick += 2
			state.reload_ticks = roundi(Ballistics.reload_duration(id) * 0.47)
			actor.sync(state, 0)
			actor._process(0.06)
			_check(absf(actor._arm.rotation.z) > 0.03, "operator reload at both distances")
			if not actor._compact:
				actor._action(0.42)
				if id != Motion.TWIN:
					_check(actor._arm.mesh == actor._loader and actor._arm.get_blend_shape_count() == 6, "support arm keyframes")
				actor._action(0.0)
				_check(actor._arm.mesh != actor._loader, "remote reload cleared")
			state.erase("reload_ticks")
	state.crouched = false
	state.erase("ammo")

func _remote() -> void:
	Rival.prepare_teams()
	var actor := Rival.new()
	root.add_child(actor)
	var state := {"slot": Wire.TEAM_SLOTS - 1, "tick": 100, "team": 1, "bot": true,
		"life": 1, "hp": 100, "weapon": 1, "crouched": false, "grounded": true,
		"position": Vector3.ZERO, "velocity": Vector3.ZERO, "yaw": 0.0, "pitch": 0.0}
	for depth in [6.0, 55.0, 6.0]:
		state.position = player.camera.to_global(Vector3(0, -1.6, -depth))
		for id in [Ballistics.PISTOL, 1, 2, 3, 4, Ballistics.RIVET, Ballistics.PISTOL, 1]:
			state.weapon = id
			state.tick += 2
			state.life += 1
			state.reload_ticks = roundi(Ballistics.reload_duration(id) * 0.20)
			actor.sync(state, 0)
			_check(actor._compact == (depth > 20.0), "LOD selection")
			_check(actor.weapon == id and actor._guns[id - 1].visible, "remote weapon")
			var pistol: bool = id == Ballistics.PISTOL
			var offset := actor._rack.position - actor._rack_home
			_check(offset.is_equal_approx(Rival.Distant.PISTOL_OFFSET if pistol else Vector3.ZERO),
				"remote grip offset")
			_check(actor._rack.to_local(actor.muzzle_position()).is_equal_approx(Hands.MUZZLES[id - 1]),
				"remote muzzle")
			for i in actor._guns.size():
				if actor._guns[i]:
					_check(actor._guns[i].visible == (i + 1 == id), "one held weapon")
			_check(actor._arm.rotation.z < -0.3, "reload visible across LOD")
			if actor._compact:
				var held := actor._guns[id - 1] as MeshInstance3D
				var triangles: int = held.mesh.surface_get_array_index_len(0) / 3
				print(Ballistics.weapon_name(id), " distant arms and weapon: ", triangles, " triangles")
				_check(held.mesh.get_surface_count() == 1 and triangles > 300 and triangles <= 900,
					"compact arms and weapon")
				if id == Ballistics.RIVET:
					_check(held.mesh.get_aabb().position.z < -0.80, "retained distant muzzle")
			else:
				var action := actor._pump if id == 2 else actor._bolt
				_check(action.position.z > 0.05, "remote action")
				if id == Ballistics.RIVET:
					_check(actor._arm.mesh == actor._loader and actor._arm.get_blend_shape_value(Rival.Grip.PULLED) > 0.97, "left hand pulled bolt")
				else:
					_check((actor._arm.mesh != actor._rifle_arms) == pistol, "two-handed grip selection")
			state.erase("reload_ticks")
			state.tick += 2
			actor.sync(state, 0)
			for i in 12:
				actor._process(1.0 / Wire.HZ)
			_check(is_zero_approx(actor._arm.rotation.z), "no stale reload")
			if pistol:
				actor.fire()
				actor._process(2.0 / Wire.HZ)
				_check(actor._flash.visible and (actor._compact or actor._bolt.position.z > 0.05), "pistol fire")
			elif id == Ballistics.RIVET:
				_check(actor._arm.mesh == actor._rifle_arms, "left arm returned to support")
				actor.fire()
				actor._process(2.0 / Wire.HZ)
				_check(actor._flash.visible and (actor._compact or actor._bolt.position.z > 0.04), "remote RIVET fire")
				if not actor._compact:
					actor._action(0.48)
					_check(actor._magazine.visible and actor._magazine.transform.is_equal_approx(
						Hands.arriving_cell(id, 0.48)), "remote reloading the same box")
					_check(actor._arm.get_blend_shape_value(Rival.Grip.INSERT) > 0.70, "remote left hand carries fresh box")
		_extra_operator(actor, state, depth)
	actor.free()

func _drive() -> void:
	var body := load("res://scenes/player.tscn").instantiate() as Node3D
	body.set_script(Runner)
	root.add_child(body)
	player = body
	player.reset_inventory(true)
	player.reset(Vector3.ZERO)
	hands = Hands.new()
	player.camera.add_child(hands)
	_models()
	_pistol()
	_rivet()
	for id in range(1, Hands.Extra.FIRST):
		_cycle(id)
	for id in range(Hands.Extra.FIRST, Ballistics.WEAPON_COUNT + 1):
		_extra(id)
		if id != Motion.BLADE:
			_load_extra(id)
	_remote()
	await process_frame
	if not failed:
		print("PASS: ", Ballistics.WEAPON_COUNT, " weapon rigs, animated reload phases, cancellation, muzzle alignment and remote LOD")
	quit(1 if failed else 0)
