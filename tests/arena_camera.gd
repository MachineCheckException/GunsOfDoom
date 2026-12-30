extends SceneTree
## Optional rendered references. Use a graphical Godot instance with
## --script res://tests/arena_camera.gd -- terminal /absolute/output/path [--low|--compare]
const Layout = preload("res://logic/arena_layout.gd")
const VIEWS := {
	"terminal": [
		["quay", Vector3(-16.9, 1.6, 9.7), Vector3(3.5, 2.65, 10.7)],
		["platform", Vector3(-8.1, 1.6, 5.2), Vector3(1.0, 2.26, -0.5)],
		["gantry", Vector3(-3.34, 2.4, -0.4), Vector3(1.9, 6.87, 12)],
		["tunnel", Vector3(17, 1.6, -10.35), Vector3(-6, 1.55, -10.35)],
		["gate", Vector3(-22.4, 1.6, 1.4), Vector3(-16, 1.5, 4.2)],
		["yard", Vector3(16, 15, 14), Vector3(-3, 0, -2)]
	],
	"factory": [
		["hall", Vector3(-20.7, 1.62, 1.11), Vector3(4.8, 3.36, -1.3)],
		["pump", Vector3(-10.4, 1.62, -10.08), Vector3(.36, 2.22, -14.15)],
		["gallery", Vector3(11.4, 2.8, 10.25), Vector3(.15, 3.28, 13.71)],
		["hoist", Vector3(8.47, 2.81, 10.3), Vector3(-5.1, 4.02, -1.3)],
		["switchgear", Vector3(-29, 1.62, -2.95), Vector3(-15, 2.1, 3.25)],
		["aisle", Vector3(-21, 1.62, -15.85), Vector3(-10.2, 2.3, -14.64)]
	],
	"roofs": [
		["bridge", Vector3(-13.3,1.6,1.7), Vector3(0,1.4,-4.2)],
		["void", Vector3(-2.4,1.6,-.41), Vector3(3.2,-2.2,-6.3)],
		["landing", Vector3(13.7,1.6,-10.1), Vector3(0,2.6,-10.54)],
		["service", Vector3(14.84,1.6,12.64), Vector3(1.9,1.31,10.3)],
		["towers", Vector3(8.7,2.2,-10.68), Vector3(-5,5.25,4.52)],
		["span", Vector3(1.9,1.6,.02), Vector3(-15,1.78,-1.7)]
	],
	"mall": [
		["hall", Vector3(-11.34, 1.63, 2.64), Vector3(1.37, 3.64, -2.52)],
		["gallery", Vector3(5.56, 4.64, -9.93), Vector3(-1.6, 3.71, 3.6)],
		["shops", Vector3(15.54, 1.61, 6.34), Vector3(4.79, 2.12, 9.79)],
		["stairs", Vector3(17.39, 1.62, -10.6), Vector3(2.42, 4.06, -15.62)],
		["cinema", Vector3(-3.78, 4.61, -8.19), Vector3(.66, 5.58, -18.44)],
		["court", Vector3(-8.99, 1.62, -9.78), Vector3(-.72, 1.64, -14.1)]
	],
	"lab": [
		["sector", Vector3(-6.42, 1.6, 5.94), Vector3(3.43, 2.98, -2.02)],
		["refill", Vector3(-12.78, 1.6, -6.31), Vector3(-13.1, 2.11, -14.78)],
		["pods", Vector3(6.6, 1.6, -5.99), Vector3(10.24, 1.93, -2.19)],
		["gate", Vector3(-21.82, 1.6, 1.75), Vector3(-15.27, 2.12, -1.32)],
		["control", Vector3(0, 1.62, -4.46), Vector3(.8, 2.31, 6.26)],
		["exit", Vector3(6.35, 1.62, 18.83), Vector3(12.1, 2.01, 22.42)]
	],
	"range": [
		["line", Vector3(0, 1.60, 2.72), Vector3(0, 2.16, -10)],
		["booth", Vector3(-5.4, 1.60, 4.12), Vector3(2.16, 1.67, -2.34)],
		["locker", Vector3(4.72, 1.57, 3.32), Vector3(-1.84, 2, 5.37)],
		["rails", Vector3(-2.85, 1.46, -6.8), Vector3(4.45, 2.61, -16)],
		["trap", Vector3(1.38, 1.61, -34.42), Vector3(0, 2.46, -44.62)],
		["return", Vector3(-1.61, 1.61, -5.37), Vector3(-1.62, 2.46, 3.01)]
	]
}
var map := Layout.new()
var camera := Camera3D.new()

func _initialize() -> void:
	root.add_child(map)
	root.add_child(camera)
	camera.current = true
	camera.fov = 65
	camera.near = 0.028
	camera.far = 198
	_capture.call_deferred()

func _capture() -> void:
	var args := OS.get_cmdline_user_args()
	var label := args[0]
	var path := args[1]
	var compact := "--low" in args or "--compare" in args
	map.set_quality(0 if compact else 2)
	var gallery: Layout.Detail
	DirAccess.make_dir_recursive_absolute(path)
	for id: int in Layout.DATA:
		if Layout.original(id) and Layout.DATA[id].FOLDER == label:
			map.configure(id, true)
			break
	if label == "range":
		gallery = (load("res://scenes/range.tscn") as PackedScene).instantiate()
		gallery.set_quality(0 if compact else 2)
		root.add_child(gallery)
		map.get_world_3d().environment = gallery.get_meta("environment")
	elif not Layout.original(map.arena):
		printerr("Unknown original arena ", label)
		quit(1)
		return
	for level in ([0, 2] if "--compare" in args else [0 if compact else 2]):
		if gallery:
			gallery.set_quality(level)
		else:
			map.set_quality(level)
		var stem := label + ("-low-" if level == 0 else "-")
		for view: Array in VIEWS[label]:
			camera.look_at_from_position(view[1], view[2], Vector3.UP)
			for frame in 4:
				await process_frame
			RenderingServer.force_draw(false)
			var image := root.get_texture().get_image()
			if not image or image.save_png(path.path_join(stem + view[0] + ".png")) != OK:
				quit(1)
				return
			print("Captured ", stem, view[0], " ", image.get_size(), " draw calls ",
				Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), " primitives ",
				Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME), " texture bytes ",
				Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED))
	map.configure(Layout.FULL, false)
	print("PASS arena screenshots")
	quit()
