extends Control
const Grid = preload("res://tools/forge/grid.gd")
const Walk = preload("res://tools/forge/walk.gd")
var session: Walk

func _draw() -> void:
	if not session or not session.started:
		return
	var eye := size * .5
	var ink := Grid.PAPER
	var team := Grid.RED if session.team == 0 else Grid.YELLOW
	var pad := Color(.05, .09, .12, .91)
	for i in 4:
		var axis := Vector2.RIGHT.rotated(i * PI * .5)
		draw_line(eye + axis * 4, eye + axis * 10, Grid.INK, 4, true)
		draw_line(eye + axis * 4, eye + axis * 10, ink, 2, true)
		if session.feedback:
			var v := axis.rotated(PI*.25)
			draw_line(eye + v * 9, eye + v * 17, team, 3, true)
	draw_rect(Rect2(24,22,224,70), pad)
	draw_rect(Rect2(24,22,4,70), team)
	draw_string(Grid.LETTERS, Vector2(42,49), "Старт %d   /   %d" % [session.slot+1,session.starts.size()],
			HORIZONTAL_ALIGNMENT_LEFT, -1, 21, ink)
	draw_string(Grid.LETTERS, Vector2(42,76), "Мишени   %d / %d" % [session.target_hits.size(),session.total],
			HORIZONTAL_ALIGNMENT_LEFT, -1, 19, Grid.TURQUOISE)
	var right := size.x - 212
	draw_rect(Rect2(right, size.y-94, 188, 68), pad)
	var caption := "ПЕРЕЗАРЯДКА" if session.runner.reload_ticks else "PULSE"
	draw_string(Grid.LETTERS, Vector2(right+15, size.y-66), caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Grid.MUTED)
	draw_string(Grid.LETTERS, Vector2(right+15, size.y-40), "%02d / 30" % session.runner.ammo(),
			HORIZONTAL_ALIGNMENT_LEFT, -1, 24, ink)
	draw_rect(Rect2(24,size.y-65,729,40), pad)
	draw_string(Grid.LETTERS, Vector2(38,size.y-39), "WASD   Ходьба      ЛКМ   Огонь      ПКМ   Прицел      R   Перезарядка      Tab   Старт      Esc   В редактор",
			HORIZONTAL_ALIGNMENT_LEFT, -1, 17, ink)
