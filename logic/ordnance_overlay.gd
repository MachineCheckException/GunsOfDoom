extends "res://logic/arena_canvas.gd"
## Draw below controls. Both modes use the same opacity and recovery.
## The regular veil is muted and never strobes. Comfort mode stays dark.
const Gear = preload("res://logic/ordnance.gd")
const FOG := preload("res://art/ordnance/inside.gdshader")
const TITLES := {Gear.FRAG:"Граната", Gear.HAMMER:"Заряд", Gear.FIRE:"Огонь", Gear.FLASH:"Вспышка"}
var smoke := false
const LIGHT_VEIL := Color("a6adae")
const DARK_VEIL := Color("131b24")
var shade := 0.0
var soft := false
var warning := 0
var point := Vector2.ZERO
var tenths := 0
var _direction := Vector2.ZERO
var _mist: ColorRect

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = -1
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func exposure(inside: bool, veil: float, dark := false) -> void:
	if shade == veil and smoke == inside and dark == soft:
		return
	shade = veil
	soft = dark
	smoke = inside
	if smoke and not _mist:
		_mist = ColorRect.new()
		_mist.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_mist.show_behind_parent = true
		var shader := ShaderMaterial.new()
		shader.shader = FOG
		_mist.material = shader
		add_child(_mist)
		_mist.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if _mist:
		_mist.visible = smoke
	queue_redraw()

func warn(kind: int, relative := Vector2.ZERO, time := 0.0) -> void:
	var tenth := maxi(0, ceili(time * 10)) if kind in [Gear.FRAG, Gear.FLASH, Gear.FIRE] else 0
	var center := size * .5
	var at := (center + relative.limit_length(75)).round() if kind else Vector2.ZERO
	if at == point and kind == warning and tenth == tenths:
		return
	warning = kind
	tenths = tenth
	point = at
	_direction = relative.normalized()
	queue_redraw()

func _draw() -> void:
	var frame := Rect2(Vector2.ZERO, size)
	if smoke:
		caption(size.x*.5,size.y*.30,"В дыму",11,CHALK,MID,true,true)
	if shade > 0.0:
		draw_rect(frame, Color(DARK_VEIL if soft else LIGHT_VEIL,shade))
		if shade > .18:
			var ink := CHALK if soft else COAL
			caption(size.x*.5,size.y*.38,"Ослепление",12,Color(ink,shade),MID,true)
	if smoke or shade > .10 or not warning:
		return
	var title: String = TITLES.get(warning, "")
	if tenths > 0:
		title += "  %d,%d" % [tenths/10, tenths%10]
	var width := measure(title, 10, true) + 10
	var box := Rect2(point+Vector2(-width*.5,11),Vector2(width,15))
	var tint := Color("ffce79") if warning == Gear.FLASH else Color("ff775d")
	cut(box, Color("201b1def"), 2)
	caption(point.x,point.y+18,title,10,CHALK,MID,true)
	draw_circle(point,9.5,COAL,true,-1,true)
	draw_arc(point,8.5,0,TAU,24,tint,1.5,true)
	draw_line(point + Vector2.UP*5,point + Vector2.DOWN*1.3,CHALK,2,true)
	draw_circle(point + Vector2.DOWN*4.2,1.15,CHALK,true,-1,true)
	if _direction.y < .5:
		var side := _direction.orthogonal() * 3.2
		var base := point + _direction * 11
		draw_colored_polygon(PackedVector2Array([base-side,base+side,base+_direction*5]), tint)
