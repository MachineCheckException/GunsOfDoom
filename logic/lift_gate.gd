@tool
extends StaticBody3D
## A solid door leaf that slides up into a pocket above the corridor.
const Zone = preload("res://logic/zone.gd")
var tag: int
var box: Rect2
var raised := false
var travel: float
var rest_y: float

func build(zone: Zone, paint: ShaderMaterial) -> void:
	tag = zone.gate
	box = Rect2(zone.bounds())
	var center := box.get_center()
	travel = zone.clearance
	rest_y = zone.position.y
	position = Vector3(center.x, rest_y, center.y)
	var size := Vector3(box.size.x, travel, box.size.y)
	var shape := BoxShape3D.new()
	shape.size = size
	var collider := CollisionShape3D.new()
	collider.shape = shape
	collider.position.y = travel * 0.5
	add_child(collider)
	var tile := BoxMesh.new()
	tile.size = Vector3(1.0, travel, 1.0)
	tile.material = paint
	paint.set_shader_parameter("gate_top", zone.top() + 0.001)
	for x in zone.footprint.x:
		for z in zone.footprint.y:
			var leaf := MeshInstance3D.new()
			leaf.mesh = tile
			leaf.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			leaf.position = Vector3(x + 0.5, travel * 0.5, z + 0.5) - Vector3(size.x, 0, size.z) * 0.5
			add_child(leaf)

func reset() -> void:
	position.y = rest_y
	raised = false

func tick(delta: float) -> void:
	if raised:
		position.y = move_toward(position.y, rest_y + travel + 0.02, delta * 2.52)
