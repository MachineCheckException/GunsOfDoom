extends RefCounted
## Local choices only. Match rules and inventory never come from this file.
const FILE := "user://arena_options.cfg"
const TOGGLE := ["OFF", "ON"]
const LOOK := ["НИЗКАЯ", "ОБЫЧНАЯ", "ВЫСОКАЯ", "МАКС"]
const SPEED := [0.72, 1.0, 1.35, 1.7]
const ZOOM_SPEED := [0.50, 0.65, 0.80, 0.90, 1.0, 1.15, 1.30, 1.50]
const STICKS_TAB := 4
const GYRO_TAB := 5
const COMFORT_TAB := 6
const HELP_TAB := 7
const PAD_TAB := 8
const PAD_SPEED := [0.4, 0.5, 0.6, 0.7, 0.8, 0.9, 1.0, 1.1, 1.2, 1.3, 1.4, 1.5, 1.6, 1.7, 1.8, 1.9, 2.0]
const PAD_DEAD := [0.0, 0.02, 0.04, 0.06, 0.08, 0.10, 0.12, 0.14, 0.16, 0.18, 0.2, 0.22, 0.24, 0.26, 0.28, 0.3, 0.32]
const GYRO_MODE := ["Выкл.", "В прицеле", "Всегда"]
const GYRO_SPEED := [0.25, 0.4, 0.5, 0.65, 0.8, 1.0, 1.2, 1.4, 1.6, 1.8, 2.0, 2.5, 3.0]
const MOVE_SPEED := [0.5, 0.6, 0.7, 0.8, 0.9, 1.0, 1.1, 1.2, 1.3, 1.4, 1.5]
const FIRE_SPEED := [0.2, 0.3, 0.4] + MOVE_SPEED
const FRAME_LIMIT := [30, 45, 60, 90, 120, 144, 0]
enum Quality { LOW, MEDIUM, HIGH }
const QUALITY := ["LOW", "MEDIUM", "HIGH"]
const SCALE := [0.60, 0.70, 0.80, 0.90, 1.0]
const PRESET_SCALE := [0, 2, 4]
const LEVEL := [0.0, 0.2, 0.4, 0.6, 0.8, 1.0]
const TINT := [Color("ffad43"), Color("58f3e5"), Color("ceff59"), Color("fff0cf")]
const OPACITY := [0.4, 0.55, 0.7, 0.85, 1.0]
# Each value is an index. A malformed entry cannot disable the other options.
const CHOICES := {
	"assist": ["Выкл.", "В прицеле", "Всегда"], "peek": TOGGLE,
	"shake": TOGGLE, "flash": TOGGLE, "awards": TOGGLE, "replay": TOGGLE,
	"restore": TOGGLE, "touch": LOOK, "mouse": LOOK, "ads": ZOOM_SPEED, "invert": TOGGLE,
	"move_stick": MOVE_SPEED, "fire_swipe": FIRE_SPEED, "swipe_invert_x": TOGGLE, "swipe_invert_y": TOGGLE,
	"gyro_mode": GYRO_MODE, "gyro_speed": GYRO_SPEED, "gyro_invert_x": TOGGLE, "gyro_invert_y": TOGGLE,
	"pad_look": PAD_SPEED, "pad_move_dead": PAD_DEAD, "pad_look_dead": PAD_DEAD,
	"fps": FRAME_LIMIT, "quality": QUALITY, "scale": SCALE, "palette": TOGGLE, "fullscreen": TOGGLE, "opacity": OPACITY,
	"sound": TOGGLE, "gun": LEVEL, "step": LEVEL, "effects": LEVEL,
	"damage": TOGGLE, "threat": TOGGLE, "stats": TOGGLE, "dot": ["ЯНТАРЬ", "БИРЮЗА", "ЛАЙМ", "БЕЛЫЙ"]
}
const DEFAULTS := {
	"assist": 0, "peek": 0,
	"shake": 1, "flash": 1, "awards": 1, "replay": 1,
	"restore": 1, "touch": 1, "mouse": 1, "ads": 4, "invert": 0,
	"move_stick": 5, "fire_swipe": 8, "swipe_invert_x": 0, "swipe_invert_y": 0,
	"gyro_mode": 0, "gyro_speed": 5, "gyro_invert_x": 0, "gyro_invert_y": 0,
	"pad_look": 6, "pad_move_dead": 9, "pad_look_dead": 8,
	"fps": 2, "quality": Quality.MEDIUM, "scale": PRESET_SCALE[Quality.MEDIUM], "palette": 0, "fullscreen": 0, "opacity": 4,
	"sound": 1, "gun": 5, "step": 5, "effects": 5,
	"damage": 1, "threat": 1, "stats": 0, "dot": 0
}
var values := DEFAULTS.duplicate()
var mobile := false
var _config := ConfigFile.new()
var _path := ""
var _base_sensitivity := 0.0025

func _default(key: String) -> int:
	if not mobile:
		match key:
			"fps": return FRAME_LIMIT.size() - 1
			"quality": return Quality.HIGH
			"scale": return PRESET_SCALE[Quality.HIGH]
	return DEFAULTS[key]

func read(path: String, on_phone: bool) -> void:
	mobile = on_phone
	_path = path
	values = DEFAULTS.duplicate()
	for key: String in values:
		values[key] = _default(key)
	_config.clear()
	if path.is_empty() or _config.load(path) != OK:
		return
	var saved_quality := false
	var saved_scale := false
	for key: String in values:
		var value: Variant = _config.get_value("arena", key, -1)
		if value is int and value >= 0 and value < CHOICES[key].size():
			values[key] = value
			if key == "quality":
				saved_quality = true
			elif key == "scale":
				saved_scale = true
	if saved_scale and not saved_quality:
		# 0.9 stored just a scale index. Keep even the intermediate 70/90%
		# overrides, using the lower profile at the two midpoints.
		values.quality = int(values.scale) / 2
	elif not saved_scale:
		values.scale = PRESET_SCALE[values.quality]

func bind(game) -> void:
	var local: bool = not game.automated and DisplayServer.get_name() != "headless"
	read(FILE if local else "", game.mobile)
	_base_sensitivity = game.sensitivity
	var args := OS.get_cmdline_user_args()
	# Keep explicit launch flags and the existing campaign audio toggle.
	values.touch = game.touch.look_index()
	if "--mute" in args or game.automated or game.get_tree().has_meta("muted"):
		values.sound = int(not game.sound.muted)
	if "--indexed" in args or game.get_tree().has_meta("indexed"):
		values.palette = int(game.indexed)
	if "--fullscreen" in args:
		values.fullscreen = 1
	elif not _config.has_section_key("arena", "fullscreen"):
		values.fullscreen = int(DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN) if local else 0
	if "--sensitivity" in args:
		values.mouse = 1
	for key: String in values:
		if key not in ["touch", "scale"]:
			apply(game, key)
	load_calibration(game.touch.gyro)

func load_calibration(gyro) -> void:
	var bias: Variant = _config.get_value("arena", "gyro_bias", Vector3.ZERO)
	if not bias is Vector3 or not gyro.set_bias(bias):
		gyro.set_bias(Vector3.ZERO)

func save_calibration(gyro) -> bool:
	if _path.is_empty():
		return true
	_config.set_value("arena", "gyro_bias", gyro.bias)
	return _config.save(_path) == OK

func rows(tab: int) -> Array:
	match tab:
		0: return ["restore", "touch" if mobile else "mouse", "ads", "invert"]
		1: return ["damage", "threat", "dot", "stats"]
		2: return ["fps", "quality", "palette", "opacity" if mobile else "fullscreen"]
		3: return ["sound", "gun", "step", "effects"]
		HELP_TAB: return ["assist", "peek"]
		PAD_TAB: return ["pad_look", "pad_move_dead", "pad_look_dead"]
		COMFORT_TAB: return ["shake", "flash", "awards", "replay"]
		STICKS_TAB: return ["move_stick", "fire_swipe", "swipe_invert_x", "swipe_invert_y"] if mobile else []
		GYRO_TAB: return ["gyro_mode", "gyro_speed", "gyro_invert_x", "gyro_invert_y"] if mobile else []
		_: return []

func multiplier(key: String) -> float:
	return CHOICES[key][values[key]]

func display(key: String) -> String:
	var choice: Variant = CHOICES[key][values[key]]
	if key == "fps":
		return str(choice) if choice else "Без лимита"
	if choice is float:
		return "%d%%" % roundi(choice * 100.0)
	return str(choice)

func change(game, key: String, index: int) -> bool:
	if not CHOICES.has(key) or index < 0 or index >= CHOICES[key].size():
		return false
	values[key] = index
	if key == "quality":
		values.scale = PRESET_SCALE[index]
	apply(game, key)
	# The touch controller stores its look speed together with its layout.
	if _path.is_empty() or key == "touch":
		return true
	if key in ["scale", "quality"]:
		# An override must survive restart without changing the model preset.
		_config.set_value("arena", "quality", values.quality)
		_config.set_value("arena", "scale", values.scale)
	else:
		_config.set_value("arena", key, index)
	return _config.save(_path) == OK

func reset_page(game, page: int) -> bool:
	var saved := true
	for key: String in rows(page):
		saved = change(game, key, _default(key)) and saved
	if page == GYRO_TAB and mobile:
		game.touch.gyro.cancel_calibration()
		game.touch.gyro.set_bias(Vector3.ZERO)
		saved = save_calibration(game.touch.gyro) and saved
	return saved

func apply(game, key: String) -> void:
	var value: int = values[key]
	var enabled := value != 0
	var local: bool = not game.automated and DisplayServer.get_name() != "headless"
	match key:
		"shake": game.runner.stable_view = not enabled
		"flash": game.set_intense_flash(enabled)
		"awards": game.highlights.set_awards(enabled)
		"replay": game.highlights.record_replay(game.arena.room_state, enabled)
		"restore": game.restore_aim = enabled
		"touch": game.touch.set_look_index(value)
		"move_stick": game.touch.move_sensitivity = MOVE_SPEED[value]
		"fire_swipe": game.touch.fire_sensitivity = FIRE_SPEED[value]
		"swipe_invert_x": game.touch.fire_direction.x = -1.0 if enabled else 1.0
		"swipe_invert_y": game.touch.fire_direction.y = -1.0 if enabled else 1.0
		"gyro_mode":
			game.touch.gyro.mode = value
			game.touch.gyro.reset_motion()
		"gyro_speed": game.touch.gyro.sensitivity = GYRO_SPEED[value]
		"gyro_invert_x": game.touch.gyro.direction.x = -1.0 if enabled else 1.0
		"gyro_invert_y": game.touch.gyro.direction.y = -1.0 if enabled else 1.0
		"pad_look": game.gamepad.speed = multiplier(key)
		"pad_move_dead": game.gamepad.move_dead = multiplier(key)
		"pad_look_dead": game.gamepad.look_dead = multiplier(key)
		"mouse": game.sensitivity = _base_sensitivity * SPEED[value]
		"ads": game.ads_sensitivity = ZOOM_SPEED[value]
		"invert": game.invert_y = enabled
		"damage": game.show_damage = enabled
		"threat": game.show_direction = enabled
		"dot": game.hud.sight_color(TINT[value], value == 0)
		"stats":
			if game.hud.stats_enabled != enabled:
				game.hud.toggle_stats()
		"palette":
			game.indexed = enabled
			game.palette.visible = enabled
		"fps":
			if local:
				Engine.max_fps = FRAME_LIMIT[value]
		"quality":
			game.set_quality(value)
			game.get_viewport().scaling_3d_scale = SCALE[values.scale]
		"scale": game.get_viewport().scaling_3d_scale = SCALE[value]
		"opacity":
			if mobile and game.mode == game.Mode.PLAY:
				game.touch.modulate.a = OPACITY[value]
		"fullscreen":
			if local and not mobile and (DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN) != enabled:
				DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if enabled else DisplayServer.WINDOW_MODE_WINDOWED)
		"sound": game.sound.muted = not enabled
		"gun": game.sound.gun_level = LEVEL[value]
		"step": game.sound.step_level = LEVEL[value]
		"effects": game.sound.effect_level = LEVEL[value]
