extends "res://logic/arena_canvas.gd"
const MINT := Color("7ce6cb")
const DIM := Color("9fafbc")
const NIGHT := Color("0e1924")
var phase := "Preparing"
var progress := 0.0
var summary := {}
var results := false

func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)

func update(text: String, fraction: float) -> void:
	phase = text
	progress = clampf(fraction, 0, 1)
	queue_redraw()

func show_report(data: Dictionary) -> void:
	summary = data
	results = true
	queue_redraw()

func _draw() -> void:
	var center := size * .5
	if not results:
		var start := Vector2(center.x - 145, size.y - 23)
		draw_rect(Rect2(start, Vector2(290,20)), Color(NIGHT,.94))
		draw_rect(Rect2(start + Vector2(0,19), Vector2(290*progress,1.6)), MINT)
		caption(center.x, start.y+9, phase, 10, MINT, MID, true)
		return
	draw_rect(Rect2(Vector2.ZERO,size), NIGHT)
	var x := center.x - 214
	var ok: bool = summary.success
	caption(x, 26, "DUSK RELAY   /   " + summary.plan.to_upper(), 18, CHALK, LEFT, true)
	caption(x+428, 26, "PASS" if ok else "FAIL", 16, MINT if ok else DANGER, RIGHT, true)
	caption(x, 48, summary.platform + "    " + summary.revision.left(9) + "    " + summary.renderer.left(44), 10, DIM)
	var cols := [0, 91, 145, 213, 278, 348]
	var headings := ["Profile", "FPS", "p95 ms", "100+ ms", "Flash ms", "Hit ms"]
	for i in cols.size():
		caption(x + cols[i], 79, headings[i], 11, DIM, LEFT, true)
	for i in summary.profiles.size():
		var row: Dictionary = summary.profiles[i]
		var y: float = 104 + i*26
		draw_line(Vector2(x,y-13), Vector2(x+428,y-13), Color("29404c"))
		caption(x, y, row.tier.to_upper(), 12, MINT if row.success else DANGER, LEFT, true)
		var stats: Dictionary = row.get("battle",{}).get("overall",{})
		var numbers := [stats.get("fps"), stats.get("p95_ms"), stats.get("over_100"),
			row.controls.flash.get("median_ms"),row.controls.confirmation.get("median_ms")]
		for j in numbers.size():
			var value: Variant = numbers[j]
			var text := "-" if value == null else (str(value) if j == 2 else "%.1f" % value)
			caption(x + cols[j+1], y, text, 12, CHALK, LEFT, true)
	var note := "In-memory hit confirmation   /   2 + 2 ticks   /   70 Hz"
	if not ok and not summary.errors.is_empty():
		note = str(summary.errors[0]).left(76)
	caption(x, 204, note, 11, DIM if ok else DANGER)
	caption(x, 232, "user://probe/summary.json    +    samples.csv", 12, MINT)
	caption(x, 251, "PASS checks test coverage. Frame budgets are reported separately.", 10, DIM)
