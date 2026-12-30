extends SceneTree
const Wood = preload("res://logic/wood_panel.gd")
const Rules = Wood.Rules
const MASK := 1 << 14
var errors := 0
var checks := 0
var world := Node3D.new()
var first: Wood
var second: Wood
var space: PhysicsDirectSpaceState3D

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		errors += 1
		push_error(label)

func _line(a: Vector3, b: Vector3, weapon := 1, mask := MASK) -> Dictionary:
	var ray := PhysicsRayQueryParameters3D.create(a, b, mask)
	var hit := Wood.trace(space, ray, weapon)
	_check(ray.from == a and ray.to == b and ray.collision_mask == mask and ray.exclude.is_empty(), "changed caller's ray")
	return hit

func _test_pair() -> void:
	for sign_z in [-1, 1]:
		var start := Vector3(0, 1, sign_z * 2)
		var finish := Vector3(0, 1, -sign_z * 2)
		var hit := _line(start, finish)
		_check(hit.get("collider") == (second if sign_z == 1 else first), "penetrated second board")
		_check(hit.get("position",Vector3.ZERO).is_equal_approx(Vector3(0, 1, -.06 if sign_z == -1 else -.94)), "second entrance")
		_check(hit.has("wood"), "no exit")
		if not hit.has("wood"):
			continue
		var before := start.distance_to(hit.entry)
		_check(is_equal_approx(hit.wood, before + .12), "wrong depth")
		_check(Wood.damage(hit, before - .01, 55) == 55, "hit before panel")
		_check(Wood.damage(hit, before + .06, 55) == 0, "cannot hit inside material")
		_check(Wood.damage(hit, before + .2, 55) == 28 and Wood.damage(hit, before + .2, 22) == 11, "half damage")
	var ray := PhysicsRayQueryParameters3D.create(Vector3(0,1,1), Vector3(0,1,-2), MASK,[second.get_rid()])
	var through := Wood.trace(space,ray,1)
	_check(through.get("position") == ray.to and ray.exclude == [second.get_rid()], "lost original exclusions")
	var offset := Vector3(0, 1, 0)
	for id in range(1, Rules.WEAPON_COUNT + 1):
		var hit := _line(offset + Vector3.BACK, offset + Vector3.FORWARD * .5, id)
		var instant: bool = id not in [Rules.BLADE, Rules.BOLT, Rules.HAMMER]
		_check(hit.has("wood") == instant, "weapon %d" % id)
	for id in [0, Rules.BLADE, Rules.BOLT, Rules.HAMMER, 99]:
		var hit := _line(offset + Vector3.BACK, offset + Vector3.FORWARD * .5, id)
		_check(not hit.has("wood") and hit.get("collider") == first, "solid for melee and projectiles")
	_check(_line(Vector3(0,1,2),Vector3(0,1,-2),1,1).is_empty(), "leaked into Dust")
	_check(_line(Vector3(1.07,1,2),Vector3(1.07,1,-2)).is_empty(), "side bypass")
	for side in [-1,1]:
		var post := _line(Vector3(side,1,2),Vector3(side,1,-2))
		_check(not post.has("wood") and post.get("collider") == first, "steel upright")
	_check(not _line(Vector3(-2,1,.4),Vector3(2,1,-.4)).has("wood"), "glancing")
	_check(not _line(Vector3(0,3,.01),Vector3(0,.1,.01)).has("wood"), "edge")
	_check(not _line(Vector3(0,1,1),Vector3(0,1,-.04)).has("wood"), "limited range")
	_check(not _line(Vector3(0,1,.9),Vector3(1.4,1,-.5)).has("wood"), "exits through steel")
	var slant := _line(Vector3(-.2,.9,.4),Vector3(.2,.8,-.4))
	_check(slant.has("wood") and slant.exit.is_equal_approx(Vector3(.03,.8425,-.06)), "slanted exit")
	_check(slant.get("position") == Vector3(.2,.8,-.4), "reach changed")

func _initialize() -> void:
	root.add_child(world)
	first = Wood.mount(world, Vector3.ZERO, 0, MASK, false)
	second = Wood.mount(world, Vector3.FORWARD, 0, MASK, false)
	await physics_frame
	space = world.get_world_3d().direct_space_state
	_check(first.get_child_count() == 3 and not first.visual, "server created a visual")
	_check(not ResourceLoader.has_cached("res://logic/wood_visual.gd"), "server loaded artwork")
	_test_pair()
	second.position.z = -.12
	await physics_frame
	var flush := _line(Vector3(0,1,2),Vector3(0,1,-2))
	_check(flush.get("collider") == second and flush.get("position").is_equal_approx(Vector3(0,1,-.06)), "flush pair")
	second.position.z = -.1
	await physics_frame
	_check(_line(Vector3(0,1,2),Vector3(0,1,-2)).get("collider") == first, "overlap bypass")
	var plain := StaticBody3D.new()
	plain.collision_layer = MASK
	var block := CollisionShape3D.new()
	block.shape = first.get_child(0).shape
	plain.add_child(block)
	world.add_child(plain)
	plain.position = Vector3(0,1.1,1.5)
	await physics_frame
	var denied := _line(Vector3(0,1,2), Vector3(0,1,-2))
	_check(not denied.has("wood") and denied.get("collider") == plain, "unmarked duplicate shape")
	first.rotation.y = PI / 2
	second.position.z = -4
	await physics_frame
	var rotated := _line(Vector3(-2,1,0), Vector3(2,1,0))
	_check(rotated.has("wood") and rotated.entry.is_equal_approx(Vector3(-.06,1,0)), "rotated panel")
	print("FAIL " if errors else "PASS ", "wood panel checks=",checks," errors=",errors)
	quit(1 if errors else 0)
