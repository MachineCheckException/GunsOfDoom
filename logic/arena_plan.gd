extends RefCounted
## The overhead texture, full HUD panel and moving crop use the same
## north-up transform, with a 24 px minimum margin for edge indicators.
const SIZE := Vector2(672,660)
const INSET := Vector2(24,24)
const TAGS := ["full","long","mid","tunnels","site_b","terminal","factory","roofs","mall","lab"]
const TITLES := ["Dust II","Long","Mid","Tunnels","Site B"]
const COMPACT := "res://art/dust_ii/compact/%s.res"
const UNITS := 40.0

static func project(bounds: Rect2, metres: Vector3) -> Vector2:
	var scale_px := (SIZE - 2*INSET) / bounds.size
	var center := bounds.get_center() * Vector2(1,-1)
	return SIZE*.5 + (Vector2(metres.x,metres.z)*UNITS - center) * minf(scale_px.x,scale_px.y)

static func rect(bounds: Rect2, part: Rect2) -> Rect2i:
	var a := project(bounds,Vector3(part.position.x,0,-part.end.y)/UNITS).round()
	var b := project(bounds,Vector3(part.end.x,0,-part.position.y)/UNITS).round()
	return Rect2i(a,b-a)
