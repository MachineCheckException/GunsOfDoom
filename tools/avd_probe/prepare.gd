extends SceneTree
## Run only in a fresh archive marked explicitly as the disposable stage.
const PACKAGE := "org.duskrelay.avdprobe"
const START := "res://tools/avd_probe/probe.tscn"
const METHODS := ["quick", "long", "low15", "high15", "checks", "full", "continuity"]

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1 or args[0] not in METHODS or not FileAccess.file_exists("res://.avd-probe-stage"):
		printerr("AVD_PROBE Refusing to edit anything outside a marked test copy. Select ", METHODS)
		quit(2)
		return
	var folder := ProjectSettings.globalize_path("res://").trim_suffix("/").get_base_dir()
	var cfg := ConfigFile.new()
	var source := ConfigFile.new()
	if source.load(folder.path_join("base.cfg")) != OK or source.get_value("preset.2", "platform") != "Android":
		printerr("AVD_PROBE Missing Android preset template in staging directory")
		quit(2)
		return
	for suffix in ["", ".options"]:
		for key in source.get_section_keys("preset.2" + suffix):
			cfg.set_value("preset.0" + suffix, key, source.get_value("preset.2" + suffix, key))
	cfg.set_value("preset.0", "name", "AVD Probe")
	cfg.set_value("preset.0", "custom_features", "avdprobe")
	cfg.set_value("preset.0", "export_path", "../probe.apk")
	cfg.set_value("preset.0", "exclude_filter", "docs/*,models/*,server/*")
	cfg.set_value("preset.0.options", "package/unique_name", PACKAGE)
	cfg.set_value("preset.0.options", "package/name", "Dusk Relay Probe")
	cfg.set_value("preset.0.options", "version/code", 1)
	cfg.set_value("preset.0.options", "version/name", "probe-" + args[0])
	cfg.set_value("preset.0.options", "architectures/x86_64", true)
	cfg.set_value("preset.0.options", "architectures/arm64-v8a", true)
	cfg.set_value("preset.0.options", "permissions/internet", false)
	cfg.set_value("preset.0.options", "permissions/record_audio", false)
	var revision := FileAccess.get_file_as_string(folder.path_join("revision")).strip_edges()
	ProjectSettings.set_setting("application/config/name", "DuskRelayAVDProbe")
	ProjectSettings.set_setting("application/config/description", "Offline renderer and touch test")
	ProjectSettings.set_setting("application/run/main_scene", START)
	ProjectSettings.set_setting("probe/plan", args[0])
	ProjectSettings.set_setting("probe/revision", revision)
	ProjectSettings.set_setting("probe/package", PACKAGE)
	ProjectSettings.set_setting("display/window/energy_saving/keep_screen_on", true)
	if ProjectSettings.save() != OK or cfg.save("res://export_presets.cfg") != OK:
		printerr("AVD_PROBE stage write failed")
		quit(1)
		return
	print("AVD_PROBE prepared ", args[0], " ", PACKAGE, " ", revision)
	quit()
