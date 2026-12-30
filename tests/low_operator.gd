extends SceneTree
## Compare Low with the original near/compact rigs at the same world pose.
## No network, snapshots from devices, or GPU required for these assertions.
const Rival = preload("res://logic/rival.gd")
const Wire = preload("res://logic/net_wire.gd")
const Low = Rival.LowOperator
const Guns = Rival.Ballistics
const DT := 1.0 / Wire.HZ
var errors := 0
var checks := 0
var camera := Camera3D.new()

func _initialize() -> void:
	_drive.call_deferred()

func _check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		errors += 1
		if errors < 10:
			printerr("FAIL Low operator ", why)

func _state(slot: int, depth: float) -> Dictionary:
	return {"tick":1, "life":1, "slot":slot, "team":Wire.side(slot), "hp":100, "bot":true,
		"crouched":false, "grounded":true, "position":Vector3(0,0,-depth), "velocity":Vector3.ZERO,
		"weapon":Guns.RIVET, "yaw":PI * .5, "pitch":0.0}

func _make(data: Dictionary, tier: int) -> Rival:
	var unit := Rival.new()
	root.add_child(unit)
	unit.quality = tier
	unit.sync(data, 0)
	unit.set_process(false)
	return unit

func _parts(classic: Rival) -> Array[MeshInstance3D]:
	var parts: Array[MeshInstance3D] = [classic._spine]
	for leg in classic._legs:
		parts.append(leg.thigh)
		parts.append(leg.shin)
	if not classic._compact:
		parts.append(classic._hips)
		parts.append(classic._head)
		for leg in classic._legs:
			parts.append(leg.boot)
	return parts

func _geometry(unit: Rival, parts: Array[MeshInstance3D]) -> void:
	var combined: Mesh = unit._hips.mesh
	_check(combined != null and combined.get_surface_count() == 1 and unit._hips.is_visible_in_tree(), "missing armour")
	if not combined:
		return
	var merged := combined.surface_get_arrays(0)
	var vertices: PackedVector3Array = merged[Mesh.ARRAY_VERTEX]
	var tints: PackedColorArray = merged[Mesh.ARRAY_COLOR]
	var names: PackedInt32Array = merged[Mesh.ARRAY_INDEX]
	var base := 0
	var at := 0
	for i in parts.size():
		var source := parts[i].mesh.surface_get_arrays(0)
		var local: PackedVector3Array = source[Mesh.ARRAY_VERTEX]
		var ink: PackedColorArray = source[Mesh.ARRAY_COLOR]
		var faces: PackedInt32Array = source[Mesh.ARRAY_INDEX]
		_check(local.size() + base <= vertices.size() and faces.size() + at <= names.size(), "dropped part")
		if local.size() + base > vertices.size() or faces.size() + at > names.size():
			return
		var exact := true
		for j in local.size():
			var c := tints[base + j]
			if c.a8 != i or c.r8 != ink[j].r8 or c.g8 != ink[j].g8 or c.b8 != ink[j].b8 or local[j] != vertices[base+j]:
				exact = false
				break
		for k in faces.size():
			if faces[k] + base != names[at+k]:
				exact = false
				break
		_check(exact, "paint, topology or joint index changed")
		base += local.size()
		at += faces.size()
	_check(base == vertices.size() and at == names.size(), "extra geometry")
	var levels: Array = RenderingServer.mesh_get_surface(combined.get_rid(), 0).get("lods", [])
	_check(levels.is_empty() == unit._compact, "near reduction levels")
	var previous := names.size() * 2
	for layer in levels:
		var data: PackedByteArray = layer.index_data
		_check(data.size() > 0 and data.size() % 6 == 0 and data.size() < previous, "invalid LOD")
		var indices_ok := true
		for n in range(0,data.size(),2):
			if data.decode_u16(n) >= vertices.size():
				indices_ok = false
				break
		_check(indices_ok, "index outside merged mesh")
		previous = data.size()

func _compare(slot: int, distance: float) -> void:
	var state := _state(slot, distance)
	state.heavy = true
	var unit := _make(state, 0)
	var classic := _make(state, 2)
	var parts := _parts(classic)
	_check(unit._compact == classic._compact and unit._paint.shader == Low.PAINT
			and classic._paint.shader == Rival.ARMOUR and unit.plates.visible, "unexpected rig")
	_geometry(unit, parts)
	for id in range(1, Guns.WEAPON_COUNT + 1):
		for peer in [unit, classic]:
			peer._show_weapon(id)
			peer.fire()
			peer.hit()
		if unit._compact:
			_check(unit._held.mesh == classic._guns[id-1].mesh and unit._held == unit._guns[id-1]
					and unit._guns.count(null) == Guns.WEAPON_COUNT - 1, "wrong weapon")
		for frame in 4:
			for peer in [unit, classic]:
				peer._remote.peek = (frame % 3 - 1) * 1.0
				peer._air = float(frame == 1)
				peer._duck = float(frame == 2)
				peer._reload_ticks = 0.5 * Guns.reload_duration(id) if frame == 3 else 0
				peer._since_fire = .05 * frame
				peer._pose(Vector3(2,0,-5), frame * 1.7, .62 * (frame - 1), DT)
			var poses: Array = unit._paint.get_shader_parameter(&"joints")
			_check(poses.size() == Low.JOINT_COUNT, "missing palette")
			for i in parts.size():
				var world: Transform3D = unit._hips.global_transform * poses[i]
				_check(world.is_equal_approx(parts[i].global_transform), "pose differs from source")
				var bounds: AABB = poses[i] * parts[i].mesh.get_aabb()
				_check(unit._hips.custom_aabb.encloses(bounds), "incorrect culling bounds")
			_check(unit.muzzle_position().distance_to(classic.muzzle_position()) < .0001
					and unit._flash.visible == classic._flash.visible, "muzzle changed")
			_check(unit._paint.get_shader_parameter(&"impact") == classic._paint.get_shader_parameter(&"impact")
					and unit._paint.get_shader_parameter(&"team") == state.team, "hit or team colour")
	unit.free()
	classic.free()

func _roster() -> void:
	var peers: Array[Rival] = []
	var surfaces := 0
	var far := 0
	var shared := {}
	for slot in range(1, Wire.TEAM_SLOTS):
		var row := (slot * 17 % Wire.TEAM_SLOTS) / 4
		var unit := _make(_state(slot, 3.95 + 1.64 * row), 0)
		peers.append(unit)
		far += int(unit._compact)
		shared[unit._hips.mesh] = true
		_check(unit._guns[Guns.RIVET - 1].is_visible_in_tree() and unit.alive
				and is_instance_valid(unit._marker) == (unit.team == 0), "visibility or teammate marker")
		for node: MeshInstance3D in unit._unit.find_children("*", "MeshInstance3D", true, false):
			if node.mesh and node.is_visible_in_tree():
				surfaces += node.mesh.get_surface_count()
	_check(peers.size() == 59 and far == 40 and shared.size() == 4 and surfaces == 175, "30v30 surface budget")
	var target := peers[-1]
	var state := _state(target.slot, 25)
	state.tick = 4
	target.sync(state, 0)
	var original := target._unit
	target.hit()
	target._process(DT)
	_check(target._paint.get_shader_parameter(&"impact") > 0 and peers[-2]._paint != target._paint, "shared hit")
	for tier in [1,0,2,0]:
		target.quality = tier
		target._process(DT)
		_check(target._compact and (is_instance_valid(target._held) == (tier == 0))
				and target._guns[Guns.RIVET - 1].visible, "profile switch")
	_check(original != target._unit and original.is_queued_for_deletion(), "old rig retained")
	for step in [[4, false], [10, false], [13, true], [10, true], [7, false]]:
		state.tick += 3
		state.position.z = -step[0]
		target.sync(state, 0)
		_check(target._compact == step[1], "distance hysteresis")
	state.tick += 3
	state.hp = 0
	target.sync(state, 0)
	_check(not target.is_visible_in_tree() and not target._unit.visible, "retired rig")
	state.tick += 3
	state.hp = 100
	state.life += 1
	state.weapon = Guns.PISTOL
	target.sync(state, 0)
	_check(target.visible and target._unit.visible and target._guns[Guns.PISTOL - 1].visible, "respawn")
	for peer in peers:
		peer.free()
	print("Low 30v30 actors=", peers.size(), " compact=", far, " body and weapon surfaces=", surfaces)

func _drive() -> void:
	camera.position.y = 1.52
	root.add_child(camera)
	for slot in [1, Wire.TEAM_SIZE]:
		_compare(slot, 4.0)
		_compare(slot, 26.0)
	_roster()
	await process_frame
	await process_frame
	_check(root.get_child_count() == 1 and root.get_camera_3d() == camera, "leaked models or camera")
	camera.free()
	print("FAIL " if errors else "PASS ", "Low operator pose, geometry, inventory, profiles, checks=", checks, " errors=", errors)
	quit(int(errors != 0))
