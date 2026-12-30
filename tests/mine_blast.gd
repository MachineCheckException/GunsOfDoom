extends SceneTree
## The 70 Hz equipment controller decides when the mine has armed. This
## test covers the shared exposure and ally rules under the lab collision.
const Gear = preload("res://logic/ordnance.gd")
const Layout = preload("res://logic/arena_layout.gd")
const MASK := 2048
var lab := Layout.new()
var mines := Gear.new()
var damage := {}
var errors := 0

func _check(ok: bool, why: String) -> void:
	if not ok:
		errors += 1
		push_error(why)

func _hit(owner: int, victim: int, amount: int, zone: int, point: Vector3, kind: int, id: int) -> void:
	_check(owner == 1 and zone == Gear.Zones.BODY and point.y == Vector3(0,.16,0).y, "damage identity")
	_check(kind == Gear.MINE and id == 72, "ordnance identifiers")
	damage[victim] = amount

func _initialize() -> void:
	root.add_child(lab)
	lab.configure(Layout.LAB,false)
	mines.damage.connect(_hit)
	await physics_frame
	var space := lab.get_world_3d().direct_space_state
	var teams := {1:0,2:0,3:1,4:1,5:1,6:1,7:1}
	var boxes := {1:Vector4(0,0,0,1.78),2:Vector4(0,0,.4,1.1),3:Vector4(0,.8,0,1.78),
			4:Vector4(1.38,0,0,1.78),5:Vector4(0,0,3.3,1.78),8:Vector4(.1,0,0,1.78)}
	var at := Vector3(0,.16,0)
	_check(not mines.trip_mine(space,MASK,1,0,72,at,boxes,teams), "ally, jump, distance or unknown team")
	var thin := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(.06,3,2)
	shape.shape = box
	thin.collision_layer = MASK
	thin.position = Vector3(-.6,1.44,0)
	thin.add_child(shape)
	root.add_child(thin)
	await physics_frame
	boxes[6] = Vector4(-1,0,0,1.78)
	_check(not mines.trip_mine(space,MASK,1,0,72,at,boxes,teams), "triggered through wall")
	boxes[7] = Vector4(0,0,0,1.78)
	for friendly in [false,true]:
		damage.clear()
		mines.friendly_fire = friendly
		_check(mines.trip_mine(space,MASK,1,0,72,at,boxes,teams), "no trigger")
		_check(damage.get(7) == 75 and damage.get(4) == 43 and damage.get(3) == 60, "exposure and falloff %s" % damage)
		_check(damage.size() == 3, "cover, ally, owner or unknown")
	print("FAIL " if errors else "PASS ", "cooperative mine exposure and trigger errors=",errors)
	quit(1 if errors else 0)
