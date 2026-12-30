extends SceneTree
## Deliberately avoid preloading the world, scripts or their dependencies.
var photos := ""

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if "--photos" in args:
		photos = args[args.find("--photos") + 1]
		DirAccess.make_dir_recursive_absolute(photos)
	_run.call_deferred()

func _fail(note: String) -> void:
	printerr("FAIL boot ", note)
	quit(1)

func _photo(note: String) -> void:
	if not photos.is_empty():
		RenderingServer.force_draw(false)
		if root.get_texture().get_image().save_png(photos.path_join(note + ".png")) != OK:
			_fail("capture")

func _run() -> void:
	var path: String = ProjectSettings.get_setting("application/run/main_scene")
	var loader := load(path) as PackedScene
	if not loader or not loader.resource_path.ends_with("/boot.tscn"):
		_fail("unexpected entry")
		return
	var page = loader.instantiate()
	if ResourceLoader.has_cached(page.GAME):
		_fail("early dependency on world")
		return
	var graphics: bool = page.threaded
	root.add_child(page)
	current_scene = page
	var deadline := Time.get_ticks_msec() + 30000
	var frames := 0
	var last := 0.0
	var finished := false
	while Time.get_ticks_msec() < deadline:
		await process_frame
		frames += 1
		if is_instance_valid(page) and current_scene == page:
			if page.failure or page.progress < last or page.progress > 1.0:
				_fail("loading status")
				return
			last = page.progress
			if frames == 1:
				_photo("loading")
		elif current_scene and current_scene.name == &"DustRun":
			finished = true
			break
		if DisplayServer.get_name() == "headless":
			OS.delay_msec(1)
	if not finished or (graphics and (frames < 2 or last != 1.0)):
		_fail("scene handoff")
		return
	await process_frame
	if not current_scene.get("front").visible or current_scene.get("online"):
		_fail("menu state")
		return
	_photo("menu")
	print("PASS boot, main menu, threaded=", graphics, " frames=", frames)
	quit()
