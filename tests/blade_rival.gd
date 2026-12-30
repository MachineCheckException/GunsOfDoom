extends "res://tests/blade_stroke.gd"
## Each joint must remain attached in both uniforms, including after an LOD swap.
const Rig = Rival.BladeRig
const GUNS = preload("res://logic/ballistics.gd")

func _view() -> void:
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.near = 0.02
	camera.fov = 46.0
	camera.current = true
	var rival := Rival.new()
	root.add_child(rival)
	for side in 2:
		rival.begin_recording(2 + side, side, ID)
		camera.position = Vector3(1.11, 1.53, -1.43) if not side else Vector3(-0.88, 1.53, -1.49)
		camera.look_at(Vector3(0, 1.24, -0.29))
		for combo in 3:
			rival.fire()
			var rig := rival._blade_rig
			check(rig.fist.visible and rig.upper.visible and rig.sleeve.visible, "operator grip")
			check(rival._cut.style == combo, "remote style")
			for i in 39:
				rival._since_fire = i / 70.0
				rival._shot = maxf(0.0, 1.0 - rival._since_fire * 6.3)
				rival._pose(Vector3.ZERO, -PI * 0.5, 0, 1.0 / 70.0)
				var elbow := rig.upper.transform * Rig.ELBOW
				var wrist := rig.sleeve.transform * Rig.WRIST
				check(elbow.distance_to(rig.sleeve.transform * Rig.ELBOW) < 0.0001, "elbow seam")
				check(wrist.distance_to(rival._rack.transform * Blade.WRIST) < 0.0001, "glove seam")
				check(Rig.SHOULDER.distance_to(rig.upper.transform * Rig.SHOULDER) < 0.0001, "shoulder")
				check(rival._arm.mesh == null and rig.guard.visible and not rival._flash.visible, "offhand guard")
				var offhand := rig.guard.transform * Vector3(-0.184, -0.044, -0.406)
				check(offhand.distance_to(rival._rack.transform * Vector3(0, -0.09, 0.018)) > 0.135, "clear the offhand")
				check(absf(rival._head.rotation.y + rival._spine.rotation.y) < 0.002, "eyes follow target")
				await capture("remote-%d-%d" % [side, combo], i)
		rival.fire()
		rival._since_fire = 0.13
		rival._pose(Vector3.ZERO, -PI * 0.5, 0.39, 0.02)
		rival._show_weapon(GUNS.PISTOL)
		check(rival._rack.basis.is_equal_approx(Basis.IDENTITY), "pistol mount")
		check(not rival._blade_rig.fist.visible and not rival._blade_rig.upper.visible and not rival._blade_rig.sleeve.visible, "no spare arm")
		rival._show_weapon(ID)
		rival.fire()
		rival._since_fire = 0.145
		rival._pose(Vector3.ZERO, -PI * 0.5, -0.23, 0.02)
		camera.position = Vector3(0, 1, -60)
		rival._update_detail()
		check(rival._compact and not rival._blade_rig, "compact budget")
		check(rival._cut.style == Blade.CUT, "phase on far switch")
		camera.position = Vector3(0, 1, -2)
		rival._update_detail()
		rival._pose(Vector3.ZERO, -PI * 0.5, 0.41, 0.02)
		check(not rival._compact and rival._blade_rig.fist.visible, "recreated close rig")
		check(rival._cut.style == Blade.CUT and rival._rack.position.x < 0.0, "phase on return")
		rival._show_weapon(GUNS.PISTOL)
	rival.free()
	camera.free()
