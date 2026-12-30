extends SceneTree
## Exercise the same settings callback as the menu. Geometry, visibility
## and aim must remain unchanged, and Low must never pin the full atlas.
const Run = preload("res://logic/dust_run.gd")
const Layout = Run.Layout
const Detail = Layout.Detail
const IDS := [Layout.TERMINAL, Layout.FACTORY, Layout.ROOFS, Layout.MALL, Layout.LAB]
var run: Run
var failures := 0
var switches := 0

func _initialize() -> void:
	_drive.call_deferred()

func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		if failures <= 12:
			printerr("FAIL arena detail ", message)

func _apply(level: int) -> void:
	_check(run.options.change(run, "quality", level), "options")
	switches += 1

func _loaded(model: Detail, folder: String, level: int) -> void:
	var prefix := "res://art/%s/deck" % folder
	var expected := prefix + ("_low.res" if level == 0 else ".res")
	var other := prefix + (".res" if level == 0 else "_low.res")
	_check(ResourceLoader.has_cached(expected), "missing " + expected)
	_check(not ResourceLoader.has_cached(other), "retained " + other)
	var geometry := model.get_node(model.geometry) as MeshInstance3D
	var material := geometry.get_active_material(Detail.FLOOR) as StandardMaterial3D
	var source := geometry.mesh.surface_get_material(Detail.FLOOR) as StandardMaterial3D
	_check(source.albedo_texture == null and material != source, "modified shared mesh")
	_check(material.albedo_texture != null and material.albedo_texture.resource_path == expected, "wrong deck")

func _released(folder: String) -> void:
	for name in ["deck.res", "deck_low.res", "geometry.res", "wear.res", "sky.tres"]:
		var path := "res://art/%s/%s" % [folder, name]
		_check(not ResourceLoader.has_cached(path), "retained after unload " + path)

func _change(model: Detail, folder: String, initial: int) -> void:
	_loaded(model, folder, initial)
	var rid := (model.get_parent() as StaticBody3D).get_rid()
	var world := model.get_world_3d().environment
	var pose := run.runner.camera.global_transform
	var fov := run.runner.camera.fov
	var mask := run.runner.collision_mask
	for level in [2, 1, 0, 0, 1, 0]:
		_apply(level)
		_loaded(model, folder, level)
		_check(model.get_parent().get_rid() == rid and model.get_world_3d().environment == world, "reloaded map")
		_check(run.runner.collision_mask == mask and pose == run.runner.camera.global_transform
				and fov == run.runner.camera.fov, "changed camera or layers")

func _match(id: int, initial: int) -> void:
	var folder: String = Layout.DATA[id].FOLDER
	_apply(initial)
	run.layout.configure(id, false)
	_released(folder)
	run.layout.configure(id, true)
	run.runner.world_mask(Layout.mask(id))
	var plan := run.layout.overview
	_change(run.layout._model, folder, initial)
	_check(plan == run.layout.overview, "lost plan")
	run._clear_round()

func _range() -> void:
	_apply(0)
	run.begin_range()
	var target := run.range_session.target
	_change(run.range_session._gallery, "range", 0)
	_check(run.range_session.target == target, "reset practice")
	run._stop_range()

func _separate() -> void:
	var scene := load("res://scenes/terminal.tscn") as PackedScene
	var low := scene.instantiate() as Detail
	var high := scene.instantiate() as Detail
	low.set_quality(0)
	root.add_child(low)
	root.add_child(high)
	var a := low.get_node(low.geometry) as MeshInstance3D
	var b := high.get_node(high.geometry) as MeshInstance3D
	_check(a.mesh == b.mesh, "unnecessary mesh copy")
	_check(a.get_active_material(Detail.FLOOR) != b.get_active_material(Detail.FLOOR), "shared state")
	_check(low._deck.albedo_texture.get_size() * 2 == high._deck.albedo_texture.get_size(), "mixed viewports")
	high.free()
	_loaded(low, "terminal", 0)
	low.free()

func _drive() -> void:
	run = load("res://scenes/dust_run.tscn").instantiate()
	run.automated = true
	root.add_child(run)
	await process_frame
	var original := run.layout.get_world_3d().environment
	_separate()
	_released("terminal")
	var pair_nodes := -1
	for i in 10:
		var id: int = IDS[i % IDS.size()]
		for initial in [0, 2]:
			_match(id, initial)
			await process_frame
			await process_frame
			_released(Layout.DATA[id].FOLDER)
			_check(run.layout.get_world_3d().environment == original, "sky after rematch")
		if pair_nodes < 0:
			pair_nodes = get_node_count()
		_check(pair_nodes == get_node_count(), "node growth")
		_check(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT) == 0, "orphaned nodes")
		print("ARENA_PAIR ", i + 1, " static=", OS.get_static_memory_usage(),
				" nodes=", get_node_count(), " orphan=", Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	_range()
	await process_frame
	await process_frame
	_released("range")
	_check(run.layout.get_world_3d().environment == original, "sky after practice")
	run.free()
	print("FAIL " if failures else "PASS ", "arena detail rematches=10 switches=", switches, " errors=", failures)
	quit(1 if failures else 0)
