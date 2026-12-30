extends RefCounted
## Draw the same glyph on the item, in the HUD editor and in a shop row.
const Gear = preload("res://logic/ordnance.gd")
const NAMES := {
	Gear.FRAG: "Осколочная", Gear.SMOKE: "Дымовая", Gear.FLASH: "Световая",
	Gear.MEDKIT: "Аптечка", Gear.FIRE: "Зажигательная", Gear.KNIFE: "Нож",
	Gear.MINE: "Мина", Gear.BARRIER: "Барьер"
}
const DARK := Color("161e25")
const LIGHT := Color("fffaf0")
const ACTIVE := Color("ffae55")

static func icon(canvas: Control, kind: int, point: Vector2, color := LIGHT, unit := 1.0) -> void:
	var r := unit
	var x := point.x
	var y := point.y
	var accent := color.darkened(.23)
	match kind:
		Gear.FRAG:
			canvas.draw_circle(point+Vector2(0,2)*r,6.6*r,color,true,-1,true)
			canvas.draw_rect(Rect2(point+Vector2(-3,-6)*r,Vector2(6,4)*r),color)
			canvas.draw_arc(point+Vector2(4,-7)*r,2.4*r,0,TAU,14,color,1.35*r,true)
			canvas.draw_line(point+Vector2(-4,-7)*r,point+Vector2(-8,1)*r,color,1.8*r,true)
			for z in [-1,1]:
				canvas.draw_line(point+Vector2(z*2,-3)*r,point+Vector2(z*2,7)*r,DARK,r,true)
				canvas.draw_line(point+Vector2(-5,z*2+2)*r,point+Vector2(5,z*2+2)*r,DARK,r,true)
		Gear.SMOKE:
			canvas.draw_rect(Rect2(point+Vector2(-6,0)*r,Vector2(12,8)*r),color)
			canvas.draw_line(point+Vector2(-5,3)*r,point+Vector2(5,3)*r,DARK,1.3*r)
			for i in [-1,0,1]:
				var p := point + Vector2(i*4,-2)*r
				var a := p + Vector2(1,-2)*r
				var b := p + Vector2(-1,-4)*r
				var c := p + Vector2(0,-6 + abs(i))*r
				canvas.draw_polyline([p,a,b,c],color,1.5*r,true)
		Gear.FLASH:
			for i in 8:
				var dir := Vector2.from_angle(PI*i*.25)
				canvas.draw_line(point + dir*5*r,point + dir*(7.5 if i%2 else 9.5)*r,color,1.8*r,true)
			canvas.draw_circle(point,3.4*r,color,true,-1,true)
		Gear.MEDKIT:
			canvas.draw_rect(Rect2(point+Vector2(-8,-6)*r, Vector2(16,13)*r), color)
			canvas.draw_rect(Rect2(point+Vector2(-3,-8)*r, Vector2(6,3)*r), color,false,1.3*r)
			canvas.draw_line(point+Vector2(-4,.5)*r,point+Vector2(4,.5)*r,DARK,2.6*r)
			canvas.draw_line(point+Vector2(0,-3.5)*r,point+Vector2(0,4.5)*r,DARK,2.6*r)
		Gear.FIRE:
			var polygon := PackedVector2Array()
			for p: Vector2 in [Vector2(0,9),Vector2(-5,7),Vector2(-7,1),Vector2(-4,-4),
					Vector2(-3,0),Vector2(0,-10),Vector2(4,-5),Vector2(4,-2),Vector2(7,-3),Vector2(6,5)]:
				polygon.append(point+p*r)
			canvas.draw_colored_polygon(polygon,color)
			canvas.draw_colored_polygon([point+Vector2(-2,6)*r,point+Vector2(0,0)*r,point+Vector2(2,6)*r],DARK)
		Gear.KNIFE:
			canvas.draw_colored_polygon([point+Vector2(-2,0)*r,point+Vector2(2,3)*r,point+Vector2(8,-9)*r],color)
			canvas.draw_line(point+Vector2(-4,0)*r,point+Vector2(1,5)*r,accent,2*r,true)
			canvas.draw_line(point+Vector2(-7,8)*r,point+Vector2(-2,2)*r,color,3*r,true)
		Gear.MINE:
			canvas.draw_line(Vector2(x-r*8,y+r*5),Vector2(x+r*8,y+r*5),color,3*r)
			canvas.draw_arc(point+Vector2(0,4)*r,5.7*r,PI,TAU,18,color,2*r,true)
			for i in [-1,0,1]:
				var p := point + Vector2(4*i,-2)*r
				canvas.draw_line(p,p+Vector2(2*i,-5)*r,color,1.8*r,true)
		Gear.BARRIER:
			for i in [-1,0,1]:
				var p := point+Vector2(i*6,0)*r
				canvas.draw_rect(Rect2(p+Vector2(-2,-6)*r,Vector2(4,13)*r),color)
			canvas.draw_line(point+Vector2(-8,-2)*r,point+Vector2(8,-2)*r,DARK,2*r)
			canvas.draw_line(point+Vector2(-8,4)*r,point+Vector2(8,4)*r,accent,r)

static func button(canvas: Control, kind: int, at: Vector2, held := false, available := true) -> void:
	var fill := ACTIVE if held else Color(DARK,.66)
	var tint := DARK if held else (LIGHT if available else Color("8c959b"))
	canvas.draw_circle(at,17,fill,true,-1,true)
	canvas.draw_arc(at,17,0,TAU,48,ACTIVE if held else Color(tint,.72),1.2,true)
	icon(canvas,kind,at,tint)
