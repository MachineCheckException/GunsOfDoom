extends SceneTree
## Build-time only, executed by local_app.sh with the installed engine.
func _initialize() -> void:
	var out := OS.get_cmdline_user_args()[0]
	var icon: Texture2D = load("res://art/ui/icon.png")
	for size in [16, 32, 128, 256, 512]:
		for scale_factor in [1, 2]:
			var img := icon.get_image()
			var pixels: int = size * scale_factor
			img.resize(pixels, pixels, Image.INTERPOLATE_NEAREST)
			var suffix := "" if scale_factor == 1 else "@2x"
			var file := "Dusk.iconset/icon_%dx%d%s.png" % [size, size, suffix]
			if img.save_png(out.path_join(file)) != OK:
				quit(1)
				return
	var notice := FileAccess.open(out.path_join("Godot.txt"), FileAccess.WRITE)
	notice.store_string(Engine.get_license_text() + "\n\n")
	for component in Engine.get_copyright_info():
		notice.store_line(component.name)
		for part in component.parts:
			for line in part.copyright:
				notice.store_line("  " + line)
			notice.store_line("  " + part.license)
		notice.store_line("")
	var licenses := Engine.get_license_info()
	for key in licenses:
		notice.store_string(key + "\n" + licenses[key] + "\n\n")
	notice.close()
	quit()
