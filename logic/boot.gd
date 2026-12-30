extends Control
## Keep resource loading out of the first visible frame, particularly on Android.
## Preloading DustRun (including via a type annotation) would undo the split.
const GAME := "res://scenes/dust_run.tscn"
const LOGO := preload("res://art/ui/title.png")
const FONT := preload("res://art/ui/RobotoCondensed.ttf")
const BACK := Color("0b121a")
const AMBER := Color("ffab48")

var threaded := DisplayServer.get_name() != "headless"
var progress := 0.0
var failure := false
var _started := false

func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	set_process(false)
	if threaded:
		get_tree().process_frame.connect(_begin, CONNECT_ONE_SHOT)
	else:
		_enter.call_deferred(load(GAME))

func _begin() -> void:
	if _started:
		return
	_started = true
	failure = false
	progress = 0.0
	queue_redraw()
	if ResourceLoader.load_threaded_request(GAME, "PackedScene") == OK:
		set_process(true)
	else:
		_fail()

func _process(_delta: float) -> void:
	var value := []
	match ResourceLoader.load_threaded_get_status(GAME, value):
		ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			if not value.is_empty() and value[0] > progress:
				progress = clampf(value[0], 0.0, 1.0)
				queue_redraw()
		ResourceLoader.THREAD_LOAD_LOADED:
			set_process(false)
			progress = 1.0
			queue_redraw()
			var next := ResourceLoader.load_threaded_get(GAME) as PackedScene
			get_tree().process_frame.connect(_enter.bind(next), CONNECT_ONE_SHOT)
		_:
			_fail()

func _enter(next: PackedScene) -> void:
	if not next or get_tree().change_scene_to_packed(next) != OK:
		_fail()

func _fail() -> void:
	set_process(false)
	_started = false
	failure = true
	queue_redraw()
	push_error("Could not open " + GAME)

func _input(event: InputEvent) -> void:
	if failure and (event.is_action_pressed("ui_accept") or (event is InputEventScreenTouch or event is InputEventMouseButton) and event.is_pressed()):
		_begin()
		get_viewport().set_input_as_handled()

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), BACK)
	var mid := (size * 0.5).floor()
	draw_texture(LOGO, mid - Vector2(100, 63))
	var base := mid + Vector2(-100, 53)
	draw_rect(Rect2(base, Vector2(200, 3)), Color("313a42"))
	draw_rect(Rect2(base, Vector2(roundf(200.0 * progress), 3)), AMBER)
	var note := "Не удалось загрузить игру. Нажмите для повтора" if failure else "Загрузка"
	draw_string(FONT, base + Vector2(-60, 23), note, HORIZONTAL_ALIGNMENT_CENTER, 320, 12, Color("e9e1ce"))
