extends "res://tests/reload_variants.gd"
## Chamber-specific reloads. Stable model ids can be posed before their cards
## become legal purchases. Exercise local and replicated models independently.

func _rig(which: int) -> Node3D:
	var gun: Node3D = Motion.Models.GUNS[which - Motion.Models.FIRST].instantiate()
	root.add_child(gun)
	return gun

func _cylinders(remote: bool) -> void:
	var gun := _rig(Motion.JUDGE)
	var motion := Motion.new()
	motion.mount(Motion.JUDGE, gun)
	for rounds in 6:
		motion.supply(rounds)
		motion.load_pose(0.28, remote)
		_check((motion.rotation.x > 0.5) == (rounds == 0), "upward ejection only for an empty cylinder")
		_check(motion.magazine.position.x < -0.09, "cylinder swung out")
		for chamber in range(1, 7 - rounds):
			var phase := 0.43 + 0.25 * chamber / (6 - rounds)
			motion.load_pose(phase, remote)
			if rounds:
				var turn := Basis(Vector3.BACK, (6 - rounds - chamber) * TAU / 6.0)
				_check(motion.magazine.basis.is_equal_approx(turn), "one detent per spent casing")
		motion.load_pose(1, remote)
		_check(motion.magazine.transform.is_equal_approx(Transform3D.IDENTITY), "cylinder seated")
	gun.free()

func _shells(remote: bool) -> void:
	var gun := _rig(Motion.DOUBLE)
	var motion := Motion.new()
	motion.mount(Motion.DOUBLE, gun)
	var original := motion.magazine.mesh
	var frame := motion.magazine.get_parent()
	var initial := frame.get_child_count()
	motion.supply(1)
	motion.load_pose(0.24, remote)
	var retained := motion._retained_shell
	_check(retained and retained.visible and motion.magazine.mesh != original, "partial shell geometry")
	_check(motion.magazine.mesh.surface_get_array_index_len(0) + retained.mesh.surface_get_array_index_len(0)
			== original.surface_get_array_index_len(0), "both cartridges preserve original triangles")
	for i in 2:
		var mesh: Mesh = Motion._halves[i]
		var arrays := mesh.surface_get_arrays(0)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		_check(indices.size() > 0 and indices.size() % 3 == 0, "valid single cartridge")
		var valid := true
		for at in indices:
			if int(points[at].x > 0.0) != i:
				valid = false
		_check(valid, "one side of the breech only")
	for step in range(1, 100):
		motion.load_pose(step / 100.0, remote)
		_check(retained.visible and retained.transform.is_equal_approx(motion.bolt.transform), "live shell follows the hinge")
		if step == 34:
			_check(not motion.magazine.visible, "only spent casing removed")
		if step == 65:
			_check(motion.magazine.visible and motion.magazine.transform.is_equal_approx(motion.bolt.transform), "replacement seated")
	motion.supply(0)
	motion.load_pose(0.34, remote)
	_check(not retained.visible and not motion.magazine.visible and motion.magazine.mesh == original, "resync to empty")
	motion.supply(1)
	motion.load_pose(0.35, remote)
	motion.seat()
	_check(not retained.visible and motion.magazine.visible and motion.magazine.mesh == original, "cancel restores one surface")
	motion.mount(Motion.DOUBLE, gun)
	motion.supply(1)
	motion.load_pose(0.45, remote)
	_check(motion._retained_shell == retained and frame.get_child_count() == initial + 1, "no duplicate after remount")
	gun.free()

func _pair(remote: bool) -> void:
	var gun := _rig(Motion.TWIN)
	var motion := Motion.new()
	motion.mount(Motion.TWIN, gun)
	for rounds in [0, 1, 2, 13, 23]:
		motion.supply(rounds)
		motion.load_pose(0.44, remote)
		var right := motion._right.transform.affine_inverse() * motion.bolt.transform
		var left := motion._left.transform.affine_inverse() * motion._left_bolt.transform
		_check((right.origin.z > 0.03) == (rounds < 2), "right slide locks only when empty")
		_check((left.origin.z > 0.03) == (rounds == 0), "left slide locks only when empty")
		_check(motion._left_magazine.transform.is_equal_approx(Transform3D.IDENTITY) == (rounds == 23), "untouched full left magazine")
		motion.seat()
		_check(motion.bolt.transform == Transform3D.IDENTITY and motion._left_bolt.transform == Transform3D.IDENTITY, "both slides seated")
	gun.free()

func _exercise() -> void:
	for remote in [false, true]:
		_cylinders(remote)
		_shells(remote)
		_pair(remote)
	for id: int in [Motion.JUDGE, Motion.DOUBLE, Motion.TWIN]:
		if not Ballistics.valid_weapon(id):
			continue
		for rounds in [0, 1]:
			player.equip_fixed(id)
			player.magazines[id - 1] = rounds
			player.tick_reload(true)
			var total := Ballistics.reload_duration(id)
			for tick in total:
				hands.pose(player, tick / Wire.HZ, 0)
				var phase := 0.28 if id == Motion.JUDGE else (0.34 if id == Motion.DOUBLE else 0.44)
				if tick == roundi(total * phase) and not photos.is_empty():
					await _capture(Ballistics.weapon_name(id) + ("_partial" if rounds else "_empty"))
				_check(not player.can_fire() and hands._support.transform.is_finite(), "locked with valid hand")
				player.tick_reload(false)
			hands.pose(player, total / Wire.HZ, 0)
			_check(player.can_fire() and not hands._reloading and player.ammo() == Ballistics.capacity(id), "completed")
			if id == Motion.DOUBLE and rounds:
				_check(not hands._motion._retained_shell.visible and hands._magazine.mesh == Motion._double_pair, "restored local pair")
